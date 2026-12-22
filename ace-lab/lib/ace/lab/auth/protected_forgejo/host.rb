# frozen_string_literal: true

require "socket"
require_relative "owner"

module Ace::Lab::Auth::ProtectedForgejo
  # The root operator pins a live manager supervisor independently of
  # task data. A sibling process with the same account has no such lineage.
  class Caller
    def initialize(policy)
      @policy = policy
    end

    def verify!(action, connection: nil)
      uid = Etc.getpwnam(@policy.fetch("principal")).uid
      raise Ace::Lab::Auth::Refusal unless uid.positive? &&
        @policy.fetch("boot") == File.read("/proc/sys/kernel/random/boot_id").strip
      group = @policy.fetch("cgroup")
      raise Ace::Lab::Auth::Refusal unless group.match?(%r{\A/system.slice/ace-manager-[a-zA-Z0-9_-]+\.(scope|service)\z})
      path = "/sys/fs/cgroup#{group}"
      Host.trusted!(path, :directory)
      Host.trusted!("#{path}/cgroup.procs", :file)
      if connection
        raise Ace::Lab::Auth::Refusal unless connection.uid == uid
        connection.alive!
        verify_launcher!(process(connection.pid), action, group, uid)
        return connection.alive!
      end
      raise Ace::Lab::Auth::Refusal unless ENV["SUDO_UID"] == uid.to_s
      # sudo may retain an intermediate monitor. Only permit root sudo
      # between this entry point and the pinned Ruby launcher.
      pid = Process.ppid
      4.times do
        peer = process(pid)
        if peer.fetch(:uid) == uid
          return verify_launcher!(peer, action, group, uid)
        end
        raise Ace::Lab::Auth::Refusal unless peer[:executable] == "/usr/bin/sudo" && peer[:uid].zero?
        pid = peer[:parent]
      end
      raise Ace::Lab::Auth::Refusal
    end

    private

    def verify_launcher!(peer, action, group, uid)
      script = @policy.fetch("operation")
      Host.trusted!(script, :file)
      raise Ace::Lab::Auth::Refusal unless File.basename(script) == "manager-operation.rb" &&
        peer[:uid] == uid && peer[:group] == group && peer[:executable] == "/usr/bin/ruby"
      manager = process(peer[:parent])
      raise Ace::Lab::Auth::Refusal unless manager[:uid] == uid && manager[:group] == group
      if peer[:argv] == ["/usr/bin/ruby", File.join(File.dirname(script), "manager-intake.rb")]
        Host.trusted!(peer[:argv].last, :file)
        cleanup = @policy.fetch("cleanup_parent")
        raise Ace::Lab::Auth::Refusal unless %w[status revoke].include?(action) &&
          manager.values_at(:pid, :start, :executable) == cleanup.fetch_values("pid", "start", "executable")
        Host.trusted!(manager[:executable], :file)
        return true
      end
      unless peer[:argv] == ["/usr/bin/ruby", script]
        raise Ace::Lab::Auth::Refusal unless %w[status revoke].include?(action)
        manager = report_manager!(peer, manager, group, uid)
      end
      isolated = File.join(File.dirname(script), "isolated.mjs")
      Host.trusted!(isolated, :file)
      args = @policy.fetch("manager_args")
      raise Ace::Lab::Auth::Refusal unless args.is_a?(Array) && args.all? { |s| s.is_a?(String) } &&
        manager.values_at(:uid, :group, :pid, :start, :executable, :argv) ==
          [uid, group, @policy.fetch("manager_pid"), @policy.fetch("manager_start"),
           "/usr/bin/node", ["/usr/bin/node", isolated, *args]]
      true
    end

    # Only the report command runs WorkerLease retirement. Match the fixed
    # installed chain without searching ancestors or trusting argv alone.
    def report_manager!(report, command, group, uid)
      watch = @policy.fetch("watch")
      helper = @policy.fetch("watch_command")
      recipient = @policy.fetch("recipient")
      target = @policy.fetch("watch_target")
      raise Ace::Lab::Auth::Refusal unless watch.end_with?("/bin/ace-watch") &&
        helper.end_with?("/libexec/ace-watch/command.js") &&
        recipient.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z/) &&
        target.match?(/\Api:[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}\z/)
      overseer = File.join(File.dirname(watch), "ace-overseer")
      [watch, helper, overseer].each { |path| Host.trusted!(path, :file) }
      raise Ace::Lab::Auth::Refusal unless report[:argv] ==
        ["/usr/bin/ruby", overseer, "process-reports", "--json", "--owner", recipient, "--scope", "all"] &&
        command[:executable] == "/usr/bin/node" && command[:argv] == ["node", helper]
      launcher = process(command[:parent])
      prefix = ["/usr/bin/ruby", watch, "--actor", recipient, "--target", target, "--json"]
      suffix = %w[eyes process-reports]
      raise Ace::Lab::Auth::Refusal unless launcher.values_at(:uid, :group, :executable) == [uid, group, "/usr/bin/ruby"] &&
        [prefix + suffix, prefix + ["--present"] + suffix].include?(launcher[:argv])
      process(launcher[:parent])
    end

    def process(pid)
      raise Ace::Lab::Auth::Refusal unless pid.is_a?(Integer) && pid > 1
      dir = "/proc/#{pid}"
      before = File.read("#{dir}/stat").rpartition(") ").last.split
      raw = File.binread("#{dir}/cmdline", 8193)
      raise Ace::Lab::Auth::Refusal unless raw.bytesize <= 8192 && raw.end_with?("\0")
      info = {pid: pid, uid: Integer(File.read("#{dir}/status")[/^Uid:\s+\d+\s+(\d+)/, 1]), parent: Integer(before.fetch(1)),
        start: Integer(before.fetch(19)), executable: File.readlink("#{dir}/exe"),
        argv: raw.delete_suffix("\0").split("\0", -1),
        group: File.read("#{dir}/cgroup").strip.delete_prefix("0::")}
      after = File.read("#{dir}/stat").rpartition(") ").last.split
      raise Ace::Lab::Auth::Refusal unless before.values_at(1, 19) == after.values_at(1, 19)
      info
    end
  end

  class Host
    CONFIG = "/etc/lab/ace-lab/worker-issuer"
    DIRECTORY = "/var/lib/ace-lab/worker-issuer"
    RECOVERY = "ace-lab-worker-recover.service"

    def self.trusted!(path, type, private: false)
      raise Ace::Lab::Auth::Refusal unless path.is_a?(String) && File.realpath(path) == path && File.absolute_path(path) == path
      stat = File.lstat(path)
      raise Ace::Lab::Auth::Refusal unless (type == :file ? stat.file? : stat.directory?)
      if private
        raise Ace::Lab::Auth::Refusal unless (stat.mode & 0o7777) == (type == :file ? 0o600 : 0o700) &&
          (type != :file || stat.nlink == 1)
      end
      loop do
        current = File.lstat(path)
        raise Ace::Lab::Auth::Refusal unless current.uid.zero? && !current.symlink? && (current.mode & 0o022).zero?
        break if path == "/"
        path = File.dirname(path)
      end
      true
    end

    def initialize
      raise Ace::Lab::Auth::Refusal unless Process.uid.zero? && Process.euid.zero? && Dir.pwd == "/" &&
        ENV["ACE_TOOLCHAIN"] == "installed"
      # Refuse runtimes where JSON silently ignores the parser option.
      begin
        JSON.parse('{"a":1,"a":2}', allow_duplicate_key: false)
        raise Ace::Lab::Auth::Refusal
      rescue JSON::ParserError
        # The installed parser enforces unique keys.
      end
      Process.setrlimit(:CORE, 0, 0)
      File.umask(0o077)
      self.class.trusted!(DIRECTORY, :directory, private: true)
      policy_file, key_file = %w[owner.json bearer].map { |file| File.join(CONFIG, file) }
      [policy_file, key_file].each { |file| self.class.trusted!(file, :file, private: true) }
      @policy = JSON.parse(File.read(policy_file), allow_duplicate_key: false)
      @caller = Caller.new(@policy)
      @key_file = key_file
    end

    def owner
      @owner ||= Owner.new(@policy, store: Ace::Lab::Auth::LeaseStore.new(DIRECTORY),
        admin: Admin.new(@policy.fetch("origin"), @policy.fetch("account"), File.read(@key_file).strip),
        guard: method(:arm!))
    end

    def run(args)
      case args
      when ["recover"] then owner.recover
      when ["operation"]
        raise Ace::Lab::Auth::Refusal if @policy.key?("transport")
        raw = Timeout.timeout(3) { $stdin.read(4097) }
        raise Ace::Lab::Auth::Refusal if raw.bytesize > 4096
        $stdout.write(operation(raw))
      when ["socket"]
        raise Ace::Lab::Auth::Refusal unless @policy["transport"] == SocketTransport::NAME
        socket = UNIXSocket.for_fd($stdin.fileno)
        socket.autoclose = false
        SocketTransport.serve(socket) { |raw, peer| operation(raw, peer) }
      else
        raise Ace::Lab::Auth::Refusal unless args.size == 2 && args.first == "deadline" && args.last.match?(/\Alease-[a-f0-9]{16}\z/)
        owner.deadline(args.last) do
          path = ENV.fetch("NOTIFY_SOCKET").sub(/\A@/) { "\0" }
          Socket.open(:UNIX, :DGRAM) { |s| s.send("READY=1", 0, Socket.sockaddr_un(path)) }
        end
      end
    end

    private

    def operation(raw, connection = nil)
      @connection = connection
      input = JSON.parse(raw, allow_duplicate_key: false)
      @caller.verify!(input.fetch("action"), connection: @connection)
      result = owner.call(input)
      @caller.verify!(input.fetch("action"), connection: @connection)
      JSON.generate(result)
    ensure
      @connection = nil
    end

    def arm!(id)
      @caller.verify!("issue", connection: @connection)
      unit = "ace-lab-worker-deadline@#{id}.service"
      Timeout.timeout(10) do
        control("is-enabled", RECOVERY)
        control("is-active", RECOVERY)
        control("start", unit)
        control("is-active", unit)
        @caller.verify!("issue", connection: @connection)
      end
    end

    def control(*args)
      raise Ace::Lab::Auth::Refusal unless system("/usr/bin/systemctl", "--quiet", *args,
        in: File::NULL, out: File::NULL, err: File::NULL, unsetenv_others: true)
    end
  end
end
