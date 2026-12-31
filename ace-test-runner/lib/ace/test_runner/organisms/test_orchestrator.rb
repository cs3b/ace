# frozen_string_literal: true

require_relative "../formatters/base_formatter"
require_relative "../formatters/compact_output"
require_relative "../molecules/config_loader"
require_relative "../molecules/ruby_scope"
require_relative "../atoms/report_directory_resolver"
require_relative "../atoms/command_builder"
require_relative "sequential_target_executor"

require "ace/support/cli/toolchain"

module Ace
  module TestRunner
    module Organisms
      # Main orchestrator that coordinates the entire test execution flow
      class TestOrchestrator
        attr_reader :configuration, :result

        def initialize(options = {})
          @package_dir = options[:package_dir]
          @original_dir = Dir.pwd
          @options = options

          # Fail fast: validate package_dir exists before proceeding
          if @package_dir && !Dir.exist?(@package_dir)
            raise Error, "Package directory not found: #{@package_dir}"
          end

          # Track if user explicitly specified --report-dir to avoid auto-detection override
          @report_dir_override = options[:report_dir] ? :user_specified : nil

          # Component initialization strategy:
          # - Package mode: defer setup to run() when we're in the correct directory
          # - Non-package mode: set up immediately for backward compatibility
          #   (callers may access @configuration after initialize)
          if @package_dir
            @configuration = nil
            @components_initialized = false
          else
            setup_components
            @components_initialized = true
          end
        end

        def run
          # Change to package directory if specified - this is done in run to ensure
          # the ensure block always restores the directory, even on initialization errors
          Dir.chdir(@package_dir) if @package_dir

          # Initialize components if not already done (package mode)
          setup_components unless @components_initialized

          run_with_package_context
        rescue Interrupt
          raise if @publishing
          raise unless @resume_context && @running_files && !File.exist?(@execution_evidence.path)

          record_interruption
        ensure
          # Restore original directory if we changed it
          Dir.chdir(@original_dir) if @package_dir && Dir.pwd != @original_dir

          # The fixture environment (and its temp root) belongs to this run only
          @fixture_environment&.cleanup unless @result
        end

        def describe_scope(list: false, with_deferred: false)
          Dir.chdir(@package_dir || Dir.pwd) do
            config = build_configuration(@options)
            scope = Molecules::RubyScope.new(config)
            description = {target: scope.target, targets: scope.resolver.available_targets, modules: config.modules.keys}
            unless list
              selected = scope.files
              if selected.empty?
                raise Error, "No test files found for target #{scope.target.inspect} in #{Dir.pwd}" unless @options[:plan]

                description[:reason] = "No files for target #{scope.target}"
              end
              Molecules::SelectionResolver.resolve(selected)
              description[:files] = selected
              description[:cost] = (scope.target == "fast") ? "fast" : "explicit"
              if with_deferred
                description[:deferred] = (scope.resolver.available_targets - %w[fast all]).filter_map do |target|
                  files = scope.resolver.resolve_target(target) - selected
                  {target: target, files: files, reason: "outside Fast"} if files.any?
                end
              end
            end
            description
          end
        end

        def run_with_package_context
          validate_configuration!

          start_time = Time.now
          @execution_evidence = Molecules::ExecutionEvidence.for_invocation(Dir.pwd, lineage: @options[:lineage])
          prepare_resume_context

          # Print package context if running in different directory
          if @package_dir && %w[progress progress-file].include?(@configuration.format)
            puts "Running tests in #{File.basename(@package_dir)}..."
          end

          report_fixture_environment if @configuration.verbose

          # Check if sequential target execution should be used
          if should_execute_sequentially?
            # Use default "fast" target if no target specified in by-target mode
            @configuration.target ||= "fast"
            return run_sequential_targets(start_time)
          end

          # Find test files
          test_files = find_test_files
          if test_files.empty?
            return handle_no_tests
          end

          selection = Molecules::SelectionResolver.resolve(test_files)
          @running_files = test_files
          resolve_and_set_report_dir_context(test_files)
          reserve_execution_report

          # Count total available test files (before filtering)
          total_available = count_total_test_files

          # Notify start with both counts
          if @formatter.respond_to?(:on_start_with_totals)
            @formatter.on_start_with_totals(test_files.size, total_available)
          else
            @formatter.on_start(test_files.size)
          end

          # Execute tests
          execution_result = execute_tests(test_files, selection)

          # Check if execution failed with LoadError (stdout is empty means tests didn't run)
          @parsed_result = if !execution_result[:success] && execution_result[:stdout].to_s.empty? && execution_result[:stderr] && !execution_result[:stderr].empty?
            # Handle load errors or other failures that prevented test execution
            {
              summary: {
                runs: 0,
                assertions: 0,
                failures: 0,
                errors: 0,  # Execution failure is distinct from completed test errors
                skips: 0,
                passed: 0
              },
              failures: [],
              errors: [],
              deprecations: [],
              duration: execution_result[:duration]
            }
          elsif execution_result[:commands] && execution_result[:commands].is_a?(Array)
            # Each file was executed separately, parse and sum them all
            aggregate_individual_results(execution_result.fetch(:execution_outputs))
          else
            # Single command execution (by-target)
            @result_parser.parse_output(execution_result[:stdout])
          end

          # Build result object
          @result = build_result(@parsed_result, execution_result, start_time)
          cleanup_fixture
          validate_resume_context
          test_files = execution_result.fetch(:files, test_files)

          publish_result(test_files)

          # Display profile results if requested
          if @configuration.format != "compact" && @configuration.profile && @parsed_result[:test_times] && !@parsed_result[:test_times].empty?
            display_profile(@parsed_result[:test_times], @configuration.profile)
          end

          # Return exit code
          @result.exit_code
        end

        private

        # Subprocess test children resolve their dependencies from the fixture
        # environment's runtime surface. On an installed toolchain that surface
        # is the selected dependency home (GEM_HOME/GEM_PATH); wrapping the
        # child in `bundle exec` would instead run the release bundle binstub,
        # which hijacks BUNDLE_GEMFILE to its own install-relative Gemfile and
        # demands its pinned bundler version - impossible hermetically, so
        # children run the interpreter directly against the restored runtime.
        # Development mode keeps the bundler bootstrap (locked dependency set).
        def test_command_builder
          Atoms::CommandBuilder.new(bundler: !Ace::Support::Cli::Toolchain.installed?)
        end

        def setup_components
          @configuration = build_configuration(@options)
          @scope = Molecules::RubyScope.new(@configuration)
          @pattern_resolver = @scope.resolver

          # Hermetic fixture environment: every test child (subprocess or in-process)
          # is launched from the sanitized allowlisted environment with fixture-owned
          # HOME/XDG directories. Ambient LAB_*/ACE_*/provider/user configuration
          # never reaches deterministic tests. Suite-level fixture configuration is
          # merged under this package's own runner configuration (specific wins).
          @environment_policy = build_environment_policy
          @fixture_environment = Molecules::FixtureEnvironment.new(
            policy: @environment_policy,
            parent_env: ENV.to_h
          ).build

          # Use SmartTestExecutor for intelligent subprocess/direct execution choice
          require_relative "../molecules/smart_test_executor"
          force_mode = if @options[:direct]
            :direct
          else
            (@options[:subprocess] ? :subprocess : nil)
          end
          @test_executor = Molecules::SmartTestExecutor.new(
            timeout: @configuration.timeout,
            force_mode: force_mode,
            launch_env: @fixture_environment.env,
            command_builder: test_command_builder
          )
          @result_parser = Atoms::ResultParser.new
          @failure_analyzer = Molecules::FailureAnalyzer.new
          @report_generator = ReportGenerator.new(@configuration)

          # Initialize formatter - will be updated after pattern resolution
          formatter_options = @configuration.to_h
          if @configuration.failure_limits
            formatter_options[:max_failures_to_display] = @configuration.failure_limits[:max_display]
          end
          # Disable target headers in on_test_complete to avoid duplicates with on_target_start/complete
          formatter_options[:show_groups] = false
          @formatter = @configuration.formatter_class.new(formatter_options)
        end

        def run_sequential_targets(start_time)
          targets = @scope.groups

          if targets.empty?
            return handle_no_tests
          end

          all_files = targets.flat_map { |t| t[:files] }
          @running_files = all_files

          resolve_and_set_report_dir_context(all_files)
          reserve_execution_report

          total_available = count_total_test_files

          # Notify start
          if @formatter.respond_to?(:on_start_with_totals)
            @formatter.on_start_with_totals(all_files.size, total_available)
          else
            @formatter.on_start(all_files.size)
          end

          executor = SequentialTargetExecutor.new(
            test_executor: @test_executor,
            result_parser: @result_parser,
            formatter: @formatter
          )

          execution_result = executor.execute_targets(targets, sequential_options) do |event|
            case event[:type]
            when :stdout
              @formatter.on_test_stdout(event[:content]) if @formatter.respond_to?(:on_test_stdout)
            when :complete
              if @formatter.respond_to?(:on_test_complete)
                @formatter.on_test_complete(
                  event[:file],
                  event[:success],
                  event[:duration]
                )
              end
            end
          end

          # Only dispatched targets belong in the execution report after an early stop.
          all_files = execution_result.fetch(:files)

          # Use the parsed result from sequential executor
          @parsed_result = execution_result[:parsed_result]

          # Build result object
          @result = build_result(@parsed_result, execution_result, start_time)
          cleanup_fixture
          validate_resume_context

          publish_result(all_files)

          # Display profile results if requested
          if @configuration.format != "compact" && @configuration.profile && @parsed_result[:test_times] && !@parsed_result[:test_times].empty?
            display_profile(@parsed_result[:test_times], @configuration.profile)
          end

          # Show stopped message if execution was stopped
          if execution_result[:stopped_at_target] && %w[progress progress-file].include?(@configuration.format)
            puts "\nSTOPPED: Target '#{execution_result[:stopped_at_target]}' failed (--fail-fast enabled)"
          end

          # Return exit code
          @result.exit_code
        end

        def should_execute_sequentially?
          # If explicit files are provided via CLI, bypass group execution
          # This ensures that commands like `ace-test test/atoms/foo_test.rb` run only that file
          return false if @configuration.files && !@configuration.files.empty?

          return false unless @configuration.execution_mode == "by-target"

          # Explicit --run-in-single-batch bypasses by-target execution
          return false if @configuration.run_in_single_batch

          # When profiling without a specific target, run as single batch for accurate timing
          # Profiling requires verbose output which works better with all-at-once execution
          if @configuration.profile && !@configuration.target
            return false
          end

          # If no target specified, default to "fast" target for by-target mode
          target = @configuration.target || "fast"

          target_str = target.to_s
          target_sym = target.to_sym

          # Check both string and symbol keys for compatibility
          @configuration.targets&.key?(target_str) || @configuration.targets&.key?(target_sym)
        end

        def sequential_options
          {
            fail_fast: @configuration.fail_fast,
            verbose: @configuration.verbose,
            per_file: @configuration.per_file,
            profile: @configuration.profile,
            allowed_skips: @configuration.allowed_skips,
            seed: @options[:seed],
            target_fail_fast: @configuration.execution&.[](:target_fail_fast),
            target_isolation: @configuration.target_isolation
          }
        end

        def build_configuration(options)
          # Load configuration from file
          config_loader = Molecules::ConfigLoader.new
          config_data = config_loader.load(options[:config_path])

          # Merge with command-line options
          config_with_options = config_loader.merge_with_options(config_data, options)

          # Create TestConfiguration with merged data
          Models::TestConfiguration.new(
            format: config_with_options.defaults[:reporter] || options[:format],
            report_dir: options[:report_dir] || config_with_options.defaults[:report_dir],
            save_reports: config_with_options.defaults[:save_reports] != false && options[:save_reports] != false,
            fail_fast: config_with_options.defaults[:fail_fast] || options[:fail_fast],
            verbose: options[:verbose],
            filter: options[:filter],
            fix_deprecations: options[:fix_deprecations],
            patterns: config_with_options.patterns,
            targets: config_with_options.targets,
            target: options[:target],
            config_path: options[:config_path],
            timeout: options[:timeout],
            parallel: options[:parallel],
            color: (config_with_options.defaults[:color] == "auto") ? true : config_with_options.defaults[:color],
            per_file: options[:per_file],
            failure_limits: config_with_options.failure_limits,
            profile: options[:profile],
            execution: config_with_options.execution || {},
            files: options[:files],
            run_in_single_batch: options[:run_in_single_batch],
            environment: config_with_options.environment,
            allowed_skips: config_with_options.allowed_skips,
            modules: config_with_options.modules,
            module_name: options[:module]
          )
        end

        # Verbose diagnostics on stderr: fixture root and override key names only.
        # Override values (potentially credential-like) are never printed.
        def report_fixture_environment
          warn "fixture home: #{@fixture_environment.root}"
          override_names = @environment_policy.overrides.keys.join(", ")
          warn "fixture overrides: #{override_names.empty? ? "none" : override_names}"
        end

        # Package policy from runner configuration, merged with suite-level
        # fixture configuration propagated by ace-test-suite (specific wins).
        def build_environment_policy
          policy = Models::EnvironmentPolicy.from_config(@configuration.environment)
          channel = ENV[Models::EnvironmentPolicy::SUITE_CHANNEL_KEY]
          return policy unless channel

          Models::EnvironmentPolicy.from_channel(channel).merge_with(policy)
        end

        def validate_configuration!
          @configuration.validate!
        end

        def find_test_files
          files = @scope.files

          # If using catch-all pattern, reinitialize formatter without target headers
          if @pattern_resolver.using_catch_all
            formatter_options = @configuration.to_h.merge(show_groups: false)
            if @configuration.failure_limits
              formatter_options[:max_failures_to_display] = @configuration.failure_limits[:max_display]
            end
            @formatter = @configuration.formatter_class.new(formatter_options)
          end

          files
        end

        def handle_no_tests
          target = @configuration.target || "fast"
          detail = @configuration.filter ? " matching #{@configuration.filter.inspect}" : ""
          raise Error, "No test files found for target #{target.inspect}#{detail}"
        end

        def count_total_test_files
          # Count all test files in test directory regardless of configuration
          Dir.glob("test/**/*_test.rb").select { |f| File.file?(f) }.size
        end

        def execute_tests(test_files, selection)
          options = {
            selection_plan: selection,
            allowed_skips: @configuration.allowed_skips,
            seed: @options[:seed],
            fail_fast: @configuration.fail_fast,
            verbose: @configuration.verbose,
            per_file: @configuration.per_file,  # Allow per-file execution if needed for debugging
            profile: @configuration.profile,      # Add profile option for verbose timing
            target_isolation: @configuration.target_isolation  # Pass through for execution mode selection
          }

          # Always use execute_with_progress for consistent interface
          # The method internally decides whether to run per-file or by-target
          @test_executor.execute_with_progress(test_files, options) do |event|
            case event[:type]
            when :stdout
              # Pass stdout to formatter for per-test progress
              @formatter.on_test_stdout(event[:content]) if @formatter.respond_to?(:on_test_stdout)
            when :complete
              if @formatter.respond_to?(:on_test_complete)
                @formatter.on_test_complete(
                  event[:file],
                  event[:success],
                  event[:duration]
                )
              end
            end
          end
        end

        def analyze_failures
          output = Formatters::CompactOutput
          secrets = output.secrets_for(@environment_policy)
          @result.failures_detail = @failure_analyzer.analyze_all(
            Molecules::MinitestVerdict.failures(@result.cases, root: @package_dir || Dir.pwd),
            stderr: output.redact(@result.stderr, secrets)
          )
          @result.failures_detail.each do |failure|
            failure.code_context&.fetch(:lines)&.each_value do |line|
              line[:content] = output.redact(line[:content], secrets)
            end
          end
        end

        def cleanup_fixture
          @fixture_environment.cleanup
        rescue SystemCallError => e
          @result.execution_success = false
          @result.stderr = [@result.stderr, "Fixture cleanup failed: #{e.message}"].reject(&:empty?).join("\n")
          @result.incomplete_groups << {kind: "cleanup", files: [], reason: "Fixture cleanup failed"}
        end

        def build_result(parsed_result, execution_result, start_time)
          cases = execution_result.fetch(:cases)
          summary = Molecules::MinitestVerdict.summary(cases)
          all_skipped = summary.fetch(:skips).positive? && summary.fetch(:runs) == summary.fetch(:skips)
          stderr = [execution_result[:stderr], ("All selected test cases were skipped" if all_skipped)].compact
          Models::TestResult.new(
            passed: summary.fetch(:passed),
            failed: summary.fetch(:failures),
            errors: summary.fetch(:errors),
            skipped: summary.fetch(:skips),
            assertions: summary.fetch(:assertions),
            cases: cases,
            pending_files: execution_result.fetch(:pending_files, []),
            incomplete_groups: execution_result.fetch(:incomplete_groups, []),
            duration: parsed_result[:duration] || execution_result[:duration],
            start_time: start_time,
            end_time: Time.now,
            deprecations: parsed_result[:deprecations],
            raw_output: execution_result[:stdout],
            stderr: stderr.reject(&:empty?).join("\n"),
            interrupted: execution_result.fetch(:exit_code) == 130,
            execution_success: !all_skipped && [0, 1].include?(execution_result.fetch(:exit_code))
          )
        end

        def aggregate_individual_results(individual_outputs)
          # Process boundaries come from the executor, never text inside stdout.

          aggregated = {
            raw_output: individual_outputs.join("\n"),
            summary: {
              runs: 0,
              assertions: 0,
              failures: 0,
              errors: 0,
              skips: 0,
              passed: 0
            },
            failures: [],
            duration: 0.0,
            deprecations: [],
            test_times: []
          }

          individual_outputs.each do |output|
            parsed = @result_parser.parse_output(output)

            # Sum up the counts
            aggregated[:summary][:runs] += parsed[:summary][:runs]
            aggregated[:summary][:assertions] += parsed[:summary][:assertions]
            aggregated[:summary][:failures] += parsed[:summary][:failures]
            aggregated[:summary][:errors] += parsed[:summary][:errors]
            aggregated[:summary][:skips] += parsed[:summary][:skips]
            aggregated[:summary][:passed] += parsed[:summary][:passed]

            # Collect failures and deprecations
            aggregated[:failures].concat(parsed[:failures])
            aggregated[:deprecations].concat(parsed[:deprecations])
            aggregated[:duration] += parsed[:duration]

            # Collect test times if available
            aggregated[:test_times].concat(parsed[:test_times]) if parsed[:test_times]
          end

          # Re-sort test times by duration
          aggregated[:test_times].sort_by! { |t| -t[:duration] } if aggregated[:test_times]

          aggregated
        end

        def resolve_and_set_report_dir_context(test_files)
          explicit_cli_override = @report_dir_override == :user_specified

          report_root_start_path = Dir.pwd
          if explicit_cli_override && @package_dir
            report_root_start_path = @original_dir
          end

          report_root = if @options[:repository_root] && !explicit_cli_override
            File.expand_path(@configuration.report_dir, @options[:repository_root])
          else
            Atoms::ReportDirectoryResolver.resolve_report_root(
              @configuration.report_dir,
              explicit_cli_override: explicit_cli_override,
              start_path: report_root_start_path
            )
          end

          if explicit_cli_override
            @configuration.report_dir = report_root
            return
          end

          package_name = Atoms::ReportDirectoryResolver.infer_package_name(
            package_dir: @package_dir,
            test_files: test_files,
            cwd: Dir.pwd
          )

          @configuration.report_dir = Atoms::ReportDirectoryResolver.resolve_package_report_dir(
            report_root: report_root,
            package_name: package_name
          )
        end

        def prepare_resume_context
          return if ENV[Molecules::ExecutionEvidence::CHANNEL]

          require_relative "../molecules/repository_scope"
          require_relative "../molecules/input_snapshot"
          repository = Molecules::RepositoryScope.new(@options[:repository_root] || Dir.pwd, config_path: @options[:config_path])
          path = File.realpath(Dir.pwd)
          package = repository.packages.find { |entry| entry["path"] == path } || {"name" => File.basename(path), "path" => path}
          group = package.slice("name", "path").merge("entry_id" => @execution_evidence.entry_id)
          group["selectors"] = @configuration.files if @configuration.files
          group["slot"] = Molecules::InputSnapshot.slot(group, @scope.target)
          policy = Models::EnvironmentPolicy.new
          request = @options.transform_keys(&:to_s).slice(*Molecules::InputSnapshot::REQUEST_KEYS)
          request["target"] = @scope.target
          request["run_in_single_batch"] = @configuration.run_in_single_batch
          @resume_inputs = Molecules::InputSnapshot.new(repository.root, repository.packages)
          group["fingerprint"] = @resume_inputs.fingerprint(group, request, policy)
          @resume_context = {repository: repository.root, target: @scope.target, request: request,
            fixture_policy: Digest::SHA256.hexdigest(policy.channel_payload), groups: [group]}
        end

        def validate_resume_context
          return unless @resume_context

          group = @resume_context.fetch(:groups).fetch(0)
          expected = group["fingerprint"]
          return unless expected

          current = @resume_inputs.fingerprint(group, @resume_context.fetch(:request), Models::EnvironmentPolicy.new)
          return if current == expected

          group["fingerprint"] = nil
          @result.execution_success = false
          @result.stderr = [@result.stderr, "Group inputs changed during execution"].reject(&:empty?).join("\n")
          @result.incomplete_groups << {kind: "incomplete", files: [], reason: "Group inputs changed during execution"}
        end

        def record_interruption
          @result ||= Models::TestResult.new(pending_files: @running_files)
          @result.execution_success = false
          @result.interrupted = true
          @result.stderr = [@result.stderr, "Test execution interrupted"].reject(&:empty?).join("\n")
          @result.incomplete_groups << {kind: "interrupt", files: @result.pending_files, reason: "Test execution interrupted"}
          cleanup_fixture
          reserve_execution_report unless @execution_report_dir
          publish_result(@running_files)
          130
        end

        def publish_result(files)
          # Never re-enter an interrupted writer. Cards and immutable completion
          # files must only be published once for a given execution identity.
          @publishing = true
          redact_case_diagnostics
          analyze_failures
          report = build_report(files)
          if @configuration.save_reports
            report_path = save_reports(report)
            @formatter.report_path = report_path if @formatter.respond_to?(:report_path=)
          end
          @execution_evidence.publish(@result, files: report.files_tested, report_dir: @execution_report_dir)
          finish_output
        end

        def redact_case_diagnostics
          output = Formatters::CompactOutput
          secrets = output.secrets_for(@environment_policy)
          @result.cases.each do |entry|
            %i[message reason].each do |key|
              entry[key] = output.redact(entry[key], secrets) if entry[key]
            end
            entry[:backtrace] = entry[:backtrace].map { |line| output.redact(line, secrets) } if entry[:backtrace]
          end
        end

        def build_report(files)
          report = @report_generator.generate(@result, files)
          report.metadata[:lineage] = @execution_evidence.lineage if @execution_evidence.lineage
          report.metadata[:resume] = @resume_context if @resume_context
          report
        end

        def reserve_execution_report
          return unless @configuration.save_reports

          @report_storage = Molecules::ReportStorage.new(base_dir: @configuration.report_dir)
          @execution_report_dir = @report_storage.reserve(@execution_evidence.identity)
        end

        def save_reports(report)
          storage = @report_storage
          require_relative "../molecules/failure_cards"
          if @result.has_failures?
            @issues = Molecules::FailureCards.new(@execution_report_dir, @execution_evidence,
              target: @scope.target, environment: @environment_policy).save(@result)
          end

          # Save in appropriate format
          report_path = case @configuration.format
          when "json"
            storage.save_report(report, format: :json, report_dir: @execution_report_dir)
          else
            storage.save_report(report, format: :all, report_dir: @execution_report_dir)
          end

          # Always save raw output
          storage.save_raw_output(@result.raw_output, report_path)

          # Save stderr if present
          storage.save_stderr(@result.stderr, report_path) if @result.stderr && !@result.stderr.empty?

          # Save individual failure reports if there are failures
          if @result.has_failures? && @configuration.format != "json"
            markdown_formatter_class = Atoms::LazyLoader.load_formatter("markdown")
            markdown_formatter = markdown_formatter_class.new(@configuration.to_h)
            storage.save_individual_failure_reports(@result.failures_detail, report_path, markdown_formatter)
          end

          report.report_path = report_path
          report_path
        end

        def finish_output
          @formatter.options[:execution_id] = @execution_evidence.identity
          @formatter.options[:completion_path] = @execution_evidence.path
          @formatter.options[:invocation_dir] = @original_dir
          @formatter.options[:issues] = @issues || []
          @formatter.on_finish(@result)
        end

        def display_profile(test_times, count)
          return if test_times.empty?

          # Take only the slowest N tests
          slowest = test_times.first(count)

          puts "\n" + "=" * 60
          puts "Slowest Tests (Top #{[count, test_times.size].min})"
          puts "=" * 60

          slowest.each_with_index do |test, index|
            # Format duration nicely
            duration = format("%.3fs", test[:duration])

            # Try to shorten the file path if location is available
            location = if test[:location]
              test[:location].gsub(/^.*\/test\//, "test/")
            else
              "unknown location"
            end

            puts format("%2d. %-50s %8s",
              index + 1,
              test[:name][0..49],  # Truncate long test names
              duration)
            puts "    #{location}" if test[:location]
          end

          # Show total time for all tests
          total_time = test_times.sum { |t| t[:duration] }
          puts "-" * 60
          puts format("Total time in tests: %.3fs", total_time)
        end
      end
    end
  end
end
