# frozen_string_literal: true

require "digest"
require "fileutils"
require "time"
require_relative "../atoms/environment_sanitizer"
require_relative "../models/environment_policy"
require_relative "../molecules/config_loader"
require_relative "../molecules/execution_evidence"
require_relative "../molecules/failure_cards"
require_relative "../molecules/fixture_environment"
require_relative "../molecules/javascript_worker"
require_relative "../molecules/input_snapshot"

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
          resume = resume_context(evidence)
          config = Molecules::ConfigLoader.new.load_for_package(@repository.root, @scope.root, @options[:config_path])
          context = configuration(config)
          context.validate!
          policy = environment_policy(config)
          storage = Molecules::ReportStorage.new(base_dir: context.report_dir) if context.save_reports
          folder = nil
          outcome = execute(policy, context.timeout, context.fail_fast) do |observation|
            if observation[:refusal]
              raise Error, observation.fetch(:refusal)
            end
            if storage
              folder = storage.reserve(evidence.identity)
              save_logs(observation, folder)
            end
          end
          verify_resume_inputs(resume, outcome)
          result = build_result(outcome, started)
          issues = []
          if folder
            issues = Molecules::FailureCards.new(folder, evidence, target: @scope.target, environment: policy).save(result)
            report = Models::TestReport.new(result: result, configuration: context, files_tested: files, metadata: {
              repository: @repository.root, package: @scope.entry.fetch("name"), package_path: @scope.root,
              target: @scope.target, engine: "javascript", runtime: outcome.fetch(:runtime),
              groups: groups, completed_groups: outcome.fetch(:groups), lineage: evidence.lineage,
              filtered_cases: outcome.fetch(:filtered_cases, []), resume: resume
            })
            report.environment[:working_directory] = @scope.root
            storage.save_report(report, report_dir: folder)
          end
          evidence.publish(result, files: files, report_dir: folder)
          print_result(result, context, evidence, folder, issues)
          result.exit_code
        end

        def preflight(suite_environment:)
          @scope.select!
          @scope.verify_local_installation!
          config = Molecules::ConfigLoader.new.load_for_package(@repository.root, @scope.root, @options[:config_path])
          policy = suite_environment.merge_with(Models::EnvironmentPolicy.from_config(config[:environment]))
          outcome = execute(policy, @options[:timeout], false, preflight: true)
          return if outcome[:exit_code].zero?

          diagnostic = outcome[:refusal] || outcome.fetch(:incomplete).first&.values_at(:reason, :diagnostic)&.compact&.join(". ")
          raise Error, "Cannot repeat native cases in #{@scope.entry.fetch('name')}. #{diagnostic}"
        end

        private

        def resume_context(evidence)
          return if ENV[Molecules::ExecutionEvidence::CHANNEL] || !@options.fetch(:save_reports, true)

          metadata = @scope.entry.slice("name", "path", "javascript")
          metadata["entry_id"] = evidence.entry_id
          metadata["selectors"] = @options[:files] if @options[:files]
          metadata["native_cases"] = @options[:native_cases] if @options[:native_cases]
          metadata["slot"] = Molecules::InputSnapshot.slot(metadata, @scope.target)
          request = @options.transform_keys(&:to_s).slice(*Molecules::InputSnapshot::REQUEST_KEYS)
          request["target"] = @scope.target
          @inputs = Molecules::InputSnapshot.new(@repository.root, @repository.packages)
          policy = Models::EnvironmentPolicy.new
          metadata["fingerprint"] = @inputs.fingerprint(metadata, request, policy)
          {repository: @repository.root, target: @scope.target, request: request,
           fixture_policy: Digest::SHA256.hexdigest(policy.channel_payload), groups: [metadata]}
        end

        def verify_resume_inputs(context, outcome)
          return unless context

          group = context.fetch(:groups).first
          expected = group["fingerprint"]
          return unless expected
          return if @inputs.fingerprint(group, context.fetch(:request), Models::EnvironmentPolicy.new) == expected

          group["fingerprint"] = nil
          outcome[:exit_code] = 2 unless outcome[:exit_code] == 130
          outcome.fetch(:incomplete) << {kind: "execution", files: [],
                                        reason: "Group inputs changed between selection and completion"}
        end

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

        def execute(policy, timeout, fail_fast, preflight: false)
          fixture = Molecules::FixtureEnvironment.new(policy: policy, parent_env: ENV.to_h).build
          artifacts = File.join(fixture.root, "browser-artifacts")
          outcome = Molecules::JavaScriptWorker.new(@scope, @repository, fixture, timeout: timeout, fail_fast: fail_fast)
            .run(preflight: preflight, artifacts: artifacts)
          outcome[:artifacts] = artifacts if File.directory?(artifacts)
          yield outcome if block_given?
          outcome
        rescue EnvironmentSetupError => e
          outcome = {exit_code: 2, cases: [], groups: [], runtime: {},
                     incomplete: [{kind: "setup", files: [], reason: e.message}]}
          yield outcome if block_given?
          outcome
        ensure
          fixture&.cleanup
        end

        def save_logs(outcome, folder)
          save_artifacts(outcome[:artifacts], folder) if outcome[:artifacts]
          {stdout: "raw_output.txt", stderr: "raw_stderr.txt"}.each do |stream, file|
            sources = Array(outcome[stream]).select { |source| File.file?(source) }
            next if sources.empty?

            File.open(File.join(folder, file), "wb") do |destination|
              sources.each { |source| IO.copy_stream(source, destination) }
            end
          end
        end

        def save_artifacts(source, folder)
          source = File.realpath(source)
          Dir.glob("**/*", base: source).each do |path|
            file = File.join(source, path)
            next unless File.file?(file) && File.realpath(file) == file

            destination = File.join(folder, "artifacts", path)
            FileUtils.mkdir_p(File.dirname(destination))
            FileUtils.copy_file(file, destination)
          end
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
          incomplete.each do |group|
            next unless group[:kind] == "setup" || group[:kind] == "execution"

            if group[:engine] == "playwright"
              group[:reproduction] = group[:explicit_scope]
            else
              group[:reproduction] = ["ace-test", "--package", @scope.entry.fetch("name"), @scope.target]
              group[:reproduction].concat(group.fetch(:files)) if group.fetch(:files).one?
            end
          end
          finished = Time.now
          Models::TestResult.new(passed: counts.fetch("passed", 0), failed: counts.fetch("failed", 0),
            skipped: counts.fetch("skipped", 0) + counts.fetch("todo", 0),
            execution_success: [0, 1].include?(outcome.fetch(:exit_code)), interrupted: outcome.fetch(:exit_code) == 130,
            cases: cases, operations: outcome.fetch(:operations, []), failures_detail: failures, incomplete_groups: incomplete,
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
