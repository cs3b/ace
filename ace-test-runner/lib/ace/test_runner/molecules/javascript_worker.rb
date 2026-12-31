# frozen_string_literal: true

require "json"
require "timeout"

module Ace
  module TestRunner
    module Molecules
      # Starts one local Node supervisor and keeps both streams on disk.
      class JavaScriptWorker
        COMPLETION_VERSION = 1
        ADAPTERS = {"vitest" => "vitest", "node" => "node", "script" => "node", "playwright" => "playwright"}.freeze

        def initialize(scope, repository, fixture, timeout:, fail_fast:)
          @scope = scope
          @repository = repository
          @fixture = fixture
          @timeout = timeout
          @fail_fast = fail_fast
        end

        def run(preflight: false, artifacts: nil)
          batches = @scope.groups.chunk_while do |left, right|
            adapter(left) == adapter(right) && left[:engine_root] == right[:engine_root]
          end.to_a
          if !preflight && batches.size > 1 && @scope.groups.any? { |group| group[:native_cases] || group[:lines] }
            outcome = run(preflight: true)
            return outcome unless outcome.fetch(:exit_code).zero?
          end
          observations = []
          batches.each_with_index do |groups, index|
            outcome = observe(groups, preflight: preflight, index: index, artifacts: artifacts)
            observations << outcome
            if outcome[:refusal] || [2, 130].include?(outcome[:exit_code]) || (@fail_fast && outcome[:exit_code] == 1)
              outcome[:pending_files] = Array(outcome[:pending_files]) + batches.drop(index + 1).flatten.flat_map { |group| group.fetch(:files) }
              break
            end
          end
          combine(observations)
        end

        private

        def adapter(group)
          ADAPTERS.fetch(group.fetch(:engine))
        end

        def observe(groups, preflight:, index:, artifacts:)
          phase = preflight ? "prepare" : "execute"
          scratch = File.join(@fixture.root, "#{phase}-#{index}")
          Dir.mkdir(scratch, 0o700)
          request = {root: @scope.root, repository: @repository.root, package: @scope.entry.fetch("name"),
                     target: @scope.target, scratch: scratch, groups: groups, fail_fast: @fail_fast,
                     preflight: preflight, artifacts: artifacts}
          request_path = File.join(scratch, "request.json")
          completion_path = File.join(scratch, "result.json")
          File.write(request_path, JSON.generate(request), mode: "wx", perm: 0o600)
          script = File.expand_path("../javascript/#{adapter(groups.first)}.mjs", __dir__)
          stdout = File.join(scratch, "stdout")
          stderr = File.join(scratch, "stderr")
          status = launch(script, request_path, completion_path, stdout, stderr, groups.first.fetch(:engine_root, @scope.root))
          if status.exitstatus == 130 || status.termsig == Signal.list.fetch("INT")
            return incomplete("JavaScript execution interrupted", stdout, stderr, kind: "interrupted", exit_code: 130)
          end
          observation = JSON.parse(File.read(completion_path), symbolize_names: true)
          unless valid?(observation, status, groups, preflight: preflight)
            raise Error, "Mismatched JavaScript engine completion evidence"
          end
          observation.merge(stdout: stdout, stderr: stderr)
        rescue Timeout::Error
          incomplete("JavaScript execution timed out after #{@timeout} seconds", stdout, stderr, kind: "timeout")
        rescue Interrupt
          incomplete("JavaScript execution interrupted", stdout, stderr, kind: "interrupted", exit_code: 130)
        rescue Error, JSON::ParserError, SystemCallError => e
          incomplete("JavaScript execution evidence unavailable", stdout, stderr, diagnostic: e.message)
        ensure
          terminate if @pid
        end

        def combine(observations)
          keys = %i[cases filtered_cases groups incomplete pending_files operations stdout stderr]
          keys.to_h { |key| [key, observations.flat_map { |item| Array(item[key]) }] }.merge(
            exit_code: observations.map { |item| item.fetch(:exit_code) }.max,
            refusal: observations.filter_map { |item| item[:refusal] }.first,
            runtime: observations.reduce({}) { |runtime, item| runtime.merge(item.fetch(:runtime, {})) }
          )
        end

        def launch(script, request, completion, stdout, stderr, directory)
          # A suite owns its worker's process group. Keep Node under that
          # group's cleanup, and own a group when the command runs directly.
          @own_group = !ENV.key?(ExecutionEvidence::CHANNEL)
          launcher = @scope.launcher
          command = [launcher, script, request, completion].compact
          node = @scope.node_executable(@fixture.env, directory)
          @pid = Process.spawn(@fixture.env, node, *command,
            chdir: directory, in: File::NULL, out: stdout, err: stderr,
            unsetenv_others: true, pgroup: @own_group)
          status = Timeout.timeout(@timeout) { Process.wait2(@pid).last }
          @pid = nil
          status
        end

        def terminate
          pid = @pid
          target = @own_group ? -pid : pid
          begin
            Process.kill("TERM", target)
            Timeout.timeout(@scope.launcher ? 30 : 1) { Process.wait(pid) }
          rescue Timeout::Error
            Process.kill("KILL", target)
            Process.wait(pid)
          ensure
            # Direct invocations own the whole group. With a suite the
            # monitor performs this cleanup once the package exits.
            Process.kill("KILL", -pid) if @own_group
          end
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        ensure
          @pid = nil
        end

        def valid?(data, status, groups, preflight:)
          data.is_a?(Hash) && data[:version] == COMPLETION_VERSION && data[:completed] == true &&
            [0, 1, 2].include?(data[:exit_code]) && status.exitstatus == data[:exit_code] &&
            data[:cases].is_a?(Array) && data[:cases].all? { |test| valid_case?(test, groups) } &&
            data[:groups].is_a?(Array) && data[:incomplete].is_a?(Array) &&
            valid_operations?(data.fetch(:operations, []), groups) &&
            (data[:exit_code] == 2 || (preflight ? data[:selected_count].to_i.positive? : data[:cases].any? || data.fetch(:operations, []).any?)) &&
            (data[:exit_code] == 2) == data[:incomplete].any? &&
            (data[:exit_code] == 2 || (data[:exit_code] == 1) == (data[:cases] + data.fetch(:operations, [])).any? { |trial| trial[:status] == "failed" })
        end

        def valid_case?(test, groups)
          test.is_a?(Hash) && test[:package] == @scope.entry.fetch("name") &&
            %w[passed failed skipped todo pending cancelled].include?(test[:status]) &&
            test[:engine_id].is_a?(String) && test[:name].is_a?(String) &&
            groups.any? do |group|
              if group[:case_receipt]
                valid_observed_case?(test, group)
              else
                test.values_at(:engine, :project) == group.values_at(:engine, :project) &&
                  test[:environment] == group.fetch(:file_environments, {}).fetch(test[:file], group[:environment]) &&
                  group.fetch(:files).include?(test[:file])
              end
            end
        end

        def valid_observed_case?(test, group)
          file = test[:file]
          test[:engine] == "vitest" && group[:case_receipt].include?(test[:phase]) &&
            test[:independently_selectable] == false && file.is_a?(String) &&
            file.start_with?(@scope.root + File::SEPARATOR) && File.file?(file) && File.realpath(file) == file
        end

        def valid_operations?(operations, groups)
          operations.is_a?(Array) && operations.all? do |operation|
            operation.is_a?(Hash) && %w[passed failed unavailable].include?(operation[:status]) &&
              groups.any? { |group| group[:engine] == "script" && group[:project] == operation[:name] && group[:files] == [operation[:file]] }
          end
        end

        def incomplete(reason, stdout, stderr, diagnostic: nil, kind: "incomplete", exit_code: 2)
          {exit_code: exit_code, cases: [], groups: [], runtime: {},
           incomplete: [{kind: kind, files: @scope.groups.flat_map { |group| group.fetch(:files) },
                         reason: reason, diagnostic: diagnostic}], stdout: stdout, stderr: stderr}
        end
      end
    end
  end
end
