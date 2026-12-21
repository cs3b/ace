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
      "issuer" => {"url" => "https://forge.invalid", "account" => "builder", "password_file" => File.join(@base, "issuer")}, "scopes" => ["write:repository"],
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

  def test_wrong_role_and_issuer_refuse_before_request
    Auth::Providers.stub(:resolve, @issuer) do
      assert_raises(Ace::Overseer::Error) { worker.activate!(*work("444", "integrator")) }
      @policy["worker_lease"]["origin"] = "https://foreign.invalid"
      assert_raises(Ace::Overseer::Error) { worker }
      assert_empty @issuer.issued
    end
  end
end
