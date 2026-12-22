# frozen_string_literal: true

require "socket"
require "timeout"

module Ace::Lab::Auth
  module ProtectedForgejo
    # One request per AF_UNIX connection. systemd owns the listening socket
    # and passes an accepted descriptor to each short-lived owner process.
    module SocketTransport
      NAME = "systemd-socket-v1"
      PATH = "/run/ace-lab/worker-issuer.sock"
      MAX_REQUEST = 4096
      MAX_RESPONSE = 1_048_576
      PEER_PIDFD = 77 # Linux asm-generic SO_PEERPIDFD, absent from Ruby 3.4
      IO_TIMEOUT = 3
      REQUEST_TIMEOUT = 60

      module_function

      def endpoint!
        verify_path!(PATH)
        PATH
      end

      def verify_path!(name)
        raise Refusal unless File.realpath(name) == name
        stat = File.lstat(name)
        raise Refusal unless stat.socket? && stat.uid.zero? && stat.nlink == 1 && (stat.mode & 0o7777) == 0o660
        path = File.dirname(name)
        loop do
          parent = File.lstat(path)
          raise Refusal unless parent.directory? && parent.uid.zero? && (parent.mode & 0o022).zero?
          break if path == "/"
          path = File.dirname(path)
        end
        true
      end

      def credentials(socket)
        socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_PEERCRED).data.unpack("iII")
      end

      def request(input)
        raise Refusal unless input.bytesize.between?(1, MAX_REQUEST)
        Timeout.timeout(REQUEST_TIMEOUT) do
          UNIXSocket.open(endpoint!) do |socket|
            # The system manager created the listening socket. Never send
            # even request metadata to a user-owned substitute.
            raise Refusal unless credentials(socket).first(2) == [1, 0]
            socket.write(input)
            socket.shutdown(Socket::SHUT_WR)
            output = socket.read(MAX_RESPONSE + 1)
            raise Refusal unless output && output.bytesize.between?(1, MAX_RESPONSE)
            output
          end
        end
      end

      def serve(socket, caller:)
        raise Refusal unless socket.addr == ["AF_UNIX", endpoint!] &&
          socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_TYPE).int == Socket::SOCK_STREAM
        pid, uid = credentials(socket)
        raise Refusal unless pid.positive? && uid.positive?
        # Linux SO_PEERPIDFD refers to the connecting process itself,
        # including when it handed off the socket and its PID was recycled.
        # Fail closed on older kernels. Never reopen by numeric PID.
        IO.open(socket.getsockopt(Socket::SOL_SOCKET, PEER_PIDFD).int) do |handle|
          raise Refusal unless File.readlink("/proc/self/fd/#{handle.fileno}") == "anon_inode:[pidfd]" &&
            File.read("/proc/self/fdinfo/#{handle.fileno}")[/^Pid:\s+(-?\d+)$/, 1] == pid.to_s
          peer = Peer.new(pid, uid, handle)
          # Admission grants no action. Even a silent peer must match
          # a live, pinned status-capable actor before we touch its input.
          peer.alive!
          raise Refusal unless caller.verify!("status", connection: peer) == true
          raw = Timeout.timeout(IO_TIMEOUT) { socket.read(MAX_REQUEST + 1) }
          raise Refusal unless raw && raw.bytesize.between?(1, MAX_REQUEST)
          response = yield raw, peer
          raise Refusal unless response.bytesize.between?(1, MAX_RESPONSE)
          peer.alive!
          Timeout.timeout(IO_TIMEOUT) do
            socket.write(response)
            socket.shutdown(Socket::SHUT_WR)
          end
        end
      end

      class Peer
        attr_reader :pid, :uid

        def initialize(pid, uid, handle)
          @pid, @uid, @handle = pid, uid, handle
        end

        def alive!
          raise Refusal if IO.select([@handle], nil, nil, 0)
          true
        end
      end
    end
  end
end
