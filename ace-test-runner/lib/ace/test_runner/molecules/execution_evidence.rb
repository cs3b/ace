# frozen_string_literal: true

require "securerandom"
require "json"
require "fileutils"
require "digest"

module Ace
  module TestRunner
    module Molecules
      # The completion file is published last, after the optional report is complete.
      # A suite reads this exact file once; latest is only a navigation convenience.
      class ExecutionEvidence
        CHANNEL = "ACE_TEST_EXECUTION"
        COUNTS = %w[total passed failed errors skipped assertions].freeze
        attr_reader :identity, :path, :package, :entry_id, :package_path, :lineage, :native_cases

        def initialize(package_path:, package: nil, entry_id: nil, identity: SecureRandom.uuid, path: nil, lineage: nil,
          native_cases: nil, parent_pid: nil, supervisor_fixture: nil)
          @identity = identity
          @package_path = File.realpath(package_path)
          @package = package || File.basename(@package_path)
          @entry_id = entry_id || identity
          @lineage = lineage
          @native_cases = native_cases
          @parent_pid = parent_pid
          @supervisor_fixture = supervisor_fixture
          @path = path || File.join(@package_path, ".ace-local/test/completions", "#{identity}.json")
        end

        def self.for_invocation(package_path, package: nil, lineage: nil)
          channel = ENV[CHANNEL]
          return new(package_path: package_path, package: package, lineage: lineage) unless channel

          data = JSON.parse(channel, symbolize_names: true)
          raise Error, "Execution package path mismatch" unless File.realpath(package_path) == data[:package_path]

          new(**data)
        end

        def channel(supervisor_fixture: @supervisor_fixture)
          JSON.generate(identity: identity, path: path, package: package, entry_id: entry_id, package_path: package_path,
            lineage: lineage, native_cases: native_cases, parent_pid: @parent_pid, supervisor_fixture: supervisor_fixture)
        end

        def self.native_selection(package_path)
          channel = ENV[CHANNEL]
          return unless channel

          data = JSON.parse(channel)
          return unless data["native_cases"]
          raise Error, "Execution package path mismatch" unless data["package_path"] == package_path

          data.fetch("native_cases")
        end

        def self.watch_parent
          channel = ENV[CHANNEL]
          return unless channel && Process.getpgrp == Process.pid

          data = JSON.parse(channel)
          expected = data["parent_pid"]
          return unless expected.is_a?(Integer) && expected.positive?

          if Process.ppid != expected
            clean_supervisor_fixture(data["supervisor_fixture"])
            raise Error, "The suite supervisor stopped before test dispatch"
          end
          Thread.new do
            loop do
              sleep(0.10)
              next if Process.ppid == expected

              clean_supervisor_fixture(data["supervisor_fixture"])
              Process.kill("TERM", -Process.pid)
              break
            end
          end
        end

        def self.clean_supervisor_fixture(path)
          return unless path.is_a?(String) && File.basename(path).start_with?("ace-test-fixture-") &&
            File.join(path, "home") == ENV["HOME"] && !File.symlink?(path) &&
            File.realpath(File.dirname(path)) == File.realpath(Dir.tmpdir)

          FileUtils.remove_entry(path)
        rescue SystemCallError
          nil
        end
        private_class_method :clean_supervisor_fixture

        def publish(result, files:, report_dir: nil)
          data = {
            execution_id: identity, entry_id: entry_id, package: package, package_path: package_path,
            pid: Process.pid, completed: true, selected_files: files, report_dir: report_dir,
            total: result.total_tests, passed: result.passed, failed: result.failed, errors: result.errors,
            skipped: result.skipped, assertions: result.assertions, duration: result.duration,
            success: result.success?, exit_code: result.exit_code, error: result.execution_error,
            pending_files: result.pending_files, lineage: lineage,
            cases_digest: Digest::SHA256.hexdigest(JSON.generate(result.cases)),
            operations: result.operations.size, operation_failures: result.operation_failures,
            operations_digest: Digest::SHA256.hexdigest(JSON.generate(result.operations))
          }
          if report_dir && File.file?(File.join(report_dir, "issues.json"))
            data[:issues_digest] = Digest::SHA256.file(File.join(report_dir, "issues.json")).hexdigest
          end
          FileUtils.mkdir_p(File.dirname(path))
          temporary = "#{path}.#{SecureRandom.uuid}.tmp"
          File.write(temporary, JSON.generate(data))
          # Exclusive publication: a completed invocation may never be replaced.
          File.link(temporary, path)
          data
        ensure
          FileUtils.rm_f(temporary) if temporary
        end

        def read(pid:, save_reports:)
          data = JSON.parse(File.read(path))
          valid = data.is_a?(Hash) && data["completed"] == true &&
            data["execution_id"] == identity && data["entry_id"] == entry_id &&
            data["package"] == package && data["package_path"] == package_path && data["pid"] == pid &&
            data["selected_files"].is_a?(Array) && data["selected_files"].all? { |file| file.is_a?(String) } &&
            COUNTS.all? { |key| data[key].is_a?(Integer) && data[key] >= 0 } &&
            valid_operation_counts?(data) &&
            [true, false].include?(data["success"]) && data["duration"].is_a?(Numeric) &&
            data["duration"].finite? && data["duration"] >= 0 &&
            data["total"] == data.values_at("passed", "failed", "errors", "skipped").sum &&
            [0, 1, 2, 130].include?(data["exit_code"]) && data["success"] == data["exit_code"].zero? &&
            (!data["selected_files"].empty? || data["total"] == 0) &&
            ([2, 130].include?(data["exit_code"]) || valid_test_verdict?(data))
          raise Error, "Invalid or mismatched execution completion evidence" unless valid

          if save_reports
            validate_report!(data)
          elsif data["report_dir"]
            raise Error, "Unexpected saved report in no-save execution"
          end
          data.transform_keys(&:to_sym)
        rescue SystemCallError, JSON::ParserError, TypeError => e
          raise Error, "Unverifiable execution completion evidence: #{e.message}"
        end

        private

        def valid_test_verdict?(data)
          return false if data["selected_files"].empty? || (data["total"] <= data["skipped"] && data.fetch("operations", 0).zero?)

          (data["exit_code"] == 1) == (data["failed"] + data["errors"] + data.fetch("operation_failures", 0) > 0)
        end

        def valid_operation_counts?(data)
          size = data.fetch("operations", 0)
          failed = data.fetch("operation_failures", 0)
          size.is_a?(Integer) && failed.is_a?(Integer) && failed.between?(0, size)
        end

        def valid_operations?(data, summary, report)
          records = report.dig("result", "operations")
          return records.nil? unless data.key?("operations_digest")

          records.is_a?(Array) && records.size == data["operations"] &&
            records.count { |item| item["status"] == "failed" } == data["operation_failures"] &&
            Digest::SHA256.hexdigest(JSON.generate(records)) == data["operations_digest"] &&
            summary["operations"] == data["operations"] && summary["operation_failures"] == data["operation_failures"]
        end

        def validate_report!(data)
          directory = data["report_dir"]
          raise Error, "Missing concrete execution report directory" unless directory.is_a?(String) &&
            File.absolute_path(directory) == directory && File.basename(directory) == identity && !File.symlink?(directory)

          summary = JSON.parse(File.read(File.join(directory, "summary.json")))
          report = JSON.parse(File.read(File.join(directory, "report.json")))
          raise Error, "Mismatched execution summary/report" unless summary.is_a?(Hash) && report.is_a?(Hash) &&
            summary["execution_id"] == identity && report.dig("metadata", "execution_id") == identity &&
            report["report_path"] == directory && report["files_tested"] == data["selected_files"] &&
            report.dig("result", "total_tests") == data["total"] &&
            Digest::SHA256.hexdigest(JSON.generate(report.dig("result", "cases"))) == data["cases_digest"] &&
            valid_operations?(data, summary, report) &&
            summary["issues_digest"] == data["issues_digest"] &&
            COUNTS.all? { |key| summary[key] == data[key] } && summary["success"] == data["success"] &&
            summary["duration"] == data["duration"] && summary["exit_code"] == data["exit_code"] &&
            %w[passed failed errors skipped assertions duration success exit_code].all? { |key| report.dig("result", key) == data[key] }
        end
      end
    end
  end
end
