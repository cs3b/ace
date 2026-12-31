# frozen_string_literal: true

require "ace/support/cli"
require_relative "../../version"

module Ace
  module TestRunner
    module CLI
      module Commands
        # ace-support-cli Command class for the test command
        #
        # This command runs tests with flexible package, target, and file selection.
        # All business logic is inline in this single command class.
        class Test < Ace::Support::Cli::Command
          include Ace::Support::Cli::Base

          desc <<~DESC.strip
            Run the repository's declared Fast checks by default.

            SYNTAX:
              ace-test [PACKAGE] [TARGET] [options] [files...]

            SELECTION:
              PACKAGE can be a package name (ace-bundle, @demo/editor) or a path.
              Specify PACKAGE to run only its Fast checks.
              File paths narrow the chosen target and are relative to the package.
              Use --list to find packages, targets and modules.
              Use --plan to inspect a selection without running tests.

            TARGETS:
              fast        Default isolated checks
              feat        Explicit deterministic feature checks
              e2e         Explicit browser checks when declared
              all         The project's explicit deterministic package scope
              full        Complete checks under a protected controller
              Ruby targets also include atoms, molecules, organisms, models and quick.
              Projects may declare additional targets. Choose them explicitly.

            CONFIGURATION:
              Project configuration: .ace/test-runner/config.yml
              The cascade also reads .ace/test/runner.yml.
              Use --config-path to add an explicit override.

            OUTPUT:
              The default output is a compact verdict and report path.
              Use --format progress or --format json for details.
              Exit codes: 0 (pass or informational), 1 (confirmed failure),
                          2 (invalid or incomplete), 130 (interrupted).
          DESC

          # Examples shown in help output
          example [
            "                                    # Repository Fast",
            "ace-bundle molecules                # One Ruby package and target",
            "@demo/editor --list                 # Discover workspace targets",
            "@demo/editor frontend --plan        # Preview an explicit target",
            "@demo/editor fast src/unit/editor.test.ts # Run one Fast file",
            "--failed RUN --issue F01            # Repeat an exact Fast issue",
            "frontend --failed RUN --issue F01   # Repeat an explicit target",
            "--affected --plan                   # Inspect changed obligations",
            "--resume RUN                        # Finish a saved request",
            "full --plan                         # Inspect protected obligations"
          ]

          # Output format options
          option :format, type: :string, aliases: %w[-f], desc: "Output format: compact (default), progress, progress-file, json"
          option :report_dir, type: :string, desc: "Report root directory (default: .ace-local/test/reports)"
          option :save_reports, type: :boolean, desc: "Save detailed reports (default: enabled)"

          # Test execution options
          option :fail_fast, type: :boolean, desc: "Stop execution on first failure"
          option :fix_deprecations, type: :boolean, desc: "Auto-fix deprecated test patterns"
          option :filter, type: :string, desc: "Run only tests matching pattern"
          option :target, type: :string, aliases: %w[-g], desc: "Select an explicit target from --list"
          option :color, type: :boolean, desc: "Enable/disable colored output (default: enabled)"
          option :config_path, type: :string, aliases: %w[-c], desc: "Load an explicit configuration override"

          # Type conversion options (ace-support-cli returns strings, need to convert to integers)
          option :timeout, type: :string, desc: "Timeout for test execution in seconds"
          option :max_display, type: :string, desc: "Limit displayed issues (up to three in compact output)"
          option :profile, type: :string, desc: "Show N slowest tests (default: 10)"

          option :package, type: :string, desc: "Run only the named package or repository-relative package path"
          option :module, type: :string, desc: "Narrow to a declared functional module"
          option :list, type: :boolean, desc: "Inventory packages, targets and modules without executing tests"
          option :plan, type: :boolean, desc: "Describe the admitted selection without executing tests"
          option :failed, type: :string, desc: "Repeat only failed cases in the saved run"
          option :issue, type: :string, desc: "Repeat only the selected issue from --failed"
          option :seed, type: :string, desc: "Use a specific Minitest seed"
          option :resume, type: :string, desc: "Complete pending groups from a verified saved run"
          option :affected, type: :boolean, desc: "Run affected Fast packages using local sources"
          option :base, type: :string, desc: "Compare --affected against a specific local commit"

          # Execution mode options
          option :parallel, type: :boolean, desc: "Run tests in parallel (experimental)"
          option :per_file, type: :boolean, desc: "Execute each test file separately (slower, for debugging)"
          # File-line selectors resolve exact declarations; mixed whole-file/line input refuses.
          option :direct, type: :boolean, desc: "Force in-process execution (faster, less isolation)"
          option :subprocess, type: :boolean, desc: "Force subprocess execution (slower, full isolation)"
          option :run_in_sequence, type: :boolean, aliases: %w[--ris], desc: "Run test targets sequentially (default)"
          option :run_in_single_batch, type: :boolean, aliases: %w[--risb], desc: "Run all tests together in single batch"

          # Rake integration options
          option :set_default_rake, type: :boolean, desc: "Set ace-test as default rake test runner"
          option :unset_default_rake, type: :boolean, desc: "Remove ace-test as default rake test runner"
          option :check_rake_status, type: :boolean, desc: "Check if ace-test is set as default rake test runner"

          # Cleanup options
          option :cleanup_reports, type: :boolean, desc: "Clean up old test reports (keeps last 10)"
          option :cleanup_keep, type: :string, desc: "Number of reports to keep when cleaning (default: 10)"
          option :cleanup_age, type: :string, desc: "Delete reports older than DAYS (default: 30)"

          # Standard options (inherited from Base but need explicit definition for ace-support-cli)
          option :version, type: :boolean, desc: "Show version information"
          option :quiet, type: :boolean, aliases: %w[-q], desc: "Suppress non-essential output"
          option :verbose, type: :boolean, aliases: %w[-v], desc: "Show verbose output"
          option :debug, type: :boolean, aliases: %w[-d], desc: "Show debug output"

          def call(args: [], **options)
            require_relative "../../molecules/repository_scope"
            require_relative "../../organisms/test_dispatch"
            if options[:version]
              puts "ace-test #{Ace::TestRunner::VERSION}"
              return 0
            end

            %i[package target module filter failed issue resume base].each do |key|
              if options[key].is_a?(String) && options[key].strip.empty?
                raise ArgumentError, "Value for --#{key} must not be empty"
              end
            end

            if options[:timeout] && !options[:timeout].to_s.match?(/\A[1-9]\d*\z/)
              raise ArgumentError, "Use a positive --timeout in seconds"
            end

            if options[:seed] && !options[:seed].match?(/\A\d+\z/)
              raise ArgumentError, "Minitest seed must be a nonnegative integer"
            end

            # Type-convert numeric options (ace-support-cli returns strings, Thor converted to integers)
            # This maintains parity with the Thor implementation
            numeric_options = %i[timeout max_display profile cleanup_keep cleanup_age seed]
            numeric_options.each do |key|
              options[key] = options[key].to_i if options[key]
            end

            # Build test options with defaults
            test_options = build_test_options(options).merge(explicit_options: options.keys)
            if !options[:format] && (options[:quiet] || !(options[:verbose] || options[:profile]))
              test_options[:format] = "compact"
            end
            test_options[:verbose] = false if options[:quiet]
            %i[config_path report_dir].each do |key|
              test_options[key] = File.expand_path(test_options[key]) if test_options[key]
            end

            # Display config summary
            display_config_summary(test_options) if %w[progress progress-file].include?(test_options[:format])

            # Handle special modes first
            result = handle_special_modes(args, test_options)
            return result if result

            Molecules::ExecutionEvidence.watch_parent

            if (unknown = args.find { |argument| argument.start_with?("-") })
              raise ArgumentError, "Unknown test option: #{unknown}"
            end
            repository = Molecules::RepositoryScope.new(config_path: test_options[:config_path])
            arg_parser = Molecules::CliArgumentParser.new(args, package_resolver: repository.resolver, package: options[:package])
            parsed_args = arg_parser.parse
            if options[:target]
              if parsed_args[:target] && parsed_args[:target] != options[:target]
                raise ArgumentError, "Conflicting test targets: #{parsed_args[:target]} and #{options[:target]}"
              end
              parsed_args[:target] = options[:target]
            end
            test_options.merge!(parsed_args)

            dispatch = Organisms::TestDispatch.new(repository, test_options)
            dispatched = dispatch.call
            return dispatched unless dispatched.nil?

            # Label the execution mode: package tests are always deterministic
            # (hermetic fixture environment). Live integration runs only through
            # the E2E entrypoints with explicit target configuration.
            display_deterministic_mode(test_options) if %w[progress progress-file].include?(test_options[:format])

            # Run tests with special exit! handling for Minitest compatibility
            run_tests_with_exit_handling(test_options)
          rescue Ace::TestRunner::Error, ArgumentError => e
            raise Ace::Support::Cli::Error.new(e.message, exit_code: 2)
          rescue Interrupt
            raise Ace::Support::Cli::Error.new("Test execution interrupted", exit_code: 130)
          rescue => e
            raise Ace::Support::Cli::Error.new("Unexpected error: #{e.message}", exit_code: 2)
          end

          private

          def build_test_options(cli_options)
            # Thor returns HashWithIndifferentAccess with string keys internally.
            # Transform to symbol keys for consistent access patterns throughout the codebase.
            symbolized_options = cli_options.transform_keys(&:to_sym)

            # Handle mutually exclusive run mode options
            # --run-in-sequence sets run_in_single_batch to false (default behavior)
            # --run-in-single-batch sets run_in_single_batch to true
            if symbolized_options[:run_in_sequence]
              symbolized_options[:run_in_single_batch] = false
            end
            # Remove the run_in_sequence key as it's only used to set run_in_single_batch
            symbolized_options.delete(:run_in_sequence)
            symbolized_options.delete(:target)

            # Default options - symbolized_options will override these for any explicit values
            {
              format: "progress",
              save_reports: true,
              verbose: false,
              fail_fast: false,
              fix_deprecations: false,
              color: true,
              per_file: false,
              run_in_single_batch: false
            }.merge(symbolized_options)
          end

          def handle_special_modes(args, options)
            # Handle cleanup reports mode
            if options[:cleanup_reports]
              handle_cleanup_reports(options)
              return 0
            end

            # Handle rake integration modes
            if options[:set_default_rake] || options[:unset_default_rake] || options[:check_rake_status]
              handle_rake_integration(options)
              return 0
            end

            # Handle deprecation fixing mode
            if options[:fix_deprecations]
              handle_fix_deprecations
              return 0
            end

            nil # Continue to normal test execution
          end

          def handle_cleanup_reports(options)
            require "ace/test_runner/molecules/report_storage"
            require "ace/test_runner/atoms/timestamp_generator"
            require "ace/test_runner/molecules/config_loader"

            # Load config from cascade (ADR-022 pattern)
            config_loader = Molecules::ConfigLoader.new
            config_data = config_loader.load(options[:config_path])
            config = config_loader.merge_with_options(config_data, options)

            storage = Molecules::ReportStorage.new(
              base_dir: config[:defaults][:report_dir] || ".ace-local/test/reports"
            )

            keep = options[:cleanup_keep] || 10
            age = options[:cleanup_age] || 30

            puts "Cleaning up test reports..."
            puts "  Keeping last #{keep} reports"
            puts "  Deleting reports older than #{age} days"

            deleted = storage.cleanup_old_reports(keep: keep, max_age_days: age)

            if deleted.empty?
              puts "No reports to clean up."
            else
              puts "Deleted #{deleted.size} old reports:"
              deleted.each { |path| puts "  - #{File.basename(path)}" }
            end
          end

          def handle_rake_integration(options)
            require "ace/test_runner/molecules/rake_integration"

            integration = Molecules::RakeIntegration.new

            if options[:set_default_rake]
              result = integration.set_default
              puts result[:message]
              raise Ace::Support::Cli::Error.new(result[:message]) unless result[:success]
              nil
            elsif options[:unset_default_rake]
              result = integration.unset_default
              puts result[:message]
              raise Ace::Support::Cli::Error.new(result[:message]) unless result[:success]
              nil
            elsif options[:check_rake_status]
              status = integration.check_status
              puts "Rake Test Integration Status:"
              puts "  Rakefile exists: #{status[:rakefile_exists]}"
              puts "  ace-test integrated: #{status[:integrated]}"
              puts "  Message: #{status[:message]}"
              puts "  Backup exists: #{status[:backup_exists]}" if status[:backup_exists]
              puts "  Has test task: #{status[:has_test_task]}" if status.key?(:has_test_task)
              nil
            end
          end

          def handle_fix_deprecations
            require "ace/test_runner/molecules/deprecation_fixer"

            puts "Scanning for deprecated test patterns..."

            detector = Atoms::TestDetector.new
            fixer = Molecules::DeprecationFixer.new

            test_files = detector.find_test_files
            fixed_count = 0

            test_files.each do |file|
              result = fixer.fix_file(file, dry_run: false)
              if result[:success] && result[:changes] > 0
                puts "  Fixed #{result[:changes]} deprecations in #{file}"
                fixed_count += result[:changes]
              end
            end

            if fixed_count == 0
              puts "No deprecations found to fix."
            else
              puts "Fixed #{fixed_count} deprecations total."
            end
          end

          def run_tests_with_exit_handling(options)
            exit_code = Ace::TestRunner.run(options)

            # Flush IO buffers before exit! (which skips at_exit handlers including finalizers)
            $stdout.flush
            $stderr.flush

            # IMPORTANT: Use exit! (not exit) to skip Ruby's at_exit handlers.
            # This prevents Minitest from auto-running again via its at_exit hook.
            # When ace-test uses in-process (direct) execution, test files are loaded
            # into the current process. Minitest registers an at_exit handler that would
            # re-run all tests on normal exit. Using exit! bypasses this.
            # See guide://testable-code-patterns for details on this pattern.

            # Note: We cannot use exit! here and return the exit code instead.
            # The exe file wrapper will handle the exit! call.
            exit_code
          end

          def display_deterministic_mode(options)
            return if options[:quiet]

            puts "Test mode: deterministic (hermetic environment)"
          end

          def display_config_summary(options)
            return if options[:quiet]

            require "ace/core"
            Ace::Core::Atoms::ConfigSummary.display(
              command: "test",
              config: options,
              defaults: {},
              options: options,
              quiet: false
            )
          end
        end
      end
    end
  end
end
