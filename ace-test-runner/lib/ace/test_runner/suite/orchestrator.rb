# frozen_string_literal: true

require "open3"
require "pathname"
require "digest"
require "time"
require_relative "../molecules/input_snapshot"
require_relative "../molecules/repository_scope"
require_relative "../formatters/compact_output"
require_relative "../molecules/report_storage"

module Ace
  module TestRunner
    module Suite
      class Orchestrator
        attr_reader :config, :packages, :results, :running_processes

        def initialize(config)
          @config = config
          @protected = config.dig("test_suite", "protected")
          if @protected && !(defined?(Molecules::ProtectedFull) && @protected.is_a?(Molecules::ProtectedFull))
            raise Error, "Protected suite execution requires the admitted controller"
          end
          @packages = (config.dig("test_suite", "packages") || []).map do |package|
            package.merge("entry_id" => SecureRandom.uuid)
          end
          @results = {}
          @running_processes = {}
          @completed_packages = []
          @waiting_packages = []
          @failed_packages = []

          @project_root = Molecules::RepositoryScope.find_root
          resolve_package_paths!
        end

        def run
          validate_packages!
          started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          compact = @config.dig("test_suite", "compact")
          puts "Test mode: deterministic (hermetic environment)" unless compact

          test_options = (@config.dig("test_suite", "test_options") || {}).dup
          report_root = normalize_report_root(test_options["report_dir"]) ||
            File.expand_path(".ace-local/test/reports", @project_root)
          test_options["report_dir"] = report_root
          test_options["target"] ||= "fast"
          test_options["run_in_single_batch"] = true unless test_options.key?("run_in_single_batch")
          root = File.realpath(@project_root || Dir.pwd)
          known_packages = @config.dig("test_suite", "known_packages") || @packages
          input_snapshot = Molecules::InputSnapshot.new(root, known_packages)
          prepare_groups(input_snapshot, test_options)

          display_manager = create_display_manager unless compact
          process_monitor = ProcessMonitor.new(
            @config.dig("test_suite", "max_parallel") || 1,
            package_timeout: @config.dig("test_suite", "timeout"),
            environment_policy: environment_policy
          )
          @execution_id = SecureRandom.uuid
          if test_options.fetch("save_reports", true)
            storage = Molecules::ReportStorage.new(base_dir: File.join(report_root, "suite"))
            @report_directory = storage.reserve(@execution_id)
            checkpoint(test_options, started_at, process_monitor)
          end

          # Enrich packages with historical duration data for scheduling
          estimator = DurationEstimator.new(report_root: report_root)
          estimator.enrich_packages(@packages)

          # Sort by expected duration (descending), then priority (ascending)
          # This ensures slowest packages start first, preventing end-of-run bottlenecks
          sorted_packages = if @protected
            @packages
          else
            @packages.sort_by { |p| [-(p["expected_duration"] || 0), p["priority"] || 999] }
          end

          # Initialize display
          display_manager&.initialize_display

          # Start processes
          sorted_packages.each do |package|
            if (previous = package["reuse"])
              status = reused_status(previous)
              @results[package.fetch("entry_id")] = status
              display_manager&.update_package(package, status)
              checkpoint(test_options, started_at, process_monitor)
              next
            end

            group_options = options_for(package, test_options)
            process_monitor.start_package(package, group_options) do |pkg, status, output|
              display_manager&.update_package(pkg, status, output)

              if status[:status] == :running && !pkg["started"]
                pkg["started"] = true
                checkpoint(test_options, started_at, process_monitor)
              end
              if status[:completed]
                @completed_packages << pkg
                status = verify_group_inputs(input_snapshot, pkg, group_options, status)
                if @protected
                  status = @protected.checkpoint(pkg, status)
                  process_monitor.discard_queue if [2, 130].include?(status[:verdict])
                end
                @results[pkg["entry_id"]] = status
                checkpoint(test_options, started_at, process_monitor)
              end
            end
          end

          # Wait for all processes to complete
          while process_monitor.running?
            process_monitor.check_processes
            display_manager&.refresh
            sleep(@config.dig("test_suite", "display", "update_interval") || 0.1)
          end

          @packages.select { |package| package["reuse"] }.each do |package|
            previous = package.fetch("reuse_fingerprint")
            next if input_snapshot.reusable?(package) &&
              input_snapshot.fingerprint(package, options_for(package, test_options), environment_policy) == previous

            package["fingerprint"] = nil
            package["resume_reason"] = "reused group inputs changed during execution"
            @results.delete(package.fetch("entry_id"))
          end

          # Final display
          display_manager&.show_final_results

          code = @packages.map { |package| @results.dig(package.fetch("entry_id"), :verdict) || 2 }.max || 2
          summary = build_summary(test_options, started_at, process_monitor, code, phase: "complete")
          report, issues = save_summary(summary) if @report_directory
          if compact
            print_compact(summary, report, issues, max_display: test_options.fetch("max_display", 3))
          else
            display_manager.show_summary(summary)
            puts "Package workers: #{process_monitor.peak_parallel} peak / #{process_monitor.max_parallel} allowed"
            puts "Details: #{report}" if report
          end
          code
        rescue Interrupt
          process_monitor&.stop_all(reason: :interrupt)
          raise unless process_monitor && test_options

          summary = build_summary(test_options, started_at, process_monitor, 130, phase: "interrupted")
          report, issues = save_summary(summary) if @report_directory
          print_compact(summary, report, issues, max_display: 0)
          130
        rescue StandardError
          process_monitor&.stop_all(reason: :error)
          raise
        end

        private

        def options_for(package, options)
          options.merge(package.slice("target", "module"))
        end

        def prepare_groups(input_snapshot, test_options)
          occurrence = Hash.new(0)
          @packages.each do |package|
            package["path"] = File.realpath(package.fetch("path"))
            scope = package.slice(*Molecules::InputSnapshot::GROUP_KEYS)
            token = JSON.generate([test_options["target"], scope])
            occurrence[token] += 1
            package["slot"] ||= Molecules::InputSnapshot.slot(package, test_options["target"], occurrence.fetch(token))
            package["fingerprint"] = input_snapshot.fingerprint(package, options_for(package, test_options), environment_policy)
            lineage = @config.dig("test_suite", "lineage")
            if (@protected || %w[affected resume].include?(lineage && lineage[:kind])) && !package["fingerprint"]
              raise Error, "Cannot verify executable inputs for #{package.fetch('name')}. Inspect the checkout and its installed dependencies."
            end
            if package["reuse"] && (!input_snapshot.reusable?(package) || package["reuse_fingerprint"] != package["fingerprint"])
              package.delete("reuse")
              package["resume_reason"] = "group inputs changed before dispatch"
            end
          end
        end

        def verify_group_inputs(input_snapshot, package, test_options, status)
          expected = package["fingerprint"]
          return status unless expected
          return status if input_snapshot.fingerprint(package, options_for(package, test_options), environment_policy) == expected

          package["fingerprint"] = nil
          results = status.fetch(:results).merge(success: false, exit_code: 2, error: "Group inputs changed during execution")
          status.merge(success: false, verdict: 2, results: results)
        end

        def reused_status(previous)
          results = previous.slice("execution_id", "report_dir", "completion_path", "assertions", "passed",
            "failed", "errors", "skipped", "duration", "operations", "operation_failures").transform_keys(&:to_sym)
          results.merge!(tests: previous.fetch("total"), failures: previous.fetch("failed"), exit_code: 0)
          {completed: true, success: true, verdict: 0, reused: true,
           proof_entry_id: previous.fetch("proof_entry_id", previous.fetch("entry_id")), results: results}
        end

        def build_summary(test_options, started_at, monitor, code, phase:)
          summary = ResultAggregator.new(@packages, runtime_results: @results).aggregate
          summary.merge(
            exit_code: code, target: test_options.fetch("target"), repository: File.realpath(@project_root || Dir.pwd),
            fixture_policy: Digest::SHA256.hexdigest(environment_policy.channel_payload),
            lineage: @config.dig("test_suite", "lineage"), request: test_options.slice(*Molecules::InputSnapshot::REQUEST_KEYS),
            groups: @packages.map { |package| package.slice(*Molecules::InputSnapshot::GROUP_KEYS, "entry_id", "seed", "slot", "fingerprint", "resume_reason", "target", "module", "protected_id") },
            peak_workers: monitor.peak_parallel, worker_limit: monitor.max_parallel,
            duration: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at, execution_id: @execution_id,
            phase: phase, owner_pid: Process.pid,
            timestamp: Time.now.utc.iso8601(6)
          )
        end

        def checkpoint(test_options, started_at, monitor)
          return unless @report_directory

          write_summary(build_summary(test_options, started_at, monitor, 2, phase: "running"))
        end

        def save_summary(summary)
          directory = @report_directory
          require_relative "../molecules/suite_issue_index"
          issues = Molecules::SuiteIssueIndex.new(directory).save(summary)
          if issues.any?
            summary[:issues] = "issues.json"
            summary[:issues_digest] = Digest::SHA256.file(File.join(directory, "issues.json")).hexdigest
          end
          [write_summary(summary), issues]
        end

        def write_summary(summary)
          report = File.join(@report_directory, "summary.json")
          temporary = File.join(@report_directory, ".summary-#{SecureRandom.uuid}")
          File.open(temporary, "wx", 0o600) do |file|
            file.write(JSON.pretty_generate(summary))
            file.flush
            file.fsync
          end
          File.rename(temporary, report)
          report
        ensure
          FileUtils.rm_f(temporary) if temporary
        end

        def print_compact(summary, report, issues, max_display:)
          if @config.dig("test_suite", "output_format") == "json"
            puts JSON.pretty_generate(summary.merge(report: report))
            return
          end

          code = summary.fetch(:exit_code)
          label = {0 => "PASS", 1 => "FAIL", 2 => "INCOMPLETE", 130 => "INTERRUPTED"}.fetch(code, "ERROR")
          reused_operations = summary.fetch(:results).sum { |group| group[:reused] ? group.fetch(:operations, 0) : 0 }
          counts = Formatters::CompactOutput.counts(passed: summary[:total_passed], total: summary[:total_tests],
            failed: summary[:total_failed], skipped: summary[:total_skipped], operations: summary[:operations],
            operation_failures: summary[:operation_failures], reused_operations: reused_operations)
          duration = format("%.2fs", summary[:duration])
          header = "#{label} #{summary[:target]} #{counts} #{duration} run #{summary[:execution_id]}"
          if summary[:total_tests].positive? || summary[:operations].zero?
            header += " tests" if summary[:operations].positive?
            header += " fresh #{summary[:fresh_tests]} reused #{summary[:reused_tests]}"
          end
          header += " workers #{summary[:peak_workers]}/#{summary[:worker_limit]}"
          deferred = Array(summary.dig(:lineage, :deferred)).size
          header += " #{deferred} targets deferred" if deferred.positive?
          pending = summary.fetch(:results).count { |result| result[:state] == "pending" }
          header += " #{pending} groups pending" if pending.positive?
          header += " (no saved report)" unless report
          visible = Array(issues).take(max_display.to_i.clamp(0, 3)).map { |issue| "#{issue[:id]} #{issue[:package]} #{issue[:title]}" }
          $stdout.write(Formatters::CompactOutput.message(header, report: report, issues: visible, success: code.zero?))
        end

        # Hermetic environment policy from suite configuration
        # (test_suite.environment: preserve/overrides/require).
        def environment_policy
          Models::EnvironmentPolicy.from_config(@config.dig("test_suite", "environment"))
        end

        def validate_packages!
          raise Error, "No test packages selected" if @packages.empty?

          @packages.each do |package|
            unless Dir.exist?(package["path"])
              raise "Package directory not found: #{package["path"]} for #{package["name"]}"
            end
          end
        end

        def resolve_package_paths!
          @packages.each do |package|
            # If path is relative (doesn't start with /), resolve it relative to project root
            if package["path"] && !package["path"].start_with?("/")
              package["path"] = File.join(@project_root, package["path"])
            end
          end
        end

        # Select display manager based on --progress flag.
        # Default: SimpleDisplayManager (line-by-line, pipe-friendly)
        # With --progress: DisplayManager (animated ANSI progress bars)
        def create_display_manager
          if @config.dig("test_suite", "progress")
            DisplayManager.new(@packages, @config)
          else
            SimpleDisplayManager.new(@packages, @config)
          end
        end

        def normalize_report_root(report_root)
          return nil if report_root.nil? || report_root.to_s.empty?
          return report_root if Pathname.new(report_root).absolute?

          File.expand_path(report_root, @project_root || Dir.pwd)
        end
      end
    end
  end
end
