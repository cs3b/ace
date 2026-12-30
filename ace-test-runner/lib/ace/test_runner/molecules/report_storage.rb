# frozen_string_literal: true

require "securerandom"
require "digest"

module Ace
  module TestRunner
    module Molecules
      # Handles storage of test reports to filesystem
      class ReportStorage
        def initialize(base_dir: ".ace-local/test/reports")
          @base_dir = base_dir
        end

        def saved_summaries
          report_directories.filter_map do |directory|
            path = File.join(directory, "summary.json")
            next if File.symlink?(path)

            data = JSON.parse(File.read(path))
            data if data.is_a?(Hash) && data["execution_id"] == File.basename(directory)
          rescue JSON::ParserError, SystemCallError
            nil
          end
        end

        def resolve_run(reference)
          unless reference.is_a?(String) && reference.match?(/\A[0-9a-f][0-9a-f-]{3,35}\z/)
            raise Error, "Specify a saved run ID or an unambiguous prefix of at least four characters"
          end
          candidates = report_directories.select do |path|
            name = File.basename(path)
            name.match?(/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/) && name.start_with?(reference)
          end
          raise Error, "Saved run #{reference} was not found or has been removed" if candidates.empty?
          raise Error, "Saved run prefix #{reference} is ambiguous" unless candidates.one?

          File.expand_path(candidates.first)
        end

        def reserve(execution_id = SecureRandom.uuid)
          ensure_base_directory
          directory = File.join(File.realpath(@base_dir), execution_id)
          Dir.mkdir(directory, 0o700)
          directory
        end

        def save_report(report, format: :json, report_dir: nil)
          ensure_base_directory
          report_dir ||= reserve
          report.report_path = report_dir
          report.metadata[:execution_id] = File.basename(report_dir)

          case format
          when :json
            save_json_report(report, report_dir)
            save_summary(report.result, report_dir, metadata: report.metadata)
          when :markdown
            save_markdown_report(report, report_dir)
          when :all
            save_all_formats(report, report_dir)
          else
            raise ArgumentError, "Unknown report format: #{format}"
          end

          create_latest_symlink(report_dir)
          report_dir
        end

        def save_raw_output(output, report_dir)
          ensure_directory(report_dir)
          output_file = File.join(report_dir, "raw_output.txt")
          File.write(output_file, output)
          output_file
        end

        def save_stderr(stderr, report_dir)
          return nil if stderr.nil? || stderr.empty?

          ensure_directory(report_dir)
          stderr_file = File.join(report_dir, "raw_stderr.txt")
          File.write(stderr_file, stderr)
          stderr_file
        end

        def save_summary(result, report_dir, metadata: {})
          ensure_directory(report_dir)
          summary_file = File.join(report_dir, "summary.json")

          summary_data = {
            execution_id: File.basename(report_dir),
            assertions: result.assertions,
            passed: result.passed,
            failed: result.failed,
            errors: result.errors,
            skipped: result.skipped,
            total: result.total_tests,
            operations: result.operations.size,
            operation_failures: result.operation_failures,
            pass_rate: result.pass_rate,
            duration: result.duration,
            success: result.success?,
            exit_code: result.exit_code,
            timestamp: Time.now.utc.iso8601(6)
          }

          summary_data[:resume] = metadata[:resume] if metadata[:resume]
          summary_data[:lineage] = metadata[:lineage] if metadata[:lineage]
          index = File.join(report_dir, "issues.json")
          if File.file?(index)
            summary_data[:issues] = "issues.json"
            summary_data[:issues_digest] = Digest::SHA256.file(index).hexdigest
          end
          File.open(summary_file, "wx") { |file| file.write(JSON.pretty_generate(summary_data)) }
          summary_file
        end

        def save_failures(failures, report_dir)
          return nil if failures.empty?

          ensure_directory(report_dir)
          failures_file = File.join(report_dir, "failures.json")

          failures_data = failures.map(&:to_h)
          File.write(failures_file, JSON.pretty_generate(failures_data))
          failures_file
        end

        def save_individual_failure_reports(failures, report_dir, formatter)
          return [] if failures.empty?

          failures_dir = File.join(report_dir, "failures")
          ensure_directory(failures_dir)

          report_files = []
          failures.each_with_index do |failure, index|
            filename = generate_failure_filename(failure, index + 1)
            filepath = File.join(failures_dir, filename)

            content = formatter.generate_failure_report(failure, index + 1)
            File.write(filepath, content)
            report_files << filepath
          end

          # Create an index file for ALL failures (not just the limited ones)
          create_failure_index(failures, failures_dir)

          report_files
        end

        def list_reports(limit: 10)
          ensure_base_directory

          report_directories
            .map { |d| report_info(d) }
            .compact
            .sort_by { |r| r[:timestamp] }
            .reverse
            .take(limit)
        end

        def latest_report_path
          latest_link = File.join(@base_dir, "latest")
          return nil unless File.exist?(latest_link) && File.symlink?(latest_link)

          File.readlink(latest_link)
        end

        def load_report(report_dir)
          return nil unless Dir.exist?(report_dir)

          summary_file = File.join(report_dir, "summary.json")
          return nil unless File.exist?(summary_file)

          summary = JSON.parse(File.read(summary_file), symbolize_names: true)

          # Load additional data if available
          failures_file = File.join(report_dir, "failures.json")
          failures = if File.exist?(failures_file)
            JSON.parse(File.read(failures_file), symbolize_names: true)
          else
            []
          end

          {
            summary: summary,
            failures: failures,
            report_dir: report_dir
          }
        end

        def cleanup_old_reports(keep: 10, max_age_days: 30)
          ensure_base_directory

          cutoff_time = Time.now - (max_age_days * 24 * 60 * 60)
          deleted = []

          # In centralized mode, base_dir contains package subfolders; in legacy mode it may contain reports directly.
          reports_by_scope = report_directories
            .map { |d| report_info(d) }
            .compact
            .group_by { |r| File.dirname(r[:path]) }

          reports_by_scope.each_value do |reports|
            sorted = reports.sort_by { |r| r[:timestamp] }.reverse

            to_keep = sorted.take(keep)
            to_keep += sorted.select { |r| r[:timestamp] > cutoff_time }
            to_keep_paths = to_keep.map { |r| r[:path] }.uniq

            sorted.each do |report|
              next if to_keep_paths.include?(report[:path])

              FileUtils.rm_rf(report[:path])
              deleted << report[:path]
            end
          end

          deleted
        end

        private

        def generate_failure_filename(failure, index)
          # Create a safe filename from the test name
          test_name = failure.full_test_name.gsub(/\W+/, "_").downcase
          test_name = test_name[0...50] if test_name.length > 50
          format("%03d-%s.md", index, test_name)
        end

        def create_failure_index(failures, failures_dir)
          index_file = File.join(failures_dir, "index.md")

          lines = []
          lines << "# Test Failures Index"
          lines << ""
          lines << "Total failures: #{failures.size}"
          lines << ""
          lines << "## Failures"
          lines << ""

          failures.each_with_index do |failure, index|
            filename = generate_failure_filename(failure, index + 1)
            lines << "#{index + 1}. [#{failure.full_test_name}](./#{filename})"
            lines << "   - **Type:** #{failure.type}"
            lines << "   - **Location:** `#{failure.location}`"
            lines << ""
          end

          File.write(index_file, lines.join("\n"))
        end

        def ensure_base_directory
          FileUtils.mkdir_p(@base_dir) unless Dir.exist?(@base_dir)
        end

        def ensure_directory(dir)
          FileUtils.mkdir_p(dir) unless Dir.exist?(dir)
        end

        def create_latest_symlink(report_dir)
          latest_link = File.join(@base_dir, "latest")
          temporary = "#{latest_link}.#{SecureRandom.uuid}"
          File.symlink(File.basename(report_dir), temporary)
          File.rename(temporary, latest_link)
        ensure
          FileUtils.rm_f(temporary) if temporary
        end

        def save_json_report(report, report_dir)
          report_file = File.join(report_dir, "report.json")
          File.open(report_file, "wx") { |file| file.write(report.to_json) }
          report_file
        end

        def save_markdown_report(report, report_dir)
          report_file = File.join(report_dir, "report.md")
          File.write(report_file, report.to_markdown)
          report_file
        end

        def save_all_formats(report, report_dir)
          files = [
            save_json_report(report, report_dir),
            save_markdown_report(report, report_dir),
            save_summary(report.result, report_dir, metadata: report.metadata)
          ]

          if report.result.has_failures?
            files << save_failures(report.result.failures_detail, report_dir)
          end

          files.compact
        end

        def report_info(dir)
          return nil unless Dir.exist?(dir)

          summary_file = File.join(dir, "summary.json")
          return nil unless File.exist?(summary_file)

          summary = JSON.parse(File.read(summary_file), symbolize_names: true)
          return unless summary.is_a?(Hash) && summary[:timestamp].is_a?(String)
          if summary.key?(:execution_id)
            return unless summary[:execution_id] == File.basename(dir)
          else
            # Legacy reports have descriptive directory names and no run ID.
            return unless %i[success total passed failed].all? { |key| summary.key?(key) }
          end

          {
            path: dir,
            name: File.basename(dir),
            timestamp: Time.parse(summary[:timestamp]),
            success: summary[:success],
            stats: {
              passed: summary[:passed],
              failed: summary[:failed],
              total: summary[:total]
            }
          }
        rescue JSON::ParserError, ArgumentError
          nil
        end

        def report_directories
          return [] unless Dir.exist?(@base_dir)

          base = File.realpath(@base_dir)
          # Direct, package and scoped npm paths. Never interpret a copied
          # artifact nested inside an existing run as another report.
          Dir.glob(["*/summary.json", "*/*/summary.json", "*/*/*/summary.json"], base: base).filter_map do |relative|
            components = relative.split("/")
            next if (1..components.size - 2).any? { |i| File.exist?(File.join(base, *components.take(i), "summary.json")) }

            path = File.join(base, relative)
            directory = File.dirname(path)
            next if File.symlink?(path) || File.realpath(directory) != directory

            directory
          rescue SystemCallError
            nil
          end
        end
      end
    end
  end
end
