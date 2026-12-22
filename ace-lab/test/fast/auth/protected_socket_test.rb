# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/lab/auth"
require "ace/lab/auth/protected_forgejo/host"

class ProtectedSocketTest < Minitest::Test
  Auth = Ace::Lab::Auth
  Protected = Auth::ProtectedForgejo
  Transport = Protected::SocketTransport

  def setup
    @tmp = Dir.mktmpdir
    @path = File.join(@tmp, "issuer.sock")
    @server = UNIXServer.new(@path)
    @issuer = {"mode" => Protected::PROTOCOL, "transport" => Transport::NAME,
      "url" => "https://forge.invalid", "account" => "builder"}
    @config = {"credentials_dir" => File.join(@tmp, "delivery"), "profiles" => {"ordinary" => {
      "issuer" => @issuer, "ttl_minutes" => 1, "repos" => %w[acme/project builder/project]}}}
    @admitted = Object.new
    def @admitted.verify!(_action, connection:) = connection.alive!
    @host = Protected::Host.allocate
    @host.instance_variable_set(:@policy, {"transport" => Transport::NAME})
  end

  def teardown
    @server.close
    FileUtils.remove_entry(@tmp)
  end

  def client
    Protected::Client.new(@config, "ordinary")
  end

  def with_socket(endpoint: @path)
    UNIXSocket.open(@path) do |writer|
      reader = @server.accept
      begin
        Transport.stub(:endpoint!, endpoint) { yield writer, reader }
      ensure
        reader.close
      end
    end
  end

  def test_transport_is_opt_in_closed_and_never_uses_sudo_as_fallback
    assert_equal Transport::PATH, client.endpoint
    Open3.stub(:capture3, ->(*) { flunk "sudo fallback" }) do
      Transport.stub(:endpoint!, File.join(@tmp, "absent")) do
        assert_raises(Auth::Refusal) { client.status }
      end
    end
    assert_raises(Auth::Refusal) { @host.run(["operation"]) }
    @host.instance_variable_set(:@policy, {})
    assert_raises(Auth::Refusal) { @host.run(["socket"]) }
    @issuer["path"] = @path
    assert_raises(Auth::Refusal) { client }
    @issuer.delete("path")
    [nil, "sudo", "socket", 1].each do |transport|
      @issuer["transport"] = transport
      assert_raises(Auth::Refusal) { client }
    end
    @issuer.delete("transport")
    assert_equal Protected::Client::ENTRY, client.endpoint
  end

  def test_untrusted_socket_rejected_before_request_bytes
    File.chmod(0o660, @path)
    assert_raises(Auth::Refusal) { Transport.verify_path!(@path) }
    File.symlink(@path, @path + ".link")
    assert_raises(Auth::Refusal) { Transport.verify_path!(@path + ".link") }
    Transport.stub(:endpoint!, @path) do
      assert_raises(Auth::Refusal) { client.status }
      socket = @server.accept_nonblock
      assert_nil socket.read_nonblock(10, exception: false)
      socket.close
    end
  end

  def test_exact_address_and_size_limits
    with_socket(endpoint: @path + ".wrong") do |_writer, reader|
      assert_raises(Auth::Refusal) { Transport.serve(reader, caller: @admitted) { flunk } }
    end
    with_socket do |writer, reader|
      assert_raises(Auth::Refusal) { Transport.request("a" * 4097) }
      writer.write("a" * 4097)
      assert_raises(Auth::Refusal) { Transport.serve(reader, caller: @admitted) { flunk } }
    end
    with_socket do |writer, reader|
      writer.write("{}")
      writer.shutdown(Socket::SHUT_WR)
      assert_raises(Auth::Refusal) { Transport.serve(reader, caller: @admitted) { "a" * (Transport::MAX_RESPONSE + 1) } }
      assert_equal :wait_readable, writer.recv_nonblock(1, exception: false)
    end
  end

  def test_stalled_frame_times_out_and_closes_the_pidfd
    with_socket do |writer, reader|
      writer.write("{")
      handles = lambda do
        Dir.children("/proc/self/fd").count do |fd|
          File.readlink("/proc/self/fd/#{fd}") == "anon_inode:[pidfd]"
        rescue Errno::ENOENT
          false
        end
      end
      before = handles.call
      assert_raises(Timeout::Error) { Transport.serve(reader, caller: @admitted) { flunk } }
      assert_equal before, handles.call
    end
  end

  def test_one_accepted_connection_authenticates_the_real_connecting_process
    with_socket do |writer, reader|
      writer.write(JSON.generate("action" => "status"))
      writer.shutdown(Socket::SHUT_WR)
      seen = []
      verifier = Object.new
      verifier.define_singleton_method(:verify!) do |action, connection:|
        seen << [action, connection.pid, connection.uid, connection.alive!]
        true
      end
      owner = Object.new
      owner.define_singleton_method(:call) { |_input| {"records" => []} }
      @host.instance_variable_set(:@caller, verifier)
      @host.instance_variable_set(:@owner, owner)
      original = $stdin
      begin
        $stdin = reader
        @host.run(["socket"])
      ensure
        $stdin = original
      end
      assert_equal [["status", Process.pid, Process.uid, true]] * 3, seen
      assert_equal({"records" => []}, JSON.parse(writer.read))
    end
  end

  def test_unsupported_kernel_or_unrelated_pid_cannot_enter_the_owner
    with_socket do |writer, reader|
      writer.write("{}")
      writer.shutdown(Socket::SHUT_WR)
      original = reader.method(:getsockopt)
      reader.stub(:getsockopt, lambda { |level, option|
        raise Errno::ENOPROTOOPT if option == 77
        original.call(level, option)
      }) do
        assert_raises(Errno::ENOPROTOOPT) { Transport.serve(reader, caller: @admitted) { flunk } }
      end
      Transport.stub(:credentials, [Process.pid + 1, Process.uid, Process.gid]) do
        assert_raises(Auth::Refusal) { Transport.serve(reader, caller: @admitted) { flunk } }
      end
    end
  end

  def test_dead_connector_cannot_leave_its_socket_with_another_process
    skip "fork unavailable" unless Process.respond_to?(:fork)
    read_end, write_end = UNIXSocket.pair
    pid = fork do
      read_end.close
      UNIXSocket.open(@path) do |s|
        s.write("{}")
        s.shutdown(Socket::SHUT_WR)
        write_end.send_io(s)
        write_end.read(1)
      end
      exit! 0
    end
    write_end.close
    inherited = read_end.recv_io(UNIXSocket)
    accepted = @server.accept
    Transport.stub(:endpoint!, @path) do
      assert_raises(Auth::Refusal) do
        Transport.serve(accepted, caller: @admitted) do |_raw, peer|
          assert_equal pid, peer.pid
          read_end.write("x")
          assert Process.wait2(pid).last.success?
          pid = nil
          "must never be delivered"
        end
      end
    end
    assert_equal :wait_readable, inherited.recv_nonblock(1, exception: false)
  ensure
    [read_end, write_end, inherited, accepted].compact.each { |io| io.close unless io.closed? }
    Process.wait(pid) if pid
  end
end
