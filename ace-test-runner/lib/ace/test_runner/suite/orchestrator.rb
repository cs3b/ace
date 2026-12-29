# frozen_string_literal: true

require "open3"
require "pathname"
require "digest"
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

          # Use ace-config's project root detection
          require "ace/support/config"
          @project_root = Ace::Support::Config.find_project_root

          # Resolve package paths relative to project root
          resolve_package_paths! if @project_root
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
            process_monitor.start_package(package, test_options) do |pkg, status, output|
              display_manager&.update_package(pkg, status, output)

              if status[:completed]
                @completed_packages << pkg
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

          # Final display
          display_manager&.show_final_results

          # Aggregate results
          aggregator = ResultAggregator.new(@packages, runtime_results: @results)
          summary = aggregator.aggregate

          code = @packages.map { |package| @results.dig(package.fetch("entry_id"), :verdict) || 2 }.max || 2
          summary[:exit_code] = code
          summary[:target] = test_options["target"] || "fast"
          summary[:repository] = @project_root || Dir.pwd
          summary[:fixture_policy] = Digest::SHA256.hexdigest(environment_policy.channel_payload)
          summary[:lineage] = @config.dig("test_suite", "lineage") if @config.dig("test_suite", "lineage")
          summary[:peak_workers] = process_monitor.peak_parallel
          summary[:worker_limit] = process_monitor.max_parallel
          summary[:duration] = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
          summary[:execution_id] = SecureRandom.uuid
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
          raise
        rescue StandardError
          process_monitor&.stop_all(reason: :error)
          raise
        end

        private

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
          label = code.zero? ? "PASS" : (code == 2 ? "INCOMPLETE" : "FAIL")
          counts = "#{summary[:total_passed]}/#{summary[:total_tests]} passed, #{summary[:total_failed]} failed, #{summary[:total_skipped]} skipped"
          duration = format("%.2fs", summary[:duration])
          header = "#{label} #{summary[:target]} #{counts} #{duration} run #{summary[:execution_id]}"
          header += " workers #{summary[:peak_workers]}/#{summary[:worker_limit]}"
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
