# frozen_string_literal: true

require "tempfile"
require_relative "execution_evidence"
require "timeout"
require "ostruct"
require "tmpdir"
require_relative "selection_resolver"
require_relative "minitest_observation"
require_relative "minitest_verdict"

module Ace
  module TestRunner
    module Molecules
      # Executes test commands and captures output
      class TestExecutor
        def initialize(command_builder: nil, timeout: nil, launch_env:)
          @command_builder = command_builder || Atoms::CommandBuilder.new
          @timeout = timeout  # In seconds, nil = no timeout
          @launch_env = launch_env  # Hermetic fixture environment for every child
        end

        def execute_tests(files, options = {})
          return empty_result if files.empty?

          Dir.mktmpdir("ace-test-observation-") do |dir|
            path = File.join(dir, "cases.json")
            command = @command_builder.build_test_command(files, options.merge(observation_path: path))
            result = execute_command(command)
            MinitestVerdict.apply(result, MinitestObservation.read(path), options, files: files)
          end
        end

        def execute_single_file(file, options = {})
          execute_tests([file], options)
        end

        def execute_command(command)
          start_time = Time.now
          stdout = ""
          stderr = ""
          status = nil

          # Launch from the hermetic fixture environment: ambient LAB_*, ACE_*,
          # provider and user configuration never reaches the test child.
          # unsetenv_others makes the fixture environment the entire child
          # environment (Process.spawn merges onto the parent by default).
          # MT_NO_AUTORUN is part of the fixture environment.
          env = @launch_env
          command = command.sub(/^MT_NO_AUTORUN=1\s+/, "") if command.is_a?(String)

          begin
            stdout, stderr, status = capture(env, command)
          rescue Timeout::Error
            stderr = "Test execution timed out after #{@timeout} seconds"
            timed_out = true
            status = OpenStruct.new(success?: false, exitstatus: 124)
          end

          end_time = Time.now

          {
            stdout: stdout,
            stderr: stderr,
            status: status,
            command: command,
            start_time: start_time,
            end_time: end_time,
            duration: end_time - start_time,
            timed_out: timed_out == true,
            success: status.success?
          }
        end

        def execute_with_progress(files, options = {}, &block)
          return empty_result if files.empty?

          options = options.merge(selection_plan: options[:selection_plan] || SelectionResolver.resolve(files))
          # Fail-fast requires per-file execution to stop on first failure
          # For performance, execute all files together unless explicitly disabled or fail-fast enabled
          if options[:per_file] == true || options[:fail_fast]
            execute_per_file_with_progress(files, options, &block)
          else
            # Execute all files in a single Ruby process for performance
            result = execute_tests(files, options)

            # Send stdout event for per-test progress parsing
            if block_given? && result[:stdout]
              yield({type: :stdout, content: result[:stdout]})
            end

            # Simulate progress callbacks for compatibility
            if block_given?
              files.each { |file| yield({type: :start, file: file}) }
              files.each { |file| yield({type: :complete, file: file, success: result[:success], duration: result[:duration] / files.size}) }
            end

            result
          end
        end

        def execute_per_file_with_progress(files, options = {}, &block)
          self.class.execute_per_file(files, options, runner: self, &block)
        end

        def self.execute_per_file(files, options, runner:)
          options = options.merge(selection_plan: options[:selection_plan] || SelectionResolver.resolve(files))
          results = []
          plan = options.fetch(:selection_plan)
          files = plan.files if plan.qualified?

          files.each do |file|
            yield({type: :start, file: file}) if block_given?

            file_plan = plan.qualified? ? plan.for_file(file) : SelectionResolver.resolve([file])
            result = runner.execute_single_file(file, options.merge(selection_plan: file_plan))
            results << result

            if block_given?
              yield({
                type: :complete,
                file: file,
                success: result[:success],
                duration: result[:duration]
              })
            end

            # Stop on first failure if fail_fast is set
            break if options[:fail_fast] && !result[:success]
          end

          merge_file_results(results, files)
        rescue Interrupt
          raise if results.nil? || results.empty?

          MinitestVerdict.interrupt(merge_file_results(results, files))
        end

        private

        # Open3.capture3 joins the child before a surrounding timeout can
        # terminate it. Own the wait and reap the child on every aborted wait.
        def capture(env, command)
          own_group = !ENV.key?(ExecutionEvidence::CHANNEL)
          Tempfile.create("ace-test-out") do |out|
            Tempfile.create("ace-test-err") do |err|
              pid = Process.spawn(env, *Array(command), unsetenv_others: true, pgroup: own_group,
                in: File::NULL, out: out, err: err)
              begin
                status = Timeout.timeout(@timeout) { Process.wait2(pid).last }
              ensure
                stop_child(pid, own_group) unless status
              end
              out.rewind
              err.rewind
              [out.read, err.read, status]
            end
          end
        end

        def stop_child(pid, own_group)
          begin
            Process.kill("KILL", own_group ? -pid : pid)
          rescue Errno::ESRCH
            # The process may already be exiting. Still collect its status.
          end
          Process.wait(pid)
        rescue Errno::ECHILD
          nil
        end

        def empty_result
          {
            stdout: "",
            stderr: "No test files found",
            status: OpenStruct.new(success?: true, exitstatus: 0),
            command: "",
            start_time: Time.now,
            end_time: Time.now,
            duration: 0.0,
            success: true
          }
        end

        def self.merge_file_results(results, files)
          merged = {
            cases: results.flat_map { |result| result.fetch(:cases) },
            incomplete_groups: results.flat_map { |result| result.fetch(:incomplete_groups, []) },
            exit_code: results.map { |result| result.fetch(:exit_code) }.max || 2,
            files: files.take(results.size),
            pending_files: files.drop(results.size),
            stdout: results.map { |r| r[:stdout] }.join("\n"),
            stderr: results.map { |r| r[:stderr] }.join("\n"),
            commands: results.map { |r| r[:command] },
            execution_outputs: results.map { |r| r[:stdout] },
            start_time: results.first[:start_time],
            end_time: results.last[:end_time],
            duration: results.sum { |r| r[:duration] },
            success: results.all? { |r| r[:success] }
          }

          # Create a synthetic status
          merged[:status] = OpenStruct.new(
            success?: merged[:success],
            exitstatus: merged[:success] ? 0 : 1
          )

          merged
        end
      end
    end
  end
end
