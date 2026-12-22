# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/overseer/molecules/manager_operations"

class WorkerLeaseTest < AceOverseerTestCase
  WorkerLease = Ace::Overseer::Molecules::WorkerLease
  Auth = Ace::Lab::Auth
  Config = Struct.new(:task, :assignment, :role)

  class Issuer
    attr_reader :issued, :revoked
    attr_accessor :uncertain

    def initialize
      @issued, @revoked = [], []
    end

    def capabilities
      {"expiry_mode" => "host-revoke", "revocation_evidence" => "forgejo-delete-204-v1"}
    end

    def token_ref_for(lease_id:)
      "synthetic-#{lease_id}"
    end

    def issue(profile:, lease:)
      @issued << lease
      {"token" => "synthetic-only-#{lease['id']}", "token_ref" => token_ref_for(lease_id: lease["id"])}
    end

    def revoke(profile:, token_ref:, token:)
      raise Auth::Providers::TransientError, "synthetic interruption" if uncertain
      @revoked << token_ref
      :revoked
    end
  end

  def setup
    super
    @base = Dir.mktmpdir("worker-lease")
    @root = File.join(@base, "project")
    state = File.join(@base, "worker")
    Dir.mkdir(state, 0o700)
    @slot = File.join(state, "worker.json")
    @manifest = {"projects" => [{"path" => @root, "environment_files" => {"worker" => @slot}}],
      "session_runtime" => {"herdr" => {"socket" => File.join(@base, "herdr")}, "path" => ["/usr/bin"], "credentials" => File.join(@base, "provider")},
      "gemset" => {"gem_home" => File.join(@base, "gemset")}}
    @policy = {"root" => @root, "provider" => "https://provider.invalid", "hold" => false,
      "expires_at" => Time.now.to_i + 3600, "worker_lease" => {"profile" => "ordinary", "repo" => "org/project",
        "fork" => "builder/project", "base" => "main", "origin" => "https://forge.invalid", "account" => "builder"}}
    profile = {"provider" => "forgejo", "roles" => ["worker"], "principals" => [Etc.getpwuid.name],
      "issuer" => {"url" => "https://forge.invalid", "account" => "builder", "admin_username" => "synthetic", "password_file" => File.join(@base, "issuer")}, "scopes" => ["write:repository"],
      "repos" => %w[org/project builder/project], "ttl_minutes" => 5}
    verified = {"auth" => {"profiles" => {"ordinary" => profile}, "leases_dir" => File.join(@base, "leases"),
      "credentials_dir" => File.join(@base, "credentials")}}
    Ace::Lab::Molecules::GrantResolver.stub(:read_verified, YAML.dump(verified)) do
      @auth = Auth::Service.new(runner: ->(*) { flunk "no child execution allowed" })
    end
    @issuer = Issuer.new
    system("git", "init", "-qb", "main", @root, exception: true)
    File.write(File.join(@root, "tracked"), "tracked")
    git("add", "tracked")
    git("-c", "user.name=T", "-c", "user.email=t@example.org", "commit", "-qm", "base")
  end

  def teardown
    FileUtils.remove_entry(@base)
    super
  end

  def git(*args)
    system("git", "-C", @root, *args, exception: true)
  end

  def work(id, role = "worker")
    path = File.join(@root, ".ace-wt", "ace-t.#{id}")
    git("worktree", "add", "-q", "-b", "#{id}-goal", path)
    task = "abc.t.#{id}"
    manager = Ace::Task::Models::Task.new(id: "m-#{id}", metadata: {
      "worktree" => path, "project_task" => task, "owner_commission" => {"state" => "active",
        "binding" => "binding-#{id}", "revision" => "revision-#{id}", "actions" => ["delegate"],
        "expires_at" => @policy["expires_at"]}})
    [manager, Config.new(task, "assignment-#{id}", role), path]
  end

  def worker
    WorkerLease.new(policy: @policy, manifest: @manifest, auth: @auth)
  end

  def slot
    JSON.parse(File.read(@slot))
  end

  def with_protected_handoff(guard: ->(*) {})
    require "ace/lab/auth/protected_forgejo/owner"
    Auth::Service.stub(:new, @auth) do
      build = -> { WorkerLease.new(policy: @policy, manifest: @manifest) }
      assert_raises(Ace::Overseer::Error) { build.call }
      profile = @auth.config.fetch("profiles").fetch("ordinary")
      profile["issuer"] = {"mode" => "forgejo-owner-v1", "account" => "builder", "url" => "https://forge.invalid"}
      manager, config, path = work("123")
      manager.metadata["owner_commission"]["revision"] = "a" * 64
      ticket = {"manager" => manager.id, "revision" => "a" * 64, "role" => "worker",
        "task" => config.task, "expires_at" => @policy["expires_at"]}
      policy = {"profile" => "ordinary", "principal" => Etc.getpwuid.name, "repos" => profile["repos"].sort,
        "ttl_minutes" => 5, "origin" => "https://forge.invalid", "account" => "builder", "commissions" => [ticket]}
      admin = Object.new
      def admin.available!(_name) = true
      def admin.issue(_name, _repos) = [22, "synthetic-only"]
      def admin.revoke(_name, _id) = 22
      store = Auth::LeaseStore.new(File.join(@base, "owner"))
      Dir.mkdir(store.dir, 0o700)
      server = Auth::ProtectedForgejo::Owner.new(policy, store: store, admin: admin, guard: guard)
      original = Open3.method(:capture3)
      fake = lambda do |*args, **opts|
        next original.call(*args, **opts) unless args[1] == "/usr/bin/sudo"
        [JSON.generate(server.call(JSON.parse(opts[:stdin_data]))), "", Struct.new(:success?).new(true)]
      end
      Open3.stub(:capture3, fake) do
        yield build, manager, config, path, ticket, store
      end
    end
  end

  def test_installed_handoff_validates_the_selected_socket_path
    with_protected_handoff do |build, *_|
      issuer = @auth.config.fetch("profiles").fetch("ordinary").fetch("issuer")
      issuer["transport"] = Auth::ProtectedForgejo::SocketTransport::NAME
      assert_instance_of WorkerLease, build.call
      @manifest.fetch("session_runtime").fetch("path") << "/run/ace-lab"
      assert_raises(Ace::Overseer::Error) { build.call }
    end
  end

  def test_installed_handoff_requires_protected_owner_and_binds_the_commission
    with_protected_handoff do |build, manager, config, path, ticket, store|
      id = build.call.activate!(manager, config, path)
      assert_equal ticket.except("task", "expires_at"), store.load(id)["commission"]
      assert_equal "synthetic-only", File.read(slot["credential"])
      assert_equal id, build.call.activate!(manager, config, path)
      assert_equal 1, store.all.size
    end
  end

  def test_installed_handoff_can_cancel_unallocated_claim_after_guard_failure
    ready = false
    with_protected_handoff(guard: ->(*) { raise IOError unless ready }) do |build, manager, config, path, ticket, store|
      assert_raises(Ace::Overseer::Error) { build.call.activate!(manager, config, path) }
      assert_equal "not-issued", store.all.first.dig("cleanup", "result")
      assert_equal "preparing", slot["state"]
      2.times { assert_nil build.call.cancel!(manager) }
      refute File.exist?(@slot)
      refute File.exist?(File.join(File.dirname(@slot), "worker-owner.json"))
      ready = true
      manager.metadata["owner_commission"]["revision"] = ticket["revision"] = "b" * 64
      config.assignment = "fresh-assignment"
      id = build.call.activate!(manager, config, path)
      assert_equal "issued", store.load(id)["state"]
      assert_equal 2, store.all.size
    end
  end

  def with_reused_assignment(history_first:)
    ready = false
    with_protected_handoff(guard: ->(*) { raise IOError unless ready }) do |build, manager, config, path, ticket, store|
      assert_raises(Ace::Overseer::Error) { build.call.activate!(manager, config, path) }
      previous = store.all.fetch(0)
      assert_nil build.call.cancel!(manager)
      ready = true
      manager.metadata["owner_commission"]["revision"] = ticket["revision"] = "b" * 64
      id = build.call.activate!(manager, config, path)
      assert_equal previous["assignment"], store.load(id)["assignment"]
      original = store.method(:all)
      ordered = -> { original.call.sort_by { |row| (row["id"] == previous["id"]) == history_first ? 0 : 1 } }
      store.stub(:all, ordered) do
        yield build.call, manager, config, store, id, previous
      end
    end
  end

  def assert_exact_retirement(worker, manager, config, store, id, previous)
    assert_equal id, worker.revoke!(manager: manager.id, task: config.task).fetch("lease")
    assert_equal "revoked", store.load(id).dig("cleanup", "result")
    assert_equal "forgejo-delete-204-v1", store.load(id).dig("cleanup", "evidence")
    assert_equal previous, store.load(previous["id"])
    execution = {"assignment" => config.assignment, "role" => config.role, "lease" => id, "state" => "retiring"}
    assert_nil worker.revoke!(execution: execution)
    refute File.exist?(@slot)
  end

  def test_installed_handoff_retires_new_revision_after_not_issued_history
    with_reused_assignment(history_first: true) { |*args| assert_exact_retirement(*args) }
  end

  def test_installed_handoff_retires_after_independent_cleanup_with_history_last
    with_reused_assignment(history_first: false) do |worker, manager, config, store, id, previous|
      assert_equal :revoked, worker.instance_variable_get(:@auth).revoke(lease_id: id)
      assert_exact_retirement(worker, manager, config, store, id, previous)
    end
  end

  def test_installed_handoff_never_retires_uncertain_history_as_the_active_lease
    with_reused_assignment(history_first: true) do |worker, manager, config, store, id, previous|
      store.update(previous["id"]) { |row| row.merge!("state" => "revoke-pending", "cleanup" => nil) }
      assert_raises(Ace::Overseer::Error) { worker.revoke!(manager: manager.id, task: config.task) }
      assert_equal "revoked", store.load(id).dig("cleanup", "result")
      assert_equal "revoke-pending", store.load(previous["id"])["state"]
      assert_equal "revoking", slot["state"]
    end
  end

  def test_fresh_checkout_gets_only_the_public_bot_identity
    first = work("123")
    git("config", "user.name", "unrelated")
    Auth::Providers.stub(:resolve, @issuer) do
      worker.activate!(*first)
      git_dir = File.join(slot.fetch("git"), "worktrees", File.basename(first.last))
      %w[GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT].each do |var|
        out, status = Open3.capture2e(Ace::Overseer::Molecules::WorkerCheckout::ENVIRONMENT,
          "/usr/bin/git", "--git-dir", git_dir, "--work-tree", first.last, "var", var, unsetenv_others: true)
        assert status.success?, out
        assert_match(/\Abuilder <builder@lab\.invalid> /, out)
      end
    end
  end

  def test_checkout_refuses_malformed_git_identity_before_creation
    _, _, path = work("124")
    checkout = Ace::Overseer::Molecules::WorkerCheckout.new(root: @root, worktree: path)
    destination = File.join(@base, "checkout")
    ["--system", "builder\nother", "a<b>", nil].each do |account|
      assert_raises(Ace::Overseer::Error) { checkout.prepare(destination, checkout.identity, "unused", account: account) }
      refute File.exist?(destination)
    end
  end

  def test_atomic_handoff_reuse_and_verified_recycling
    first = work("111")
    second = work("222", "bootstrap-worker")
    Auth::Providers.stub(:resolve, @issuer) do
      id = worker.activate!(*first)
      execution = {"assignment" => first[1].assignment, "role" => "worker", "state" => "running", "lease" => id}
      assert_equal id, worker.activate!(*first, existing: execution)
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      assert_raises(Ace::Overseer::Error) { worker.revoke!(execution: execution) }
      File.rename(@slot, @slot + ".lost")
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      File.rename(@slot + ".lost", @slot)
      assert_equal 1, @issuer.issued.size
      assert_equal 0o600, File.stat(@slot).mode & 0o777
      refute_includes File.read(@slot), "synthetic-only"
      assert_equal 0o400, File.stat(slot["credential"]).mode & 0o777
      private_git = slot["git"]
      linked = File.join(private_git, "worktrees", File.basename(first.last))
      output, _, status = Open3.capture3("git", "--git-dir", linked, "--work-tree", first.last, "ls-files")
      assert status.success?
      assert_equal "tracked\n", output
      refute File.exist?(File.join(private_git, "objects/info/alternates"))
      assert_equal [File.basename(first.last)], Dir.children(File.join(private_git, "worktrees"))
      execution["state"] = "retiring"
      @issuer.uncertain = true
      assert_raises(Ace::Overseer::Error) { worker.revoke!(execution: execution) }
      assert_equal "revoking", slot["state"]
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      @issuer.uncertain = false
      worker.revoke!(execution: execution)
      refute File.exist?(@slot)
      assert_equal "revoked", @auth.status(lease_id: id)["state"]
      second_id = worker.activate!(*second)
      refute_equal id, second_id
      refute_equal private_git, slot["git"]
      worker.revoke!(manager: second.first.id)
      assert_equal "revoked", slot["state"]
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      assert_empty Dir.children(File.join(@base, "credentials"))
      assert_equal 2, @issuer.revoked.size
    end
  end

  def test_owner_revocation_keeps_role_reserved_until_executor_retires
    first = work("555")
    Auth::Providers.stub(:resolve, @issuer) do
      id = worker.activate!(*first)
      execution = {"assignment" => first[1].assignment, "role" => "worker", "state" => "retiring", "lease" => id}
      retire = Object.new
      retire.define_singleton_method(:retire) { |**| nil }
      Ace::Overseer::Molecules::CoworkerLauncher.stub(:new, retire) do
        assert_raises(Ace::Overseer::Error) { worker.cancel!(first.first) }
        assert_equal "revoked", slot["state"]
      end
      owner = worker
      retire.define_singleton_method(:retire) do |worktree_path:, assignment:|
        raise unless worktree_path == first.last && assignment == first[1].assignment
        owner.revoke!(execution: execution)
      end
      Ace::Overseer::Molecules::CoworkerLauncher.stub(:new, retire) { worker.cancel!(first.first) }
      refute File.exist?(@slot)
      assert_equal 1, @issuer.revoked.size
    end
  end

  def test_interruption_after_service_issue_reuses_exact_lease
    first = work("333")
    Auth::Providers.stub(:resolve, @issuer) do
      interrupted = worker
      original = interrupted.method(:write)
      interrupted.define_singleton_method(:write) do |path, value|
        raise IOError if value["state"] == "active"
        original.call(path, value)
      end
      assert_raises(Ace::Overseer::Error) { interrupted.activate!(*first) }
      assert_equal "preparing", slot["state"]
      assert_equal @issuer.issued.first["id"], worker.activate!(*first)
      assert_equal 1, @issuer.issued.size
      File.unlink(slot["credential"])
      assert_raises(Ace::Overseer::Error) { worker.activate!(*first) }
    end
  end

  def test_missing_slot_cannot_confirm_cancellation_until_both_owners_settle
    first = work("666")
    second = work("667")
    Auth::Providers.stub(:resolve, @issuer) do
      worker.cancel!(second.first) # no assignment
      id = worker.activate!(*first)
      worker.cancel!(second.first) # unrelated manager
      assert @auth.status(lease_id: id)["live"]
      File.unlink(@slot)
      launcher = Object.new
      launcher.define_singleton_method(:retire) { |**| nil }
      Ace::Overseer::Molecules::CoworkerLauncher.stub(:new, launcher) do
        assert_raises(Ace::Overseer::Error) { worker.cancel!(first.first) }
      end
      assert_equal "revoked", @auth.status(lease_id: id)["state"]
      assert_equal 1, @issuer.revoked.size
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      File.unlink(@slot)
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
    end
  end

  def test_lost_retirement_receipt_blocks_recycle_even_after_provider_cleanup
    first = work("901")
    second = work("902")
    Auth::Providers.stub(:resolve, @issuer) do
      id = worker.activate!(*first)
      execution = {"assignment" => first[1].assignment, "role" => "worker", "state" => "retiring", "lease" => id}
      assert_raises(Ace::Overseer::Error) { worker.revoke!(execution: execution) { raise IOError } }
      assert_equal "revoked", @auth.status(lease_id: id)["state"]
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      File.unlink(@slot)
      worker.revoke!(execution: execution)
      assert_equal 1, @issuer.revoked.size
      refute File.exist?(@slot)
      manager = first.first
      manager.subtasks = [Ace::Task::Models::Task.new(metadata: execution)]
      path = File.join(first.last, ".ace-local/coworker/prepare/worker.yml")
      FileUtils.mkdir_p(File.dirname(path))
      document = {"assignment" => first[1].assignment, "role" => "worker", "task" => first[1].task,
        "execution" => execution}
      File.write(path, YAML.dump(document))
      assert_raises(Ace::Overseer::Error) { worker.cancel!(manager) }
      execution["state"] = "retired"
      File.write(path, YAML.dump(document))
      assert_nil worker.cancel!(manager)
    end
  end

  def test_actual_provider_redirect_cannot_free_the_role
    first = work("777")
    second = work("778")
    id = Auth::Providers.stub(:resolve, @issuer) { worker.activate!(*first) }
    profile = @auth.config.dig("profiles", "ordinary")
    File.write(profile.dig("issuer", "password_file"), "synthetic-only")
    capture = ->(_argv) { ["302", "", Struct.new(:success?, :exitstatus).new(true, 0)] }
    provider = Auth::Plugins::ForgejoProvider.new(capture: capture)
    execution = {"assignment" => first[1].assignment, "role" => "worker", "state" => "retiring", "lease" => id}
    Auth::Providers.stub(:resolve, provider) do
      assert_raises(Ace::Overseer::Error) { worker.revoke!(execution: execution) }
    end
    assert_equal "revoke-pending", @auth.status(lease_id: id)["state"]
    assert_equal "revoking", slot["state"]
    assert File.file?(slot.fetch("credential"))
    Auth::Providers.stub(:resolve, @issuer) do
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
    end
    assert_equal 1, @issuer.issued.size
  end

  def test_reconciled_remote_expiry_does_not_release_a_live_sandbox
    first = work("913")
    second = work("914")
    Auth::Providers.stub(:resolve, @issuer) do
      id = worker.activate!(*first)
      execution = {"assignment" => first[1].assignment, "role" => "worker", "state" => "retiring", "lease" => id}
      File.open(File.join(File.dirname(@slot), "worker.lock")) do |file|
        file.flock(File::LOCK_EX)
        Time.stub(:now, Time.at(slot.fetch("expires_at") + 1)) { @auth.reconcile }
        assert_equal "revoked", @auth.status(lease_id: id)["state"]
        assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
        assert_raises(Ace::Overseer::Error) { worker.revoke!(execution: execution) { flunk } }
        assert_equal "revoking", slot["state"]
      end
      worker.revoke!(execution: execution)
      refute File.exist?(@slot)
      refute_equal id, worker.activate!(*second)
    end
  end

  def test_legacy_0163_provider_cannot_issue_or_retire_a_live_claim
    first = work("811")
    legacy = Issuer.new
    legacy.define_singleton_method(:capabilities) { {"expiry_mode" => "host-revoke"} }
    Auth::Providers.stub(:resolve, legacy) do
      assert_raises(Ace::Overseer::Error) { worker.activate!(*first) }
      assert_empty legacy.issued
      refute File.exist?(@slot)
    end
    current = worker
    id = Auth::Providers.stub(:resolve, @issuer) { current.activate!(*first) }
    receipt = {"assignment" => first[1].assignment, "role" => "worker", "state" => "retiring", "lease" => id}
    before = File.binread(@slot)
    Auth::Providers.stub(:resolve, legacy) do
      assert_raises(Ace::Overseer::Error) { current.revoke!(execution: receipt) }
      assert_raises(Ace::Overseer::Error) { current.cancel!(first.first) }
      assert_empty legacy.revoked
      assert_equal before, File.binread(@slot)
      assert @auth.status(lease_id: id)["live"]
    end
    Auth::Providers.stub(:resolve, @issuer) do
      assert_equal id, worker.activate!(*first, existing: receipt)
      worker.revoke!(execution: receipt)
      assert_equal "forgejo-delete-204-v1", @auth.status(lease_id: id).dig("cleanup", "evidence")
    end
  end

  def test_legacy_auth_service_without_receipts_refuses_even_with_current_provider
    first = work("815")
    class << @auth
      undef_method :revocation_evidence
    end
    Auth::Providers.stub(:resolve, @issuer) do
      assert_raises(Ace::Overseer::Error) { worker.activate!(*first) }
      assert_empty @issuer.issued
      refute File.exist?(@slot)
    end
  end

  def test_unqualified_legacy_cleanup_does_not_authorize_role_reuse
    first = work("812")
    second = work("813")
    Auth::Providers.stub(:resolve, @issuer) do
      id = worker.activate!(*first)
      execution = {"assignment" => first[1].assignment, "role" => "worker", "state" => "retiring", "lease" => id}
      worker.revoke!(execution: execution)
      @auth.store.update(id) { |row| row.fetch("cleanup").delete("evidence") }
      assert_raises(Ace::Overseer::Error) { worker.preflight_retirement!(execution) }
      assert_raises(Ace::Overseer::Error) { worker.activate!(*second) }
      assert_raises(Ace::Overseer::Error) { worker.cancel!(first.first) }
      assert_equal 1, @issuer.issued.size
    end
  end

  def test_wrong_role_and_issuer_refuse_before_request
    Auth::Providers.stub(:resolve, @issuer) do
      assert_raises(Ace::Overseer::Error) { worker.activate!(*work("444", "integrator")) }
      @policy["worker_lease"]["origin"] = "https://foreign.invalid"
      assert_raises(Ace::Overseer::Error) { worker }
      assert_empty @issuer.issued
    end
  end
end
