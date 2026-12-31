# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/test_runner/suite"
require "tmpdir"
require "minitest/mock"

module Ace
  module TestRunner
    module Suite
      class ProcessMonitorTest < Minitest::Test
        def test_refuses_a_worker_limit_that_would_never_dispatch
          assert_raises(ArgumentError) { ProcessMonitor.new(0) }
        end

        def test_build_command_forces_single_batch_for_suite_execution
          skip checkout_monitor_definition_notice unless checkout_monitor_definition_live?

          monitor = ProcessMonitor.new
          package = {"name" => "ace-sample", "path" => "/tmp/ace-sample"}

          command = nil
          Ace::Support::Cli::Toolchain.stub(:installed?, false) do
            command = monitor.send(:build_command, package, {
              "format" => "progress",
              "save_reports" => false,
              "fail_fast" => true,
              "color" => false,
              "report_dir" => "/tmp/reports"
            })
          end

          assert_includes command, "--run-in-single-batch"
          assert_equal [RbConfig.ruby, Gem.bin_path("bundler", "bundle"), "exec", RbConfig.ruby,
            monitor.send(:ace_test_executable), "--package", "/tmp/ace-sample", "--run-in-single-batch", "--format", "progress",
            "--no-save-reports", "--fail-fast", "--no-color", "--report-dir", "/tmp/reports/sample"], command
        end

        def test_installed_suite_worker_command_preserves_selected_specifications
          skip checkout_monitor_definition_notice unless checkout_monitor_definition_live?

          monitor = ProcessMonitor.new
          package = {"name" => "ace-sample", "path" => "/tmp/ace-sample"}
          command = nil
          Ace::Support::Cli::Toolchain.stub(:installed?, true) do
            Ace::Support::Cli::Toolchain.stub(:verify_loaded!, nil) do
              command = monitor.send(:build_command, package, {"format" => "progress"})
            end
          end

          assert_equal [RbConfig.ruby, "-e", ProcessMonitor::INSTALLED_WORKER_BOOTSTRAP, "--"], command.first(4)
          count = Integer(command.fetch(4))
          specifications = command.slice(5, count)
          assert_empty Gem.loaded_specs.values.map(&:loaded_from) - specifications
          default_specs = Gem::Specification.default_stubs.reject { |spec| Gem.loaded_specs.key?(spec.name) }
          assert_empty default_specs.map(&:loaded_from) - specifications
          assert_equal ["--package", "/tmp/ace-sample",
            "--run-in-single-batch", "--format", "progress"], command.drop(5 + count)
        end

        def test_installed_worker_pins_dependencies_before_activating_their_consumers
          Dir.mktmpdir do |root|
            selected = File.join(root, "selected")
            ambient = File.join(root, "ambient")
            dependency = write_spec(selected, "worker-support")
            other = write_spec(ambient, "worker-support")
            runner = write_spec(selected, "ace-test-runner", dependency: "worker-support")
            bin = File.join(selected, "gems", "ace-test-runner-1.0", "bin", "ace-test")
            FileUtils.mkdir_p(File.dirname(bin))
            File.write(bin, 'puts Gem.loaded_specs.fetch("worker-support").loaded_from')
            File.chmod(0o755, bin)

            env = {"GEM_HOME" => ambient, "GEM_PATH" => ambient, "HOME" => root}
            bootstrap = ProcessMonitor::INSTALLED_WORKER_BOOTSTRAP
            args = ["--", "2", runner, dependency]
            output, error, status = Open3.capture3(env, RbConfig.ruby, "-e", bootstrap, *args, unsetenv_others: true)
            assert status.success?, error
            assert_equal dependency, output.strip

            # A different specification already activated by Ruby cannot be replaced safely.
            preload = "Gem::Specification.load(#{other.inspect}).activate\n"
            output, error, status = Open3.capture3(env, RbConfig.ruby, "-e", preload + bootstrap, *args, unsetenv_others: true)
            refute status.success?
            assert_empty output
            assert_includes error, "Installed ACE worker gem selection changed"
          end
        end

        class FakeProcessMonitor < ProcessMonitor
          def initialize(command_map:, **kwargs)
            max_parallel = kwargs.delete(:max_parallel) || 10
            super(max_parallel, **kwargs)
            @command_map = command_map
          end

          private

          def build_command(package, _options)
            @command_map.fetch(package["name"])
          end
        end

        def test_worker_exit_cleans_a_descendant_that_ignores_term_before_reusing_the_slot
          Dir.mktmpdir do |tmpdir|
            package = package_config(tmpdir, "ace-early-exit")
            marker = File.join(tmpdir, "descendant")
            leader = <<~RUBY
              pid = spawn(RbConfig.ruby, "-e", "trap('TERM', 'IGNORE'); File.write(ARGV.first, Process.pid); sleep 10",
                ARGV.first, out: File::NULL, err: File::NULL)
              sleep 0.01 until File.exist?(ARGV.first)
              exit 2
            RUBY
            monitor = FakeProcessMonitor.new(command_map: {"ace-early-exit" => [RbConfig.ruby, "-e", leader, marker]},
              max_parallel: 1, package_timeout: 5, termination_grace_period: 0.05)
            monitor.start_package(package, {}) { |_package, _status, _output| }
            wait_until(timeout: 5) do
              monitor.check_processes
              !monitor.running?
            end
            pid = Integer(File.read(marker))
            wait_until(timeout: 2) { process_dead?(pid) }
            assert process_dead?(pid)
          ensure
            monitor&.stop_all if monitor&.running?
          end
        end

        def test_timeout_kills_slow_package_and_starts_queued_package
          Dir.mktmpdir do |tmpdir|
            slow_pkg = package_config(tmpdir, "ace-slow")
            fast_pkg = package_config(tmpdir, "ace-fast")
            statuses = Hash.new { |hash, key| hash[key] = [] }

            monitor = FakeProcessMonitor.new(
              command_map: {
                "ace-slow" => ["ruby", "-e", "sleep 5"],
                "ace-fast" => ["ruby", "-e", "puts '1 tests, 1 assertions, 0 failures, 0 errors (0.01s)'"]
              },
              max_parallel: 1,
              # Keep the slow package well above the timeout threshold while giving the
              # queued fast package enough headroom to start under suite-wide load.
              package_timeout: 1.0,
              termination_grace_period: 0.05
            )

            [slow_pkg, fast_pkg].each do |pkg|
              monitor.start_package(pkg, {}) do |package, status, _output|
                statuses[package["name"]] << status.dup
              end
            end

            wait_until(timeout: 5) do
              monitor.check_processes
              !monitor.running?
            end

            slow_status = statuses["ace-slow"].find { |status| status[:completed] }
            fast_status = statuses["ace-fast"].find { |status| status[:completed] }

            refute_nil slow_status
            refute_nil fast_status
            assert slow_status[:timed_out]
            refute slow_status[:success]
            assert_equal "Timed out after 1.0 seconds", slow_status.dig(:results, :error)
            refute fast_status[:success]
            assert_match(/completion evidence/, fast_status.dig(:results, :error))
          end
        end

        def test_stop_all_terminates_active_package_processes
          Dir.mktmpdir do |tmpdir|
            pkg = package_config(tmpdir, "ace-slow")

            monitor = FakeProcessMonitor.new(
              command_map: {
                "ace-slow" => ["ruby", "-e", "sleep 5"]
              },
              max_parallel: 1,
              package_timeout: 10,
              termination_grace_period: 0.05
            )

            monitor.start_package(pkg, {}) { |_package, _status, _output| }
            pid = monitor.processes.fetch(pkg["entry_id"])[:pid]

            monitor.stop_all(reason: :interrupt)

            assert_empty monitor.processes
            assert process_dead?(pid), "expected package subprocess #{pid} to be terminated"
          end
        end

        def test_build_command_includes_target_when_configured
          skip checkout_monitor_definition_notice unless checkout_monitor_definition_live?

          monitor = ProcessMonitor.new
          package = {"name" => "ace-test-runner", "path" => "."}
          options = {"format" => "progress", "target" => "feat"}

          command = nil
          Ace::Support::Cli::Toolchain.stub(:installed?, false) do
            command = monitor.send(:build_command, package, options)
          end

          assert_equal [RbConfig.ruby, Gem.bin_path("bundler", "bundle"), "exec", RbConfig.ruby,
            monitor.send(:ace_test_executable)], command.first(5)
          assert_equal "feat", command.last
        end

        def test_build_command_omits_target_when_not_configured
          skip checkout_monitor_definition_notice unless checkout_monitor_definition_live?

          monitor = ProcessMonitor.new
          package = {"name" => "ace-test-runner", "path" => "."}
          options = {"format" => "progress"}

          command = nil
          Ace::Support::Cli::Toolchain.stub(:installed?, false) do
            command = monitor.send(:build_command, package, options)
          end

          refute_includes command, "e2e"
        end

        def test_nonzero_exit_does_not_reuse_stale_summary
          Dir.mktmpdir do |tmpdir|
            pkg = package_config(tmpdir, "ace-stale")
            report_root = File.join(tmpdir, ".ace-local", "test", "reports")
            reports_dir = File.join(report_root, "stale", "latest")
            summary_path = File.join(reports_dir, "summary.json")
            FileUtils.mkdir_p(reports_dir)
            File.write(summary_path, JSON.generate({
              total: 12, passed: 12, failed: 0, errors: 0, skipped: 0, duration: 0.2, success: true
            }))
            stale_time = Time.now - 60
            File.utime(stale_time, stale_time, summary_path)

            statuses = []
            monitor = FakeProcessMonitor.new(
              command_map: {
                "ace-stale" => ["ruby", "-e", "warn 'boom'; exit 1"]
              },
              max_parallel: 1
            )

            monitor.start_package(pkg, {"report_dir" => report_root}) do |_package, status, _output|
              statuses << status.dup
            end

            wait_until(timeout: 5) do
              monitor.check_processes
              !monitor.running?
            end

            final_status = statuses.find { |status| status[:completed] }
            refute_nil final_status
            refute final_status[:success]
            assert_equal 0, final_status.dig(:results, :tests)
            assert_equal 0, final_status.dig(:results, :errors)
            assert_equal 2, final_status[:verdict]
            assert_match(/completion evidence/, final_status.dig(:results, :error))
            assert_match(/boom/, final_status.dig(:results, :error))
          end
        end

        private

        def write_spec(home, name, dependency: nil)
          spec = Gem::Specification.new do |gem|
            gem.name = name
            gem.version = "1.0"
            gem.add_runtime_dependency(dependency, "= 1.0") if dependency
          end
          path = File.join(home, "specifications", spec.spec_name)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, spec.to_ruby)
          path
        end

        # Ruby feature matching keeps the first-loaded definition live: on an
        # installed runtime in direct mode the booted published runner wins and
        # this checkout's build_command never re-loads. Command-shape
        # assertions target this checkout's definition and skip where it is
        # not the live one.
        def checkout_monitor_definition_live?
          file, = ProcessMonitor.instance_method(:build_command).source_location
          file.to_s.start_with?(File.expand_path("../../..", __dir__))
        end

        def checkout_monitor_definition_notice
          "live ProcessMonitor definition is the published runner, not this checkout"
        end

        def package_config(root, name)
          path = File.join(root, name)
          FileUtils.mkdir_p(path)
          {"name" => name, "path" => path}
        end

        def wait_until(timeout:, interval: 0.02)
          deadline = Time.now + timeout
          until yield
            raise "condition not met within #{timeout}s" if Time.now > deadline

            sleep interval
          end
        end

        def process_dead?(pid)
          Process.kill(0, pid)
          false
        rescue Errno::ESRCH
          true
        end
      end
    end
  end
end
