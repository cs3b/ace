# frozen_string_literal: true

require "json"
require "digest"
require_relative "execution_evidence"
require_relative "report_storage"

module Ace
  module TestRunner
    module Molecules
      # Loads one verified saved report. The latest link and console output
      # cannot supply a run identity.
      class SavedRun
        attr_reader :directory, :identity, :summary

        def initialize(storage, reference)
          @storage = storage
          @directory = @storage.resolve_run(reference)
          @identity = File.basename(directory)
          @summary = read_mapping(File.join(directory, "summary.json"))
          raise Error, "Mismatched execution summary for #{identity}" unless summary["execution_id"] == identity
        end

        def suite?
          summary["results"].is_a?(Array)
        end

        def issue(id)
          if summary["exit_code"] == 0 && !summary.key?("issues_digest")
            raise Error, "Run #{identity} passed and has no issues. Select a failed run."
          end
          path = File.join(directory, "issues.json")
          index = read_mapping(path)
          unless summary["issues_digest"] == Digest::SHA256.file(path).hexdigest
            raise Error, "Issue index changed since run #{identity}"
          end
          unless index["execution_id"] == identity && index["issues"].is_a?(Array)
            raise Error, "Mismatched issue index for #{identity}"
          end
          matches = index.fetch("issues").select { |entry| entry.is_a?(Hash) && entry["id"] == id }
          raise Error, "Unknown or ambiguous issue #{id} for run #{identity}" unless matches.one?

          matches.first
        end

        def diagnostic_path(issue = nil)
          # Derive the location from the run, never from a saved command or card path.
          if issue.is_a?(String) && issue.match?(/\AF\d+\z/)
            folder = File.join(directory, "issues")
            card = File.join(folder, "#{issue}.md")
            return card if !File.symlink?(folder) && !File.symlink?(card) && File.file?(card)
          end
          index = File.join(directory, "issues.json")
          return index if !File.symlink?(index) && File.file?(index)

          File.join(directory, "summary.json")
        end

        def package_report(repository_root, entry: nil)
          report = read_mapping(File.join(directory, "report.json"))
          path = report.dig("environment", "working_directory")
          unless path.is_a?(String) && File.realpath(path) == path &&
              (path == repository_root || path.start_with?(repository_root + File::SEPARATOR))
            raise Error, "Run #{identity} belongs to another checkout"
          end
          receipt_path = File.join(path, ".ace-local/test/completions", "#{identity}.json")
          receipt = read_mapping(receipt_path)
          unless receipt["pid"].is_a?(Integer) && receipt["package"].is_a?(String) &&
              receipt["entry_id"].is_a?(String) && (!entry || entry == receipt["entry_id"])
            raise Error, "Invalid package completion identity for #{identity}"
          end
          evidence = ExecutionEvidence.new(package_path: path, package: receipt.fetch("package"),
            entry_id: receipt.fetch("entry_id"), identity: identity)
          data = evidence.read(pid: receipt.fetch("pid"), save_reports: true)
          unless data.fetch(:report_dir) == directory
            raise Error, "Completion for #{identity} points to a different report"
          end

          [path, receipt.fetch("entry_id"), report]
        rescue SystemCallError
          raise Error, "Package checkout for run #{identity} is unavailable"
        end

        def resume_summary(repository_root)
          return summary if suite?

          _path, entry, report = package_report(repository_root)
          context = report.dig("metadata", "resume")
          unless context && context == summary["resume"]
            raise Error, "Run #{identity} has no verified resume context"
          end
          self.class.expand_resume(summary, directory, entry)
        end

        def self.expand_resume(summary, directory = nil, entry = nil)
          context = summary["resume"]
          return summary unless context.is_a?(Hash) && context["groups"].is_a?(Array) && context["groups"].one?

          request = context.fetch("groups").first
          result = summary.slice("total", "passed", "failed", "errors", "skipped", "assertions", "duration",
            "operations", "operation_failures", "execution_id", "exit_code", "success")
          result["entry_id"] = entry || request.fetch("entry_id")
          result["report_dir"] = directory if directory
          summary.merge(context).merge("results" => [result])
        end

        def child(entry)
          unless entry.is_a?(Hash) && entry["execution_id"].is_a?(String)
            raise Error, "Suite package has no verified saved run"
          end
          child = self.class.new(@storage, entry.fetch("execution_id"))
          if child.suite? || child.directory != entry["report_dir"]
            raise Error, "Suite package report for #{entry.fetch('execution_id')} does not match the saved run"
          end

          child
        end

        private

        def read_mapping(path)
          raise Error, "Unsafe saved report: #{path}" unless File.file?(path) && !File.symlink?(path)

          data = JSON.parse(File.read(path))
          raise Error, "Invalid saved report: #{path}" unless data.is_a?(Hash)

          data
        rescue JSON::ParserError, SystemCallError
          raise Error, "Unreadable saved report: #{path}"
        end
      end
    end
  end
end
