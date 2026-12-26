# frozen_string_literal: true

require "optparse"
require "open3"
require "rbconfig"
require_relative "../wake"
require_relative "actor_store"

module Ace
  module Wake
    class CLI
      HELP = <<~TEXT
        ace-watch — watches, timers and economical Eyes for people and every agent
        Usage: ace-watch [--actor NAME] [--json] COMMAND [OPTIONS]
          status | run [--attached]
          loop add NAME --interval SECONDS --message TEXT | list | remove NAME | tick NAME | reset NAME
          watch add NAME --path PATH --message TEXT [--redact] | list | remove NAME
          watch notify NAME --revision GENERATION --delta JSON (or --delta-stdin) | fail NAME --message ERROR
          eyes start --config PATH | observe [--scheduled] | status [FILTER]
          eyes process-reports | ack ID --revision TOKEN | deadline NAME REVISION EPOCH_MS
          eyes cancel NAME | resume --quota-verified | retire
          delivery ready [--pid PID] | active | busy [--pid PID] | suspend | settle [PI_RECEIPT ...] | settle-busy [PI_RECEIPT ...] | confirm ID | reject ID | uncertain | detach
          delivery drain | quota --message TEXT | receipt PI_RECEIPT ...
          state import (legacy wake snapshot on stdin, only into an empty actor)
        Options: --actor NAME (default self), --target NAME (default terminal), --json,
          --present (record this target's model-visible status), --defer-confirm,
          --defer-delivery (observe and retain automatic notifications without sending),
          --changes-only (Pi session starts with existing pending revisions quiet),
          --command-string TEXT (shared Pi/operator argument grammar), --help, --version
        run stays in the foreground. No command starts a model or background service.
      TEXT

      def call(argv)
        options = {actor: "self", target: "terminal"}
        parser = OptionParser.new do |o|
          o.on("--actor NAME") { |v| options[:actor] = v }
          o.on("--target NAME") { |v| options[:target] = v }
          %w[json attached present scheduled redact quota-verified defer-confirm defer-delivery changes-only delta-stdin].each do |name|
            o.on("--#{name}") { options[name.tr("-", "_").to_sym] = true }
          end
          %w[config path message revision delta command-string].each do |name|
            o.on("--#{name} VALUE") { |v| options[name.tr("-", "_").to_sym] = v }
          end
          o.on("--interval SECONDS", Float) { |v| options[:interval] = v }
          o.on("--pid PID", Integer) { |v| options[:pid] = v }
          o.on("--help", "-h") { puts HELP; return 0 }
          o.on("--version") { puts "ace-watch #{VERSION}"; return 0 }
        end
        args = parser.parse(argv.dup)
        if args.empty?
          puts HELP
          return 0
        end
        store = ActorStore.new(actor: options[:actor])
        if args == ["run"]
          run(store, options)
        else
          input = (args == ["state", "import"] || options[:delta_stdin]) ? JSON.parse($stdin.read(16 * 1024 * 1024 + 1)) : nil
          result = execute(store, args, options, input)
          if options[:json]
            puts JSON.generate(result)
          elsif !result["text"].to_s.empty?
            puts result["text"]
          end
          $stdout.flush
          if options[:target] == "terminal" && !options[:defer_confirm] && result.fetch("events", []).any?
            result["events"].each { |event| execute(store, ["delivery", "confirm", event.fetch("id")], options, nil) }
            execute(store, ["delivery", "settle"], options, nil)
          end
          result.fetch("exit_code", 0)
        end
      rescue OptionParser::ParseError, ArgumentError, JSON::ParserError, SystemCallError => e
        warn "ace-watch: #{e.message}"
        1
      end

      private

      def core_path(name)
        File.expand_path("../../../libexec/ace-watch/#{name}", __dir__)
      end

      def cli_path
        File.expand_path("../../../exe/ace-watch", __dir__)
      end

      def identity(pid)
        require "ace/runtime/molecules/process_identity"
        Ace::Runtime::Molecules::ProcessIdentity.new.capture(pid)
      end

      def execute(store, args, options, input)
        readonly = !options[:present] && !options[:command_string] &&
          (args == ["status"] || args[0..1] == ["eyes", "status"] || args[0..1] == ["delivery", "receipt"] ||
            [%w[loop list], %w[watch list]].include?(args))
        operation = lambda do |snapshot|
          request = {actor: store.actor, cwd: store.cwd, path: store.path,
            snapshot: snapshot, args: args, options: options, input: input}
          request[:runner_live] = snapshot && snapshot["runner"] && identity(snapshot["runner"]["pid"]) == snapshot["runner"]
          request[:process] = identity(options[:pid]) if options[:pid]
          result = nil
          Open3.popen3(ENV.fetch("NODE_BIN", "node"), core_path("command.js"), chdir: store.cwd) do |stdin, stdout, stderr, wait|
            errors = Thread.new { stderr.read(65_536) }
            stdin.write(JSON.generate(request)); stdin.close
            stdout.each_line do |line|
              frame = JSON.parse(line)
              if frame.key?("checkpoint")
                store.write(frame.fetch("checkpoint"))
              elsif frame.key?("result")
                result = frame.fetch("result")
              elsif frame.key?("error")
                raise ArgumentError, frame.fetch("error")
              else
                raise ArgumentError, "Invalid wake-core response"
              end
            end
            status = wait.value
            errors.value # never echo subprocess stderr or private transport responses
            raise ArgumentError, "Wake core failed; check Node availability and ace-watch status" unless status.success? && result
          end
          result
        end
        readonly ? operation.call(store.read) : store.transaction(&operation)
      end

      def run(store, options)
        store.runner do
          store.transaction do |snapshot|
            snapshot ||= {"schema" => "ace.wake.actor/v1", "actor" => store.actor, "cwd" => store.cwd,
              "subscriptions" => {"loops" => [], "watches" => [], "pending" => {}}, "targets" => {}}
            snapshot["runner"] = identity(Process.pid)
            store.write(snapshot)
          end
          request = {actor: store.actor, target: options[:target], cwd: store.cwd, path: store.path,
            json: options[:json], attached: options[:attached], deferDelivery: options[:defer_delivery],
            changesOnly: options[:changes_only], cli: [RbConfig.ruby, cli_path]}
          child = Process.spawn(ENV.fetch("NODE_BIN", "node"), core_path("runner.js"), JSON.generate(request))
          previous = %w[INT TERM].to_h { |signal| [signal, Signal.trap(signal) { Process.kill(signal, child) rescue nil }] }
          _, status = Process.wait2(child)
          status.exitstatus || 0
        ensure
          previous&.each { |signal, handler| Signal.trap(signal, handler) }
          store.transaction do |snapshot|
            if snapshot && snapshot.dig("runner", "pid") == Process.pid
              snapshot.delete("runner"); store.write(snapshot)
            end
          end
        end
      end
    end
  end
end
