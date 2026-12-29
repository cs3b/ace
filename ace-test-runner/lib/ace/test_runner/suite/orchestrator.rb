# frozen_string_literal: true

require "open3"
require "pathname"
require "digest"
require "time"
require_relative "../molecules/ruby_input_snapshot"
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
          input_snapshot = Molecules::RubyInputSnapshot.new(root, known_packages)
          prepare_groups(input_snapshot, test_options)

          display_manager = create_display_manager unless compact
          process_monitor = ProcessMonitor.new(
            @config.dig("test_suite", "max_parallel") || 1,
            package_timeout: @config.dig("test_suite", "timeout"),
            environment_policy: environment_policy
          )

          # Enrich packages with historical duration data for scheduling
          estimator = DurationEstimator.new(report_root: report_root)
          estimator.enrich_packages(@packages)

          # Sort by expected duration (descending), then priority (ascending)
          # This ensures slowest packages start first, preventing end-of-run bottlenecks
          sorted_packages = @packages.sort_by { |p| [-(p["expected_duration"] || 0), p["priority"] || 999] }

          # Initialize display
          display_manager&.initialize_display

          # Start processes
          sorted_packages.each do |package|
            if (previous = package["reuse"])
              status = reused_status(previous)
              @results[package.fetch("entry_id")] = status
              display_manager&.update_package(package, status)
              next
            end

            process_monitor.start_package(package, test_options) do |pkg, status, output|
              display_manager&.update_package(pkg, status, output)

              if status[:completed]
                @completed_packages << pkg
                status = verify_group_inputs(input_snapshot, pkg, test_options, status)
                @results[pkg["entry_id"]] = status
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
            next if input_snapshot.fingerprint(package, test_options, environment_policy) == previous

            package["fingerprint"] = nil
            package["resume_reason"] = "reused group inputs changed during execution"
            @results.delete(package.fetch("entry_id"))
          end

          # Final display
          display_manager&.show_final_results

          code = @packages.map { |package| @results.dig(package.fetch("entry_id"), :verdict) || 2 }.max || 2
          summary = build_summary(test_options, started_at, process_monitor, code)
          report, issues = save_summary(summary, report_root) if test_options.fetch("save_reports", true)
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

          summary = build_summary(test_options, started_at, process_monitor, 130)
          report, issues = save_summary(summary, report_root) if test_options.fetch("save_reports", true)
          print_compact(summary, report, issues, max_display: 0)
          130
        rescue StandardError
          process_monitor&.stop_all(reason: :error)
          raise
        end

        private

        def prepare_groups(input_snapshot, test_options)
          occurrence = Hash.new(0)
          @packages.each do |package|
            package["path"] = File.realpath(package.fetch("path"))
            scope = package.slice("name", "path", "selectors")
            token = JSON.generate([test_options["target"], scope])
            occurrence[token] += 1
            package["slot"] ||= Molecules::RubyInputSnapshot.slot(package, test_options["target"], occurrence.fetch(token))
            package["fingerprint"] = input_snapshot.fingerprint(package, test_options, environment_policy)
            if package["reuse"] && package["reuse_fingerprint"] != package["fingerprint"]
              package.delete("reuse")
              package["resume_reason"] = "group inputs changed before dispatch"
            end
          end
        end

        def verify_group_inputs(input_snapshot, package, test_options, status)
          expected = package["fingerprint"]
          return status unless expected
          return status if input_snapshot.fingerprint(package, test_options, environment_policy) == expected

          package["fingerprint"] = nil
          results = status.fetch(:results).merge(success: false, exit_code: 2, error: "Group inputs changed during execution")
          status.merge(success: false, verdict: 2, results: results)
        end

        def reused_status(previous)
          results = previous.slice("execution_id", "report_dir", "completion_path", "assertions", "passed",
            "failed", "errors", "skipped", "duration").transform_keys(&:to_sym)
          results.merge!(tests: previous.fetch("total"), failures: previous.fetch("failed"), exit_code: 0)
          {completed: true, success: true, verdict: 0, reused: true,
           proof_entry_id: previous.fetch("proof_entry_id", previous.fetch("entry_id")), results: results}
        end

        def build_summary(test_options, started_at, monitor, code)
          summary = ResultAggregator.new(@packages, runtime_results: @results).aggregate
          summary.merge(
            exit_code: code, target: test_options.fetch("target"), repository: File.realpath(@project_root || Dir.pwd),
            fixture_policy: Digest::SHA256.hexdigest(environment_policy.channel_payload),
            lineage: @config.dig("test_suite", "lineage"), request: test_options.slice(*Molecules::RubyInputSnapshot::REQUEST_KEYS),
            groups: @packages.map { |package| package.slice("entry_id", "name", "path", "selectors", "seed", "slot", "fingerprint", "resume_reason") },
            peak_workers: monitor.peak_parallel, worker_limit: monitor.max_parallel,
            duration: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at, execution_id: SecureRandom.uuid,
            timestamp: Time.now.utc.iso8601(6)
          )
        end

        def save_summary(summary, report_root)
          report_root ||= File.expand_path(".ace-local/test/reports", @project_root)
          storage = Molecules::ReportStorage.new(base_dir: File.join(report_root, "suite"))
          directory = storage.reserve(summary.fetch(:execution_id))
          require_relative "../molecules/suite_issue_index"
          issues = Molecules::SuiteIssueIndex.new(directory).save(summary)
          if issues.any?
            summary[:issues] = "issues.json"
            summary[:issues_digest] = Digest::SHA256.file(File.join(directory, "issues.json")).hexdigest
          end
          report = File.join(directory, "summary.json")
          File.open(report, "wx") { |file| file.write(JSON.pretty_generate(summary)) }
          [report, issues]
        end

        def print_compact(summary, report, issues, max_display:)
          if @config.dig("test_suite", "output_format") == "json"
            puts JSON.pretty_generate(summary.merge(report: report))
            return
          end

          code = summary.fetch(:exit_code)
          label = {0 => "PASS", 1 => "FAIL", 2 => "INCOMPLETE", 130 => "INTERRUPTED"}.fetch(code, "ERROR")
          counts = "#{summary[:total_passed]}/#{summary[:total_tests]} passed, #{summary[:total_failed]} failed, #{summary[:total_skipped]} skipped"
          duration = format("%.2fs", summary[:duration])
          counts += ", #{summary[:operations]} operations (#{summary[:operation_failures]} failed)" if summary[:operations].positive?
          header = "#{label} #{summary[:target]} #{counts} #{duration} run #{summary[:execution_id]}"
          header += " fresh #{summary[:fresh_tests]} reused #{summary[:reused_tests]}"
          header += " workers #{summary[:peak_workers]}/#{summary[:worker_limit]}"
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
