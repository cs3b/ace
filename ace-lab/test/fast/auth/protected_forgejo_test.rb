# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/lab/auth"
require "ace/lab/auth/protected_forgejo/host"

class ProtectedForgejoTest < Minitest::Test
  Auth = Ace::Lab::Auth
  Protected = Auth::ProtectedForgejo

  class Admin
    attr_reader :events
    attr_accessor :interrupt, :uncertain

    def initialize(events)
      @events = events
    end

    def available!(name)
      @events << [:check, name]
    end

    def issue(name, repos)
      @events << [:post, name, repos]
      raise IOError if interrupt
      [83, "synthetic-only"]
    end

    def revoke(name, expected)
      @events << [:delete, name, expected]
      raise IOError if uncertain
      83
    end
  end

  def setup
    @tmp = Dir.mktmpdir
    @store = Auth::LeaseStore.new(File.join(@tmp, "leases"))
    Dir.mkdir(@store.dir, 0o700)
    @events = []
    @admin = Admin.new(@events)
    @now = Time.now.utc
    @identity = {"profile" => "ordinary", "principal" => Etc.getpwuid.name, "repos" => %w[acme/example builder/example],
      "origin" => "https://forge.invalid", "account" => "builder", "ttl_minutes" => 1}
    @commission = {"manager" => "abc.t.123", "role" => "worker", "revision" => "a" * 64}
    @ticket = @commission.merge("task" => "abc.t.456", "expires_at" => @now.to_i + 360)
    @policy = @identity.merge("commissions" => [@ticket])
    @input = @identity.merge("action" => "issue", "protocol" => Protected::PROTOCOL, "commission" => @commission,
      "task" => @ticket["task"], "assignment" => "assignment-1")
    @guard = ->(id) do
      preparing = @store.load(id)
      assert_equal "preparing", preparing["state"]
      assert_equal "ace-lab-#{id}", preparing["token_ref"]
      assert_operator Time.iso8601(preparing["use_until"]), :>, @now
      @events << [:armed, id]
    end
    @owner = owner
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def owner
    Protected::Owner.new(@policy, store: @store, admin: @admin, guard: @guard, now: -> { @now })
  end

  def test_profile_and_commission_are_closed_and_mandatory
    [{"repos" => ["other/project"]}, {"account" => "other"}, {"task" => "abc.t.457"},
      {"assignment" => "../../bad"}, {"token" => "bad"}, {"role" => "reviewer"}, {"ttl_minutes" => 5},
      {"commission" => @commission.merge("revision" => "b" * 64)},
      {"commission" => @commission.merge("manager" => "wrong")},
      {"commission" => @commission.merge("role" => "reviewer")}].each do |change|
      assert_raises(Auth::Refusal) { @owner.call(@input.merge(change)) }
    end
    @ticket["expires_at"] = @now.to_i + 30
    assert_raises(Auth::Refusal) { @owner.call(@input) }
    assert_empty @events
    assert_empty @store.all
  end

  def test_deadline_is_armed_before_issue_and_lost_response_never_replays
    first = @owner.call(@input)
    assert_equal [:check, :armed, :post], @events.map(&:first)
    assert_equal "synthetic-only", first["token"]
    id = first.fetch("record").fetch("id")
    refute_includes JSON.generate(@store.all), "synthetic-only"
    assert_nil first.dig("record", "provider_expiry")
    assert_equal first["record"], owner.call(@input)["record"]
    refute owner.call(@input).key?("token")
    assert_raises(Auth::Refusal) { owner.call(@input.merge("assignment" => "new-assignment")) }
    @now += 41
    assert_raises(Auth::Refusal) { owner.call(@input) }
    @admin.uncertain = true
    assert_raises(IOError) { owner.deadline(id) }
    assert_equal "revoke-pending", @store.load(id)["state"]
    @admin.uncertain = false
    owner.deadline(id)
    assert_equal [:delete, "ace-lab-#{id}", 83], @events.last
    assert_equal Protected::EVIDENCE, @store.load(id).dig("cleanup", "evidence")
    owner.recover
    assert_equal 2, @events.count { |row| row.first == :delete }
    assert_raises(Auth::Refusal) { owner.call(@input) }
  end

  def test_failed_arm_never_issues
    @guard = ->(*) { raise IOError }
    assert_raises(IOError) { owner.call(@input) }
    assert_equal [:check], @events.map(&:first)
    assert_equal "not-issued", @store.all.first.dig("cleanup", "result")
  end

  def test_interrupted_issue_stays_pending_until_boot_cleanup
    @admin.interrupt = @admin.uncertain = true
    assert_raises(IOError) { @owner.call(@input) }
    row = @store.all.first
    assert_equal "revoke-pending", row["state"]
    assert_equal [:delete, row["token_ref"], nil], @events.last
    assert_raises(Auth::Error) { owner.recover }
    @admin.uncertain = false
    owner.recover
    assert_equal "revoked", @store.load(row.fetch("id"))["state"]
    assert_equal 1, @events.count { |r| r.first == :post }
  end

  def test_death_immediately_after_post_is_recoverable_without_a_client
    skip "fork unavailable" unless Process.respond_to?(:fork)
    @admin.define_singleton_method(:issue) { |*| exit! 49 }
    pid = fork { @owner.call(@input) }
    _, status = Process.wait2(pid)
    assert_equal 49, status.exitstatus
    row = @store.all.first
    assert_equal "preparing", row["state"]
    owner.deadline(row["id"])
    assert_equal [:delete, row["token_ref"], nil], @events.last
    assert_equal "revoked", @store.load(row["id"])["state"]
  end

  def test_client_only_transfers_a_short_lived_handoff_once
    config = {"profiles" => {"ordinary" => {"repos" => @identity["repos"], "ttl_minutes" => 1,
      "issuer" => {"mode" => Protected::PROTOCOL, "account" => "builder", "url" => @identity["origin"]}}},
      "credentials_dir" => File.join(@tmp, "delivery")}
    client = Protected::Client.new(config, "ordinary")
    fake = lambda do |*args, **opts|
      assert_equal ["/usr/bin/sudo", "-n", "--", Protected::Client::ENTRY], args.drop(1)
      assert opts[:unsetenv_others]
      assert_equal "/", opts[:chdir]
      [JSON.generate(@owner.call(JSON.parse(opts[:stdin_data]))), "", Struct.new(:success?).new(true)]
    end
    Open3.stub(:capture3, fake) do
      request = {profile_name: "ordinary", role: "worker", task: @input["task"], assignment: @input["assignment"],
        repos: @identity["repos"], ttl_minutes: 1, commission: @commission}
      row = client.request(**request)
      id = row.fetch("id")
      path = Dir.glob(File.join(@tmp, "delivery", "*")).fetch(0)
      assert_equal 0o400, File.stat(path).mode & 0o777
      assert_equal "synthetic-only", File.read(path)
      refute_includes JSON.generate(client.status), "synthetic-only"
      File.unlink(path)
      assert_raises(Auth::Refusal) { client.request(**request) }
      assert_equal 1, @events.count { |r| r.first == :post }
      assert_equal :revoked, client.revoke(lease_id: id)
      assert_equal "revoked", client.status(lease_id: id)["state"]
    end
  end

  def test_socket_handoff_checks_launcher_at_dispatch_and_never_replays_a_lost_secret
    skip "Linux pidfd required" unless RUBY_PLATFORM.include?("linux") && Process.uid.positive?
    transport = Protected::SocketTransport
    path = File.join(@tmp, "issuer.sock")
    socket = UNIXServer.new(path)
    group = "/system.slice/ace-manager-test.service"
    policy = @policy.merge("transport" => transport::NAME, "manager_pid" => 999, "manager_start" => 101,
      "operation" => "/trusted/manager-operation.rb", "manager_args" => [],
      "boot" => File.read("/proc/sys/kernel/random/boot_id").strip, "cgroup" => group)
    caller = Protected::Caller.new(policy)
    host = Protected::Host.allocate
    host.instance_variable_set(:@caller, caller)
    @guard = host.method(:arm!)
    host.instance_variable_set(:@owner, owner)
    client = Protected::Client.new({"credentials_dir" => File.join(@tmp, "delivery"),
      "profiles" => {"ordinary" => {"repos" => @identity["repos"], "ttl_minutes" => 1,
        "issuer" => {"mode" => Protected::PROTOCOL, "account" => "builder",
          "transport" => transport::NAME, "url" => @identity["origin"]}}}}, "ordinary")
    launcher = {uid: Process.uid, group: group, executable: "/usr/bin/ruby", parent: 999,
      argv: ["/usr/bin/ruby", policy["operation"]]}
    manager = {uid: Process.uid, group: group, pid: 999, executable: "/usr/bin/node", start: 101,
      argv: ["/usr/bin/node", "/trusted/isolated.mjs"]}
    lookup = ->(pid) { {Process.pid => launcher, 999 => manager}.fetch(pid) }
    real = transport.method(:credentials)
    credentials = ->(io) { io.addr.last.empty? ? [1, 0, 0] : real.call(io) }
    request = {profile_name: "ordinary", role: "worker", task: @input["task"], assignment: @input["assignment"],
      repos: @identity["repos"], ttl_minutes: 1, commission: @commission}
    controls = []
    transport.stub(:endpoint!, path) do
      transport.stub(:credentials, credentials) do
        Protected::Host.stub(:trusted!, true) do
          caller.stub(:process, lookup) do
            host.stub(:control, ->(*args) { controls << args }) do
              worker = Thread.new do
                5.times do
                  connection = socket.accept
                  begin
                    transport.serve(connection, caller: caller) { |raw, peer| host.send(:operation, raw, peer) }
                  rescue Auth::Refusal
                    # Refused peers receive no bytes, as in the one-shot service.
                  ensure
                    connection.close
                  end
                end
              end
              launcher[:group] = "/sibling"
              assert_raises(Auth::Refusal) { client.request(**request) }
              assert_empty @events
              launcher[:group] = group
              id = client.request(**request).fetch("id")
              assert_equal %w[is-enabled is-active start is-active], controls.map(&:first)
              refute_includes JSON.generate(client.status), "synthetic-only"
              credential = Dir.glob(File.join(@tmp, "delivery", "*")).fetch(0)
              assert_equal "synthetic-only", File.read(credential)
              File.unlink(credential)
              assert_raises(Auth::Refusal) { client.request(**request) }
              assert_equal 1, @events.count { |event| event.first == :post }
              assert_equal :revoked, client.revoke(lease_id: id)
              worker.value
            ensure
              worker&.kill
              worker&.join
            end
          end
        end
      end
    end
  ensure
    socket&.close
  end

  def test_root_boundary_rejects_untrusted_paths_and_users
    path = File.join(@tmp, "private")
    File.write(path, "synthetic", perm: 0o600)
    assert_raises(Auth::Refusal) { Protected::Host.trusted!(path, :file, private: true) }
    link = path + "-link"
    File.symlink(path, link)
    assert_raises(Auth::Refusal) { Protected::Host.trusted!(link, :file) }
    assert_raises(Auth::Refusal) { Protected::Caller.new(@policy.merge("principal" => "root")).verify!("issue") }
  end

  def test_pinned_launcher_checks_group_parent_and_executable
    caller = Protected::Caller.new(@policy.merge("manager_pid" => 999, "manager_start" => 101,
      "operation" => "/trusted/manager-operation.rb", "watch" => "/trusted/bin/ace-watch", "manager_args" => [],
      "recipient" => "runner", "watch_target" => "pi:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
      "watch_command" => "/trusted/libexec/ace-watch/command.js"))
    peer = {uid: 456, group: "/unit", executable: "/usr/bin/ruby", parent: 999,
      argv: ["/usr/bin/ruby", "/trusted/manager-operation.rb"]}
    parent = {uid: 456, pid: 999, start: 101, executable: "/usr/bin/node", group: "/unit", argv: ["/usr/bin/node", "/trusted/isolated.mjs"]}
    Protected::Host.stub(:trusted!, true) do
      caller.stub(:process, parent) do
        assert caller.send(:verify_launcher!, peer, "issue", "/unit", 456)
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, peer.merge(group: "/sibling"), "issue", "/unit", 456) }
        watch = peer.merge(argv: ["/usr/bin/ruby", "/trusted/bin/ace-watch"])
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, watch, "issue", "/unit", 456) }
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, watch, "revoke", "/unit", 456) }
        parent[:argv] << "--different"
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, peer, "issue", "/unit", 456) }
        parent[:argv].pop
        parent[:start] += 1
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, peer, "issue", "/unit", 456) }
      end
    end
  end

  def test_readiness_rollback_cannot_extend_the_original_boot_deadline
    start = Process.clock_gettime(Process::CLOCK_BOOTTIME)
    armed = nil
    @guard = lambda do |id|
      armed = @store.load(id).fetch("boot_deadline")
      @now -= 600
    end
    owner.call(@input)
    assert_equal armed, @store.all.first.fetch("boot_deadline")
    assert_operator armed - start, :<=, 41
    assert_operator armed - start, :>=, 40
  end

  def test_post_intent_cannot_be_relabelled_not_issued
    id = owner.call(@input).fetch("record").fetch("id")
    @store.update(id) do |row|
      row["state"] = "revoked"
      row["cleanup"] = {"result" => "not-issued"}
    end
    assert_raises(Auth::Refusal) { owner.call(@identity.merge("action" => "status", "protocol" => Protected::PROTOCOL)) }
  end

  def test_host_boot_deadline_survives_wall_clock_rollback
    id = @owner.call(@input).fetch("record").fetch("id")
    @now -= 10_000
    @store.update(id) { |row| row["boot_deadline"] = 0 }
    assert_raises(Auth::Refusal) { owner.call(@input) }
    owner.deadline(id)
    assert_equal "revoked", @store.load(id)["state"]
  end

  def test_intake_has_separately_pinned_cleanup_only_authority
    caller = Protected::Caller.new(@policy.merge("operation" => "/trusted/manager-operation.rb",
      "cleanup_parent" => {"pid" => 999, "start" => 101, "executable" => "/usr/bin/bash"}))
    peer = {uid: 456, group: "/unit", executable: "/usr/bin/ruby", parent: 999,
      argv: ["/usr/bin/ruby", "/trusted/manager-intake.rb"]}
    parent = {uid: 456, pid: 999, start: 101, executable: "/usr/bin/bash", group: "/unit"}
    Protected::Host.stub(:trusted!, true) do
      caller.stub(:process, parent) do
        assert caller.send(:verify_launcher!, peer, "revoke", "/unit", 456)
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, peer, "issue", "/unit", 456) }
        parent[:pid] += 1
        assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, peer, "status", "/unit", 456) }
      end
    end
  end

  def test_admin_transport_confirms_grant_and_rejects_ambiguous_deletion
    secret = "s" * 24
    admin = Protected::Admin.new(@identity["origin"], "builder", secret)
    assert_raises(Auth::Refusal) { Protected::Admin.new("http://forge.invalid", "builder", secret) }
    http = Struct.new(:use_ssl, :verify_mode, :max_retries, :open_timeout, :read_timeout, :write_timeout).new
    response = Struct.new(:code, :body)
    actions = []
    repos = @identity["repos"]
    row = {"id" => 83, "name" => "test", "scopes" => ["write:repository"],
      "repositories" => repos.map { |r| {"full_name" => r} }}
    deletion = "404"
    inventory = [row]
    http.define_singleton_method(:request) do |req|
      actions << req
      case req.method
      when "POST" then response.new("201", JSON.generate(row.merge("sha1" => "t" * 24)))
      when "GET" then response.new("200", JSON.generate(req.path.end_with?("page=2") ? [] : inventory))
      when "DELETE"
        inventory.clear if deletion == "204"
        response.new(deletion, "")
      end
    end
    Net::HTTP.stub(:new, ->(*args) { assert_equal ["forge.invalid", 443, nil], args; http }) do
      assert_equal [83, "t" * 24], admin.issue("test", repos)
      assert_equal "/api/v1/admin/users/builder/tokens", actions.first.path
      assert_equal [{"owner" => "acme", "name" => "example"}, {"owner" => "builder", "name" => "example"}],
        JSON.parse(actions.first.body)["repositories"]
      row["scopes"] << "read:admin"
      assert_raises(Auth::Error) { admin.issue("test", repos) }
      assert_raises(Auth::Error) { admin.revoke("test", 84) }
      assert_raises(Auth::Error) { admin.revoke("test", 83) }
      deletion = "302"
      assert_raises(Auth::Error) { admin.revoke("test", 83) }
      deletion = "204"
      assert_equal 83, admin.revoke("test", 83)
      assert actions.all? { |r| r["Authorization"] == "token #{secret}" }
      assert_equal "/api/v1/admin/users/builder/tokens/83", actions.select { |r| r.method == "DELETE" }.last.path
      assert http.use_ssl
      assert_equal OpenSSL::SSL::VERIFY_PEER, http.verify_mode
      assert_equal 0, http.max_retries
    end
  end
  def test_deadline_service_signals_only_after_loading_a_real_record
    host = Protected::Host.allocate
    host.instance_variable_set(:@owner, @owner)
    original = ENV["NOTIFY_SOCKET"]
    ENV["NOTIFY_SOCKET"] = File.join(@tmp, "notify")
    Socket.open(:UNIX, :DGRAM) do |socket|
      socket.bind(Socket.sockaddr_un(ENV.fetch("NOTIFY_SOCKET")))
      assert_raises(Auth::Error) { host.run(["deadline", "lease-0000000000000000"]) }
      assert_equal :wait_readable, socket.recv_nonblock(50, exception: false)
      id = @owner.call(@input).fetch("record").fetch("id")
      @now += 42
      host.run(["deadline", id])
      assert_equal "READY=1", socket.recv_nonblock(50, exception: false)
      assert_equal "revoked", @store.load(id)["state"]
    end
  ensure
    ENV["NOTIFY_SOCKET"] = original
  end

end
