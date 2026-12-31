# frozen_string_literal: true

require "json"
require "timeout"
require_relative "fixture_environment"
require_relative "../models/environment_policy"

module Ace
  module TestRunner
    module Molecules
      # Optional project planner. Its data is diagnostic and supplies no run evidence.
      class AffectedDiagnostics
        def initialize(root, planner)
          @root = root
          @planner = planner
        end

        def call(base)
          script = project_script
          fixture = FixtureEnvironment.new(policy: Models::EnvironmentPolicy.new, parent_env: ENV).build
          result = File.join(fixture.root, "plan.json")
          pid = Process.spawn(fixture.env, "node", script, base, result, chdir: @root,
            in: File::NULL, out: File::NULL, err: File::NULL, unsetenv_others: true, pgroup: true)
          status = Timeout.timeout(30) { Process.wait2(pid).last }
          pid = nil
          unless status.success? && File.file?(result) && !File.symlink?(result) && File.size(result) < 10 * 1024 * 1024
            raise Error, "Project affected diagnostics did not produce a readable plan"
          end

          data = JSON.parse(File.read(result))
          unless data.is_a?(Hash) && data["executed"] == false && data["ace_base"] == base
            raise Error, "Project affected diagnostics reported unexpected plan provenance"
          end

          data
        rescue Error, JSON::ParserError, SystemCallError, Timeout::Error => error
          {"executed" => false, "available" => false, "ace_base" => base, "reason" => error.message}
        ensure
          if pid
            begin
              Process.kill("KILL", -pid)
            rescue Errno::ESRCH
              # The process group can disappear just before the deadline.
            ensure
              begin
                Process.wait(pid)
              rescue Errno::ECHILD
                # Already reaped by the normal wait.
              end
            end
          end
          fixture&.cleanup
        end

        private

        def project_script
          unless @planner.is_a?(String) && !@planner.start_with?("/") && !@planner.split("/").include?("..")
            raise Error, "Project affected planner must use a repository-relative script"
          end

          path = File.realpath(File.expand_path(@planner, @root))
          relative = path.delete_prefix(@root + File::SEPARATOR)
          unless path.start_with?(@root + File::SEPARATOR) && File.file?(path) && relative.end_with?(".mjs") &&
              !relative.split("/").include?("node_modules")
            raise Error, "Project affected planner must be a repository-owned .mjs"
          end

          path
        end
      end
    end
  end
end
