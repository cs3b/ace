# frozen_string_literal: true

require "open3"
require "json"
require "timeout"

require "ace/support/cli/toolchain"

module Ace
  module TestRunner
    module Suite
      class ProcessMonitor
        INSTALLED_WORKER_BOOTSTRAP = <<~'RUBY'
          specifications = ARGV.shift(Integer(ARGV.shift)).map do |path|
            Gem::Specification.load(path) || abort("Installed ACE worker gem specification is unavailable")
          end
          # Activating a dependent first lets RubyGems pick another installation
          # of the same version (for example pp loading an ambient prettyprint).
          pending = specifications.to_h { |spec| [spec.name, spec] }
          activate = lambda do |name|
            spec = pending.delete(name)
            next unless spec

            spec.runtime_dependencies.each { |dependency| activate.call(dependency.name) }
            spec.activate
          end
          specifications.each { |spec| activate.call(spec.name) }
          unless specifications.all? { |spec| Gem.loaded_specs[spec.name]&.loaded_from == spec.loaded_from }
            abort("Installed ACE worker gem selection changed")
          end
          runner = Gem.loaded_specs.fetch("ace-test-runner")
          executable = File.join(runner.full_gem_path, runner.bindir, "ace-test")
          unless File.executable?(executable) && File.realpath(executable).start_with?("#{File.realpath(runner.full_gem_path)}/")
            abort("Installed ACE worker executable is unavailable or outside its gem")
          end
          load executable
        RUBY

        attr_reader :processes, :max_parallel, :peak_parallel

        def initialize(max_parallel = 10, package_timeout: nil, termination_grace_period: 1.0, clock: nil,
          environment_policy: Models::EnvironmentPolicy.new)
          unless max_parallel.is_a?(Integer) && max_parallel.positive?
            raise ArgumentError, "Suite worker limit must be a positive integer"
          end
          @max_parallel = max_parallel
          @package_timeout = package_timeout
          @termination_grace_period = termination_grace_period
          @environment_policy = environment_policy
          @clock = clock || -> { Time.now }
          @processes = {}
          @peak_parallel = 0
          @queue = []
          @completed = []
        end

        def start_package(package, test_options, &callback)
          # Queue the package if we're at max capacity
          if @processes.size >= @max_parallel
            @queue << {package: package, options: test_options, callback: callback}
            callback.call(package, {status: :waiting}, nil) if callback
            return
          end

          package["entry_id"] ||= SecureRandom.uuid
          evidence = Molecules::ExecutionEvidence.new(package_path: package["path"],
            package: package["name"], entry_id: package["entry_id"], lineage: package["lineage"],
            native_cases: package["native_cases"], parent_pid: Process.pid)

          # Build command
          cmd = build_command(package, test_options)

          # Launch each package from its own hermetic fixture environment so
          # parallel workers never share (or leak) ambient Lab/ACE/user state.
          # Suite-level fixture configuration propagates to the package worker
          # through the runner-internal channel; the worker merges it under its
          # own runner configuration and the channel never reaches test children.
          fixture_environment = Molecules::FixtureEnvironment.new(
            policy: @environment_policy,
            parent_env: ENV.to_h
          ).build
          # This child is operational ACE, not a test process. Restore only the
          # selected runtime through its owner; its test children will apply the
          # hermetic policy again. Never bootstrap installed ACE from a checkout.
          if Ace::Support::Cli::Toolchain.installed?
            fixture_environment.env.merge!(Ace::Support::Cli::Toolchain.child_environment)
          end
          fixture_environment.env[Models::EnvironmentPolicy::SUITE_CHANNEL_KEY] =
            @environment_policy.channel_payload

          fixture_environment.env[Molecules::ExecutionEvidence::CHANNEL] =
            evidence.channel(supervisor_fixture: fixture_environment.root)

          start_time = now
          stdin, stdout, stderr, thread = Open3.popen3(
            fixture_environment.env, *cmd, chdir: package["path"], pgroup: true, unsetenv_others: true
          )

          @processes[package["entry_id"]] = {
            evidence: evidence,
            save_reports: test_options.fetch("save_reports", true),
            package: package,
            thread: thread,
            stdout: stdout,
            stderr: stderr,
            stdin: stdin,
            start_time: start_time,
            callback: callback,
            fixture_environment: fixture_environment,
            output: +"",
            stderr_output: +"",
            test_count: 0,
            tests_run: 0,
            dots: +"",
            timeout: @package_timeout,
            pid: thread.pid,
            pgid: thread.pid,
            terminating: false,
            timeout_triggered: false,
            terminated_by: nil,
            terminate_at: nil
          }

          @peak_parallel = [@peak_parallel, @processes.size].max

          # Initial callback
          callback.call(package, {status: :running, start_time: start_time}, nil) if callback
        end

        def check_processes
          @processes.each do |name, process_info|
            package = process_info[:package]
            thread = process_info[:thread]
            callback = process_info[:callback]

            stdout_chunk = drain_stream(process_info[:stdout], process_info[:output])
            stderr_chunk = drain_stream(process_info[:stderr], process_info[:stderr_output])

            parse_progress(process_info, stdout_chunk) if stdout_chunk && !stdout_chunk.empty?

            if callback && ((stdout_chunk && !stdout_chunk.empty?) || (stderr_chunk && !stderr_chunk.empty?))
              elapsed = now - process_info[:start_time]
              callback.call(package, {
                status: :running,
                progress: process_info[:tests_run],
                total: process_info[:test_count],
                dots: process_info[:dots],
                elapsed: elapsed
              }, stdout_chunk)
            end

            enforce_timeout(process_info)

            # Check if process completed
            unless thread.alive?
              elapsed = now - process_info[:start_time]
              status = thread.value
              exit_status = status.exitstatus
              process_info[:terminated_by] = :interrupt if status.termsig == Signal.list.fetch("INT") || exit_status == 130

              reap_descendants(process_info)
              collect_remaining_output(process_info)
              close_streams(process_info)
              begin
                process_info[:fixture_environment]&.cleanup
              rescue SystemCallError => e
                process_info[:cleanup_error] = "Fixture cleanup failed: #{e.message}"
              end
              results = build_results(process_info, elapsed, exit_status)

              # Final callback
              if callback
                # Completion evidence and child outcome must both permit success.
                success_status = results[:success] == true

                callback.call(package, {
                  status: :completed,
                  completed: true,
                  success: success_status,
                  exit_code: exit_status,
                  verdict: results.fetch(:exit_code),
                  elapsed: elapsed,
                  timed_out: process_info[:timeout_triggered],
                  interrupted: process_info[:terminated_by] == :interrupt,
                  results: results
                }, process_info[:output])
              end

              # Remove from active processes
              @completed << name
            end
          end

          # Remove completed processes
          @completed.each { |name| @processes.delete(name) }
          @completed.clear

          # Start queued processes if we have capacity
          while @processes.size < @max_parallel && !@queue.empty?
            queued = @queue.shift
            start_package(queued[:package], queued[:options], &queued[:callback])
          end
        end

        def running?
          !@processes.empty? || !@queue.empty?
        end

        def discard_queue
          @queue.clear
        end

        def stop_all(reason: :interrupt)
          @queue.clear

          @processes.each_value do |process_info|
            terminate_process_group(process_info, signal: "TERM", reason: reason)
          end

          deadline = now + @termination_grace_period
          while @processes.values.any? { |info| info[:thread].alive? } && now < deadline
            sleep 0.05
          end

          @processes.each_value do |process_info|
            next unless process_info[:thread].alive?

            terminate_process_group(process_info, signal: "KILL", reason: reason)
          end

          @processes.each_value do |process_info|
            begin
              Timeout.timeout(0.5) { process_info[:thread].value if process_info[:thread].alive? }
            rescue Timeout::Error, StandardError
              nil
            end
          end

          # Capture trustworthy partial counts and interruption outcome before cleanup.
          check_processes
          @processes.each_value do |process_info|
            close_streams(process_info)
            process_info[:fixture_environment]&.cleanup
          end
          @processes.clear
          @completed.clear
        end

        def wait_all
          while running?
            check_processes
            sleep 0.1
          end
        end

        private

        def build_command(package, options)
          # Installed workers activate the parent's gem selection from the
          # installed specifications. The worker's fixture strips the ambient
          # Bundler bootstrap and RubyGems launchers can select newer versions.
          cmd_parts = if Ace::Support::Cli::Toolchain.installed?
            installed_worker_command
          else
            [RbConfig.ruby, Gem.bin_path("bundler", "bundle"), "exec", RbConfig.ruby, ace_test_executable]
          end

          # Suite package execution intentionally bypasses grouped mode so each
          # package runs its full target scope as one batch under suite orchestration.
          cmd_parts << "--package" << package.fetch("path")
          cmd_parts << (options.fetch("run_in_single_batch", true) ? "--run-in-single-batch" : "--run-in-sequence")

          format = options.fetch("format", "progress")
          cmd_parts << "--format" << format

          # Add other options
          cmd_parts << "--no-save-reports" unless options.fetch("save_reports", true)
          cmd_parts << "--fail-fast" if options["fail_fast"]
          cmd_parts << "--no-color" unless options.fetch("color", true)
          if options["report_dir"]
            short_name = package["name"].to_s.sub(/\Aace-/, "")
            pkg_report_dir = File.join(options["report_dir"], short_name)
            cmd_parts << "--report-dir" << pkg_report_dir
          end

          seed = package["seed"] || options["seed"]
          cmd_parts.concat(["--seed", seed.to_s]) if seed
          %w[module filter config_path profile max_display].each do |key|
            cmd_parts.concat(["--#{key.tr('_', '-')}", options[key].to_s]) if options[key]
          end
          %w[direct subprocess per_file verbose].each do |key|
            cmd_parts << "--#{key.tr('_', '-')}" if options[key]
          end

          target = options["target"]
          cmd_parts << "--target" << target if target && !target.to_s.empty?
          cmd_parts.concat(Array(package["selectors"]))

          cmd_parts
        end

        def installed_worker_command
          Ace::Support::Cli::Toolchain.verify_loaded!
          # Bundler can load a default library without registering its gem.
          # Preserve the shipped defaults as well as explicitly selected gems.
          specifications = Gem::Specification.default_stubs.to_h { |spec| [spec.name, spec.loaded_from] }
            .merge(Gem.loaded_specs.transform_values(&:loaded_from)).values
          [RbConfig.ruby, "-e", INSTALLED_WORKER_BOOTSTRAP, "--", specifications.size.to_s, *specifications]
        end

        def ace_test_executable
          File.expand_path("../../../../exe/ace-test", __dir__)
        end

        def now
          @clock.call
        end

        def enforce_timeout(process_info)
          timeout = process_info[:timeout]
          return unless timeout

          elapsed = now - process_info[:start_time]

          if !process_info[:timeout_triggered] && elapsed > timeout
            process_info[:timeout_triggered] = true
            process_info[:terminate_at] = now + @termination_grace_period
            terminate_process_group(process_info, signal: "TERM", reason: :timeout)
          elsif process_info[:timeout_triggered] && process_info[:thread].alive? && process_info[:terminate_at] && now >= process_info[:terminate_at]
            terminate_process_group(process_info, signal: "KILL", reason: :timeout)
            process_info[:terminate_at] = nil
          end
        end

        # A package leader may exit before a timed-out child or its engine
        # workers. Close the owned group before reading inherited pipes to EOF.
        def reap_descendants(process_info)
          pgid = process_info.fetch(:pgid)
          return unless pgid.is_a?(Integer) && pgid > 1 && pgid != Process.getpgrp

          Process.kill("TERM", -pgid)
          deadline = now + @termination_grace_period
          while now < deadline
            Process.kill(0, -pgid)
            sleep 0.02
          end
          Process.kill("KILL", -pgid)
        rescue Errno::ESRCH
          nil
        rescue Errno::EPERM
          process_info[:cleanup_error] = "Could not terminate remaining package processes"
        end

        def terminate_process_group(process_info, signal:, reason:)
          process_info[:terminated_by] = reason
          process_info[:terminating] = true
          Process.kill(signal, -process_info[:pgid])
        rescue Errno::ESRCH, Errno::EPERM
          nil
        end

        def drain_stream(io, buffer)
          return nil unless io && !io.closed?

          chunk = +""
          loop do
            ready = IO.select([io], nil, nil, 0)
            break unless ready

            chunk << io.read_nonblock(4096)
          end

          buffer << chunk unless chunk.empty?
          chunk
        rescue IO::WaitReadable, EOFError
          buffer << chunk unless chunk.empty?
          chunk
        rescue IOError
          nil
        end

        def collect_remaining_output(process_info)
          process_info[:output] << safe_read(process_info[:stdout])
          process_info[:stderr_output] << safe_read(process_info[:stderr])
        end

        def safe_read(io)
          return "" unless io && !io.closed?

          io.read
        rescue StandardError
          ""
        end

        def close_streams(process_info)
          %i[stdout stderr stdin].each do |stream|
            begin
              process_info[stream]&.close
            rescue StandardError
              nil
            end
          end
        end

        def build_results(process_info, elapsed, exit_status)
          snapshot = begin
            process_info[:evidence].read(pid: process_info[:pid], save_reports: process_info[:save_reports])
          rescue Ace::TestRunner::Error => e
            {total: 0, passed: 0, failed: 0, errors: 0, skipped: 0, assertions: 0,
             duration: elapsed, success: false, exit_code: 2, error: e.message}
          end
          results = snapshot.merge(tests: snapshot[:total], failures: snapshot[:failed],
            execution_id: process_info[:evidence].identity, completion_path: process_info[:evidence].path)
          reason = if process_info[:timeout_triggered]
            "Timed out after #{process_info[:timeout]} seconds"
          elsif process_info[:terminated_by] == :interrupt
            "Interrupted before completion"
          elsif process_info[:cleanup_error]
            process_info[:cleanup_error]
          elsif snapshot[:completed] && exit_status != results[:exit_code]
            failure_message_for(process_info, exit_status)
          elsif !snapshot[:completed] && !process_info[:stderr_output].to_s.strip.empty?
            [snapshot[:error], failure_message_for(process_info, exit_status)].join("\n")
          end
          if reason
            results[:success] = false
            results[:exit_code] = process_info[:terminated_by] == :interrupt ? 130 : 2
            results[:error] = reason
          end
          results.freeze
        end

        def failure_message_for(process_info, exit_status)
          stderr = process_info[:stderr_output].to_s.strip
          stderr.empty? ? "ace-test exited with status #{exit_status.inspect}" : stderr
        end

        def parse_progress(process_info, chunk)
          # Count dots, F, E, S in the output for progress
          dots = chunk.scan(/[.FES]/).join
          process_info[:dots] << dots
          process_info[:tests_run] += dots.length

          # Try to extract total test count from output
          if process_info[:test_count] == 0 && chunk =~ /Running (\d+)(?:\/\d+)? test files/
            process_info[:test_count] = $1.to_i * 10  # Estimate tests per file
          elsif chunk =~ /(\d+) tests?,/
            process_info[:test_count] = $1.to_i
          end
        end
      end
    end
  end
end
