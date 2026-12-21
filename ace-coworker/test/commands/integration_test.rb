# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/coworker_fixture"
require_relative "../support/sibling_cli"
require "open3"
require "json"

module Ace
  module Coworker
    module CLI
      module Commands
        # End-to-end fixture: a real ace-assign assignment in a temp project,
        # driven through the package CLI as a real child process. Covers the
        # leaf .2.0 acceptance (start in a prepared worktree with the right
        # role and assignment) and the leaf .2.1 drive/verdict behavior with a
        # real added step.
        class IntegrationTest < AceCoworkerTestCase
          REPO_ROOT = File.expand_path("../../..", __dir__)
          COWORKER_BIN = AutoToolchain.cli("ace-coworker")

          def setup
            super
            @dir = Dir.mktmpdir("coworker-e2e")
            FileUtils.mkdir_p(File.join(@dir, ".ace-tasks"))
            run_git("init", "-q", @dir)
            @task_ref = "8xh.t.aaa"
            CoworkerFixture.build_task(@dir, id: @task_ref)
            run_git("-C", @dir, "add", ".ace-tasks")
            run_git("-C", @dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "tasks")

            @job = File.join(@dir, "job.yaml")
            File.write(@job, <<~YAML)
              assignment:
                name: fixture-work
                description: Drive a fixture assignment
                task_id: #{@task_ref}
              steps:
                - name: first-check
                  instructions: |
                    Verify the fixture.
            YAML
            out, err, _status = run_assign("create", "--yaml", @job)
            @assignment_id = out[/Assignment: .* \((\w+)\)/, 1]
            refute_nil @assignment_id, "ace-assign create returned no id: #{err}#{out}"

            CoworkerFixture.build_config(@dir, assignment: @assignment_id, task: @task_ref)
            copy_binstubs
          end

          def teardown
            FileUtils.remove_entry(@dir)
          end

          # The assignment probes prefer a project-root binstub; the wrapper
          # runs this checkout's ace-assign from source, the same version the
          # in-process choreography (run_assign) drives the assignment with,
          # never an installed gem whose verdict rules may differ.
          def copy_binstubs
            AutoToolchain.write_project_binstub(File.join(@dir, "bin"), "ace-assign")
          end

          def test_start_and_status_against_real_assignment
            out, err, status = run_cli(*COWORKER_BIN, "start")
            assert status.success?, "start failed: #{err}#{out}"
            assert_includes out, "role:              worker"
            assert_includes out, "--assignment #{@assignment_id}"

            out, _err, status = run_cli(*COWORKER_BIN, "status", "--format", "json")
            assert status.success?
            payload = JSON.parse(out)
            assert_equal true, payload["ready"]
            assert_equal false, payload["assignment_status"]["complete"]
          end

          def test_drive_to_completion_and_verdict_complete
            run_assign("start", "--assignment", @assignment_id)
            run_assign("finish", "--assignment", @assignment_id, "--message", "fixture step done")
            # Added check stays part of the same plan and is visible via ace-assign.
            add_yaml = File.join(@dir, "add.yaml")
            File.write(add_yaml, <<~YAML)
              steps:
                - name: extra-check
                  instructions: |
                    Additional verification added mid-run.
            YAML
            run_assign("add", "--yaml", add_yaml, "--assignment", @assignment_id)
            run_assign("start", "--assignment", @assignment_id)
            run_assign("finish", "--assignment", @assignment_id, "--message", "extra check done")

            out, _err, _status = run_cli(*COWORKER_BIN, "status", "--format", "json")
            payload = JSON.parse(out)
            assert_equal true, payload["assignment_status"]["complete"], payload.inspect
            assert_equal 2, payload["assignment_status"]["steps"].size
            assert payload["assignment_status"]["steps"].any? { |s| s["name"] == "extra-check" }
          end

          def test_status_accepts_a_verified_chain_of_failed_retries
            target = ["--assignment", @assignment_id]
            %w[010 011].each do |number|
              run_assign("start", number, *target)
              run_assign("fail", "--message", "failure #{number}", *target)
              out, err, = run_assign("retry", number, *target)
              assert_includes out, "retry of #{number}", err
            end
            run_assign("start", "012", *target)
            run_assign("finish", "012", "--message", "verified", *target)

            out, err, status = run_cli(*COWORKER_BIN, "status", "--format", "json")
            assert status.success?, "#{err}#{out}"
            snapshot = JSON.parse(out).fetch("assignment_status")
            assert_equal "completed", snapshot.fetch("state")
            assert_equal true, snapshot.fetch("complete")
            assert_equal %w[failed failed done], snapshot.fetch("steps").map { |step| step.fetch("status") }
            assert_equal [nil, "retry_of:010", "retry_of:011"], snapshot.fetch("steps").map { |step| step["added_by"] }
          end

          def test_missing_config_start_fails_with_specific_error
            File.delete(File.join(@dir, ".ace-local", "coworker", "config.yml"))
            _out, err, status = run_cli(*COWORKER_BIN, "start")
            refute status.success?
            assert_equal "not ready: .ace-local/coworker/config.yml not found", err.strip
          end

          private

          # ace-assign choreography in-process (see SiblingCli): fixture
          # state setup runs through the same CLI entry minus process boot.
          def run_assign(*argv)
            SiblingCli.run_assign(*argv, chdir: @dir)
          end

          # The package under test runs as a real process from this checkout's
          # exe/ entry (see AutoToolchain.child_environment).
          def run_cli(*argv)
            Open3.capture3(AutoToolchain.child_environment, *argv, chdir: @dir)
          end

          def run_git(*argv)
            Open3.capture3("git", *argv)
          end
        end
      end
    end
  end
end
