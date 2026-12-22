# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/lab/auth"
require "ace/lab/auth/protected_forgejo/host"

class ScopeAdmissionTest < Minitest::Test
  Auth = Ace::Lab::Auth
  Protected = Auth::ProtectedForgejo
  Transport = Protected::SocketTransport

  def setup
    @tmp = Dir.mktmpdir
    @path = File.join(@tmp, "issuer.sock")
    @server = UNIXServer.new(@path)
    @group = "/system.slice/ace-manager-test.scope"
    @socket_stat = File.lstat(@path)
    @scope_stat = File.stat(@tmp)
    @grant = {"socket_device" => @socket_stat.dev, "socket_inode" => @socket_stat.ino,
      "cgroup_inode" => @scope_stat.ino, "expires_at" => Time.now.to_i + 600,
      "expires_boottime" => Process.clock_gettime(Process::CLOCK_BOOTTIME).to_i + 600}
    @policy = {"principal" => Etc.getpwuid.name, "ttl_minutes" => 1,
      "boot" => File.read("/proc/sys/kernel/random/boot_id").strip, "cgroup" => @group,
      "manager_pid" => 999, "manager_start" => 101, "operation" => "/trusted/manager-operation.rb",
      "manager_args" => [], "transport" => Transport::NAME, "scope_admission" => @grant}
    @current = true
    @caller = Protected::Caller.new(@policy) { @current }
    @launcher = {uid: Process.uid, group: @group, executable: "/usr/bin/ruby", parent: 999,
      argv: ["/usr/bin/ruby", @policy["operation"]]}
    @manager = {uid: Process.uid, group: @group, pid: 999, executable: "/usr/bin/node", start: 101,
      argv: ["/usr/bin/node", "/trusted/isolated.mjs"]}
    @lookup = {Process.pid => @launcher, 999 => @manager}
  end

  def teardown
    @server.close
    FileUtils.remove_entry(@tmp)
  end

  def with_socket
    UNIXSocket.open(@path) do |writer|
      reader = @server.accept
      begin
        Transport.stub(:endpoint!, @path) do
          Protected::Host.stub(:trusted!, true) { yield writer, reader }
        end
      ensure
        reader.close
      end
    end
  end

  def with_scope
    system("/usr/bin/setfacl", "-m", "u::rw-,u:#{Process.uid}:rw-,g::---,m::rw-,o::---", @path, exception: true)
    # The socket, ACL, connection and pidfd are real. Only privileged
    # filesystem metadata and installed process layout are simulated.
    def @socket_stat.gid = 0
    stat, lstat = File.method(:stat), File.method(:lstat)
    File.stub(:stat, ->(path) { path == "/sys/fs/cgroup#{@group}" ? @scope_stat : stat.call(path) }) do
      File.stub(:lstat, ->(path) { path == @path ? @socket_stat : lstat.call(path) }) do
        @caller.stub(:process, ->(pid) { @lookup.fetch(pid) }) { yield }
      end
    end
  end

  def assert_idle_denied
    with_socket do |_writer, reader|
      reader.stub(:read, ->(*) { flunk "read before admission" }) do
        assert_raises(Auth::Refusal) do
          Transport.serve(reader, caller: @caller) { flunk "owner accessed" }
        end
      end
    end
  end

  def test_real_same_uid_sibling_is_denied_before_any_read
    assert_idle_denied
  end

  def test_scope_and_socket_are_both_mandatory_and_expire_independently
    with_scope do
      @grant.each_key do |key|
        original = @grant[key]
        @grant[key] = key.start_with?("expires") ? 1 : original + 1
        assert_idle_denied
        @grant[key] = original
      end
      @policy.delete("scope_admission")
      assert_idle_denied
      @policy["scope_admission"] = @grant.merge("extra" => true)
      assert_idle_denied
      @policy["scope_admission"] = @grant
      @manager[:start] += 1
      assert_idle_denied
      @manager[:start] -= 1
      @current = false
      assert_idle_denied
      @current = true
      system("/usr/bin/setfacl", "-m", "g::rw-", @path, exception: true)
      assert_idle_denied
    end
  end

  def test_live_actor_is_rechecked_for_action_lifetime_and_policy_changes
    with_scope do
      with_socket do |writer, reader|
        writer.write("request")
        writer.shutdown(Socket::SHUT_WR)
        Transport.serve(reader, caller: @caller) do |raw, peer|
          assert_equal "request", raw
          assert @caller.verify!("issue", connection: peer)
          @grant["expires_at"] = Time.now.to_i + 119
          assert_raises(Auth::Refusal) { @caller.verify!("issue", connection: peer) }
          assert @caller.verify!("revoke", connection: peer)
          @grant["expires_at"] = Time.now.to_i + 600
          @grant["expires_boottime"] = Process.clock_gettime(Process::CLOCK_BOOTTIME).to_i + 119
          assert_raises(Auth::Refusal) { @caller.verify!("issue", connection: peer) }
          @current = false
          assert_raises(Auth::Refusal) { @caller.verify!("status", connection: peer) }
          "done"
        end
        assert_equal "done", writer.read
      end
    end
  end

  def test_admitting_an_intake_peer_never_grants_issue
    @policy["cleanup_parent"] = {"pid" => 998, "start" => 100, "executable" => "/usr/bin/bash"}
    @lookup[998] = @manager.merge(pid: 998, start: 100, executable: "/usr/bin/bash")
    @launcher.merge!(parent: 998, argv: ["/usr/bin/ruby", "/trusted/manager-intake.rb"])
    with_scope do
      with_socket do |writer, reader|
        writer.write('{"action":"issue"}')
        writer.shutdown(Socket::SHUT_WR)
        host = Protected::Host.allocate
        host.instance_variable_set(:@caller, @caller)
        host.stub(:owner, -> { flunk "unauthorized owner access" }) do
          assert_raises(Auth::Refusal) do
            Transport.serve(reader, caller: @caller) do |raw, peer|
              assert @caller.verify!("revoke", connection: peer)
              host.send(:operation, raw, peer)
            end
          end
        end
      end
      @manager[:start] += 1
      assert_idle_denied
    end
  end
end
