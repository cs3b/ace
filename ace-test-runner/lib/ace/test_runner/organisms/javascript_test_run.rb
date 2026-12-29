# frozen_string_literal: true

require "time"
require_relative "../atoms/environment_sanitizer"
require_relative "../models/environment_policy"
require_relative "../molecules/config_loader"
require_relative "../molecules/execution_evidence"
require_relative "../molecules/failure_cards"
require_relative "../molecules/fixture_environment"
require_relative "../molecules/javascript_worker"

module Ace
  module TestRunner
    module Organisms
      class JavaScriptTestRun
        def initialize(scope, repository, options)
          @scope = scope
          @repository = repository
          @options = options
        end

        def run
          @scope.select!
          @scope.verify_local_installation!
          started = Time.now
          groups = @scope.groups
          files = groups.flat_map { |group| group.fetch(:files) }.uniq
          evidence = Molecules::ExecutionEvidence.for_invocation(@scope.root,
            package: @scope.entry.fetch("name"), lineage: @options[:lineage])
          config = Dir.chdir(@scope.root) { Molecules::ConfigLoader.new.load(@options[:config_path]) }
          context = configuration(config)
          context.validate!
          policy = environment_policy(config)
          folder = nil
          if context.save_reports
            storage = Molecules::ReportStorage.new(base_dir: context.report_dir)
            folder = storage.reserve(evidence.identity)
          end

          outcome = execute(policy, folder, context.timeout, context.fail_fast)
          result = build_result(outcome, started)
          issues = []
          if folder
            issues = Molecules::FailureCards.new(folder, evidence, target: @scope.target, environment: policy).save(result)
            report = Models::TestReport.new(result: result, configuration: context, files_tested: files, metadata: {
              repository: @repository.root, package: @scope.entry.fetch("name"), package_path: @scope.root,
              target: @scope.target, engine: "vitest", runtime: outcome.fetch(:runtime),
              groups: groups, completed_groups: outcome.fetch(:groups), lineage: evidence.lineage
            })
            report.environment[:working_directory] = @scope.root
            storage.save_report(report, report_dir: folder)
          end
          evidence.publish(result, files: files, report_dir: folder)
          print_result(result, context, evidence, folder, issues)
          result.exit_code
        end

        private

        def configuration(config)
          base = config.fetch(:defaults).fetch(:report_dir, ".ace-local/test/reports")
          name = @scope.entry.fetch("name").sub(/\A@/, "").tr("/", "_")
          report_dir = @options[:report_dir] || File.join(File.expand_path(base, @repository.root), name)
          # Fixture overrides are launch inputs and intentionally absent from the report's configuration.
          Models::TestConfiguration.new(@options.merge(report_dir: report_dir, target: @scope.target))
        end

        def environment_policy(config)
          local = Models::EnvironmentPolicy.from_config(config[:environment])
          channel = ENV[Models::EnvironmentPolicy::SUITE_CHANNEL_KEY]
          channel ? Models::EnvironmentPolicy.from_channel(channel).merge_with(local) : local
        end

        def execute(policy, folder, timeout, fail_fast)
          fixture = Molecules::FixtureEnvironment.new(policy: policy, parent_env: ENV.to_h).build
          outcome = Molecules::JavaScriptWorker.new(@scope, @repository, fixture, timeout: timeout, fail_fast: fail_fast).run
          if folder
            {"stdout" => "raw_output.txt", "stderr" => "raw_stderr.txt"}.each do |stream, file|
              source = outcome[stream.to_sym]
              FileUtils.copy_file(source, File.join(folder, file)) if source && File.file?(source)
            end
          end
          outcome
        rescue EnvironmentSetupError => e
          {exit_code: 2, cases: [], groups: [], runtime: {},
           incomplete: [{kind: "setup", files: [], reason: e.message}]}
        ensure
          fixture&.cleanup
        end

        def build_result(outcome, started)
          cases = outcome.fetch(:cases)
          counts = cases.map { |entry| entry.fetch(:status) }.tally
          failures = cases.filter_map do |entry|
            next unless entry[:status] == "failed"

            Models::TestFailure.new(test_name: (entry.fetch(:suite_path) + [entry.fetch(:name)]).join(" > "),
              test_class: entry.fetch(:project), message: entry[:message], file_path: entry[:file], line_number: entry[:line],
              backtrace: Array(entry[:diagnostics]).filter_map { |error| error[:stack] })
          end
          incomplete = outcome.fetch(:incomplete)
          finished = Time.now
          Models::TestResult.new(passed: counts.fetch("passed", 0), failed: counts.fetch("failed", 0),
            skipped: counts.fetch("skipped", 0) + counts.fetch("todo", 0),
            execution_success: [0, 1].include?(outcome.fetch(:exit_code)), interrupted: outcome.fetch(:exit_code) == 130,
            cases: cases, failures_detail: failures, incomplete_groups: incomplete,
            pending_files: (incomplete.flat_map { |group| group.fetch(:files) } + outcome.fetch(:pending_files, [])).uniq,
            stderr: incomplete.first&.fetch(:reason), start_time: started, end_time: finished, duration: finished - started)
        end

        def print_result(result, context, evidence, folder, issues)
          if context.format == "json"
            puts JSON.generate(result.to_h.merge(execution_id: evidence.identity, report_path: folder))
            return
          end

          require_relative "../formatters/compact_formatter"
          formatter = Formatters::CompactFormatter.new(context.to_h.merge(
            target: "#{@scope.entry.fetch('name')} / #{@scope.target}", execution_id: evidence.identity,
            completion_path: evidence.path, issues: issues, max_failures_to_display: @options.fetch(:max_display, 3)))
          formatter.report_path = folder
          formatter.on_finish(result)
        end
      end
    end
  end
end
