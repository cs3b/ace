# frozen_string_literal: true

require "pathname"
require_relative "base_formatter"
require_relative "compact_output"

module Ace
  module TestRunner
    module Formatters
      class CompactFormatter < BaseFormatter
        def on_finish(result)
          $stdout.write(format_stdout(result))
        end

        def format_stdout(result)
          label = {0 => "PASS", 1 => "FAIL", 2 => "INCOMPLETE", 130 => "INTERRUPTED"}.fetch(result.exit_code, "ERROR")
          target = options[:target] || "fast"
          counts = CompactOutput.counts(passed: result.passed, total: result.total_tests,
            failed: result.failed + result.errors, skipped: result.skipped,
            operations: result.operations.size, operation_failures: result.operation_failures)
          duration = format("%.2fs", result.duration)
          heading = "#{label} #{target} #{counts} #{duration} run #{options[:execution_id]}"
          heading += " #{result.pending_files.size} files pending" if result.pending_files.any?
          heading += " (no saved report)" unless report_path
          files = if report_path
            [File.join(report_path, "summary.json"), options[:completion_path]].compact.flat_map { |path| path_aliases(path) }
          end
          max_issues = [options.fetch(:max_failures_to_display, 3), 3].min.clamp(0, 3)
          issues = Array(options[:issues]).take(max_issues).map { |issue| "#{issue[:id]} #{issue[:title]}" }
          CompactOutput.message(heading, report: files, issues: issues, success: result.success?)
        end

        private

        def path_aliases(path)
          absolute = Pathname.new(path)
          relative = absolute.relative_path_from(Pathname.new(options[:invocation_dir] || Dir.pwd).expand_path)
          [relative.to_s, absolute.to_s].sort_by(&:bytesize)
        end
      end
    end
  end
end
