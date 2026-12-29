# frozen_string_literal: true

require "json"
require "timeout"

module Ace
  module TestRunner
    module Molecules
      # Starts one local Node supervisor and keeps both streams on disk.
      class JavaScriptWorker
        COMPLETION_VERSION = 1

        def initialize(scope, repository, fixture, timeout:, fail_fast:)
          @scope = scope
          @repository = repository
          @fixture = fixture
          @timeout = timeout
          @fail_fast = fail_fast
        end

        def run(preflight: false)
          request = {root: @scope.root, repository: @repository.root, package: @scope.entry.fetch("name"),
                     scratch: @fixture.root, groups: @scope.groups, fail_fast: @fail_fast, preflight: preflight}
          request_path = File.join(@fixture.root, "request.json")
          completion_path = File.join(@fixture.root, "result.json")
          File.write(request_path, JSON.generate(request), mode: "wx", perm: 0o600)
          script = File.expand_path("../javascript/vitest.mjs", __dir__)
          stdout = File.join(@fixture.root, "stdout")
          stderr = File.join(@fixture.root, "stderr")
          status = launch(script, request_path, completion_path, stdout, stderr)
          observation = JSON.parse(File.read(completion_path), symbolize_names: true)
          unless valid?(observation, status, preflight: preflight)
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

        private

        def launch(script, request, completion, stdout, stderr)
          # A suite owns its worker's process group. Keep Node under that
          # group's cleanup, and own a group when the command runs directly.
          @own_group = !ENV.key?(ExecutionEvidence::CHANNEL)
          @pid = Process.spawn(@fixture.env, "node", script, request, completion,
            chdir: @scope.root, in: File::NULL, out: stdout, err: stderr,
            unsetenv_others: true, pgroup: @own_group)
          status = Timeout.timeout(@timeout) { Process.wait2(@pid).last }
          @pid = nil
          status
        end

        def terminate
          target = @own_group ? -@pid : @pid
          Process.kill("TERM", target)
          Timeout.timeout(1) { Process.wait(@pid) }
        rescue Timeout::Error
          Process.kill("KILL", target)
          Process.wait(@pid)
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        ensure
          @pid = nil
        end

        def valid?(data, status, preflight:)
          data.is_a?(Hash) && data[:version] == COMPLETION_VERSION && data[:completed] == true &&
            [0, 1, 2].include?(data[:exit_code]) && status.exitstatus == data[:exit_code] &&
            data[:cases].is_a?(Array) && data[:cases].all? { |test| valid_case?(test) } &&
            data[:groups].is_a?(Array) && data[:incomplete].is_a?(Array) &&
            (data[:exit_code] == 2 || (preflight ? data[:selected_count].to_i.positive? : data[:cases].any?)) &&
            (data[:exit_code] == 2) == data[:incomplete].any? &&
            (data[:exit_code] == 2 || (data[:exit_code] == 1) == data[:cases].any? { |test| test[:status] == "failed" })
        end

        def valid_case?(test)
          test.is_a?(Hash) && test[:package] == @scope.entry.fetch("name") &&
            %w[passed failed skipped todo pending].include?(test[:status]) &&
            test[:engine_id].is_a?(String) && test[:name].is_a?(String) &&
            @scope.groups.any? do |group|
              test.values_at(:engine, :project, :environment) == group.values_at(:engine, :project, :environment) &&
                group.fetch(:files).include?(test[:file])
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
