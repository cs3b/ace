# frozen_string_literal: true

module Ace
  module TestRunner
    module Organisms
      # Executes test targets sequentially with visual separation and fail-fast support
      class SequentialTargetExecutor
        def initialize(test_executor:, result_parser:, formatter: nil)
          @test_executor = test_executor
          @result_parser = result_parser
          @formatter = formatter
        end

        def execute_targets(targets, options = {})
          fail_fast = options[:fail_fast] || options[:target_fail_fast]
          all_results = []
          all_files = []
          target_results = []

          targets = targets.reject { |target| target.fetch(:files).empty? }
          targets.each_with_index do |target, index|
            target_name = target[:name]
            files = target[:files]

            # Notify formatter of target start
            if @formatter&.respond_to?(:on_target_start)
              @formatter.on_target_start(target_name, files.size)
            end

            start_time = Time.now

            # Execute tests for this group
            result = @test_executor.execute_with_progress(files, options) do |event|
              yield(event) if block_given?
            end

            # Parse result
            parsed = if result[:commands] && result[:commands].is_a?(Array)
              # Multiple commands executed (per-file)
              aggregate_results(result.fetch(:execution_outputs), @result_parser)
            else
              @result_parser.parse_output(result[:stdout])
            end

            parsed[:summary] = Molecules::MinitestVerdict.summary(result.fetch(:cases))
            duration = Time.now - start_time
            success = result[:success]

            # Store target result
            target_result = {
              name: target_name,
              success: success,
              duration: duration,
              parsed: parsed,
              files: files
            }
            target_results << target_result
            all_results << result
            all_files.concat(result.fetch(:files, files))
            if result[:exit_code] == 130
              remaining = targets.drop(index + 1).flat_map { |later| later.fetch(:files) }
              return build_aggregated_result(target_results, all_files, all_results, pending: remaining)
            end

            # Notify formatter of target completion
            if @formatter&.respond_to?(:on_target_complete)
              @formatter.on_target_complete(
                target_name,
                success,
                duration,
                parsed[:summary]
              )
            end

            # Stop if target failed and fail_fast is enabled
            if fail_fast && !success
              pending = targets.drop(index + 1).flat_map { |target| target.fetch(:files) }
              return build_aggregated_result(target_results, all_files, all_results, stopped: target_name,
                pending: pending)
            end
          end

          # All targets completed successfully (or fail_fast not enabled)
          build_aggregated_result(target_results, all_files, all_results)
        rescue Interrupt
          pending = targets.drop(all_results.size).flat_map { |target| target.fetch(:files) }
          partial = build_aggregated_result(target_results, all_files, all_results, pending: pending)
          Molecules::MinitestVerdict.interrupt(partial)
        end

        private

        def aggregate_results(individual_outputs, parser)
          # Preserve exact executor boundaries, including headerless partial output.

          aggregated = {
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
            parsed = parser.parse_output(output)

            aggregated[:summary][:runs] += parsed[:summary][:runs]
            aggregated[:summary][:assertions] += parsed[:summary][:assertions]
            aggregated[:summary][:failures] += parsed[:summary][:failures]
            aggregated[:summary][:errors] += parsed[:summary][:errors]
            aggregated[:summary][:skips] += parsed[:summary][:skips]
            aggregated[:summary][:passed] += parsed[:summary][:passed]

            aggregated[:failures].concat(parsed[:failures])
            aggregated[:deprecations].concat(parsed[:deprecations])
            aggregated[:duration] += parsed[:duration]
            aggregated[:test_times].concat(parsed[:test_times]) if parsed[:test_times]
          end

          aggregated[:test_times].sort_by! { |t| -t[:duration] } if aggregated[:test_times]
          aggregated
        end

        def build_aggregated_result(target_results, all_files, all_results, stopped: nil, pending: [])
          # Aggregate all parsed results
          total_summary = {
            runs: 0,
            assertions: 0,
            failures: 0,
            errors: 0,
            skips: 0,
            passed: 0
          }
          all_failures = []
          all_deprecations = []
          total_duration = 0.0
          all_test_times = []

          target_results.each do |tr|
            parsed = tr[:parsed]
            total_summary[:runs] += parsed[:summary][:runs]
            total_summary[:assertions] += parsed[:summary][:assertions]
            total_summary[:failures] += parsed[:summary][:failures]
            total_summary[:errors] += parsed[:summary][:errors]
            total_summary[:skips] += parsed[:summary][:skips]
            total_summary[:passed] += parsed[:summary][:passed]

            all_failures.concat(parsed[:failures] || [])
            all_deprecations.concat(parsed[:deprecations] || [])
            total_duration += tr[:duration]
            all_test_times.concat(parsed[:test_times] || [])
          end

          # Sort test times
          all_test_times.sort_by! { |t| -t[:duration] } unless all_test_times.empty?

          # Combine stdout and stderr
          combined_stdout = all_results.map { |r| r[:stdout] }.join("\n")
          combined_stderr = all_results.map { |r| r[:stderr] }.join("\n")

          # Determine success
          success = all_results.all? { |result| result[:success] == true } &&
            total_summary[:failures] == 0 && total_summary[:errors] == 0

          {
            stdout: combined_stdout,
            stderr: combined_stderr,
            success: success,
            duration: total_duration,
            commands: all_results.map { |r| r[:command] || r[:commands] }.flatten.compact,
            parsed_result: {
              summary: total_summary,
              failures: all_failures,
              deprecations: all_deprecations,
              duration: total_duration,
              test_times: all_test_times
            },
            files: all_files.uniq,
            cases: all_results.flat_map { |result| result.fetch(:cases) },
            incomplete_groups: all_results.flat_map { |result| result.fetch(:incomplete_groups, []) },
            exit_code: all_results.map { |result| result.fetch(:exit_code) }.max || 2,
            pending_files: all_results.flat_map { |result| result.fetch(:pending_files, []) } + pending,
            stopped_at_target: stopped
          }
        end
      end
    end
  end
end
