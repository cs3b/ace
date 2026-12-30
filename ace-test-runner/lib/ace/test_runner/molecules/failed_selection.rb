# frozen_string_literal: true

require_relative "saved_run"
require_relative "../atoms/line_number_resolver"
require "shellwords"

module Ace
  module TestRunner
    module Molecules
      # Turns recorded failed methods into exact selectors in the current tree.
      class FailedSelection
        attr_reader :source

        def initialize(repository, options)
          @repository = repository
          @options = options
          report_root = options[:report_dir] || File.join(repository.root, ".ace-local/test/reports")
          @source = SavedRun.new(ReportStorage.new(base_dir: report_root), options.fetch(:failed))
        end

        def requests
          selected = if source.suite?
            suite_requests
          else
            [package_request(source, issue: @options[:issue])].compact
          end
          if selected.empty?
            raise Error, "Run #{source.identity} has no independently repeatable failures. Inspect #{source.diagnostic_path}"
          end

          if @options[:package_dir] && selected.any? { |request| request.fetch(:package_dir) != @options[:package_dir] }
            raise Error, "The requested failures include cases in another package"
          end
          selected
        end

        private

        def suite_requests
          issue = source.issue(@options[:issue]) if @options[:issue]
          unless source.summary["repository"] == @repository.root
            raise Error, "Suite run #{source.identity} belongs to another checkout"
          end
          entries = source.summary.fetch("results").reject { |entry| entry["success"] }
          if issue
            entries = entries.select do |entry|
              entry["entry_id"] == issue["entry_id"] && entry["execution_id"] == issue["child_run"]
            end
            unless entries.one? && issue["child_issue"]
              raise Error, "Suite issue #{@options[:issue]} has no independently repeatable case. Inspect #{source.diagnostic_path}"
            end
          end
          entries.filter_map do |entry|
            unless entry["report_dir"]
              next unless issue
              raise Error, "Suite issue #{@options[:issue]} has no saved package report"
            end
            package_request(source.child(entry), issue: issue && issue["child_issue"], entry: entry["entry_id"])
          end
        end

        def package_request(run, issue:, entry: nil)
          path, entry_id, report = run.package_report(@repository.root, entry: entry)
          cases = Array(report.dig("result", "cases"))
          failed = cases.select { |result| %w[failed error].include?(result["status"]) }
          if issue
            card = run.issue(issue)
            identities = Array(card["cases"])
            unless card["kind"] == "case" && identities.any? && identities.all? { |identity| failed.any? { |f| same_case?(f, identity) } }
              raise Error, "Issue #{issue} has no independently repeatable failure. Inspect #{run.diagnostic_path(issue)}"
            end
            failed = failed.select { |result| identities.any? { |identity| same_case?(result, identity) } }
          end
          return if failed.empty?

          target = @options[:target] || "fast"
          original_target = report.dig("configuration", "target") || "fast"
          javascript = failed.any? { |item| item["engine"] }
          if (target != "fast" || javascript) && original_target != target
            raise Error, "Original run used #{original_target.inspect}. Repeat that target explicitly."
          end
          if javascript
            validate_native_cases!(failed, cases, path, target)
            return {package_dir: path, target: target, files: failed.map { |item| item.fetch("file") }.uniq,
                    native_cases: failed.map { |item| item.slice("engine", "project", "environment", "file", "suite_path", "name", "parameter_row") },
                    source_entry: entry_id, source_package_run: run.identity, original_target: original_target}
          end
          selectors = reconcile(failed, path)
          seeds = failed.map { |result| result["seed"] }.uniq
          seed = @options[:seed] || (seeds.first if seeds.one? && seeds.first.is_a?(Integer))
          {package_dir: path, target: target, files: selectors, seed: seed, source_entry: entry_id,
           source_package_run: run.identity, original_target: original_target}
        end

        def same_case?(left, right)
          if left["engine"]
            return right.is_a?(Hash) && %w[engine package project environment file engine_id].all? { |key| left[key] == right[key] }
          end

          right.is_a?(Hash) && %w[class_name name file line].all? { |key| left[key] == right[key] }
        end

        def validate_native_cases!(failed, original, path, target)
          key = %w[engine project environment file suite_path name parameter_row]
          counts = original.map { |item| item.values_at(*key) }.tally
          failed.each do |item|
            file = item["file"]
            unless %w[vitest node playwright].include?(item["engine"]) && file.is_a?(String) && file.start_with?(path + File::SEPARATOR)
              raise Error, "Invalid native case identity in saved run #{source.identity}"
            end
            unless item["independently_selectable"] && counts.fetch(item.values_at(*key)) == 1
              fallback = item["explicit_scope"]
              fallback ||= ["ace-test", "--package", item["package"], target, file] unless item["engine"] == "playwright"
              action = fallback ? "Run #{Shellwords.join(fallback)} explicitly." : "Select the original browser project with its module."
              raise Error, "Saved case has no unique independent identity. #{action}"
            end
          end
        end

        def reconcile(failures, package_dir)
          inventories = {}
          failures.map do |failure|
            file = failure["file"]
            name = "#{failure['class_name']}##{failure['name']}"
            unless file.is_a?(String) && file.start_with?(package_dir + File::SEPARATOR) && File.realpath(file) == file
              raise Error, "Cannot repeat #{name}: its original file is outside the package"
            end

            inventory = (inventories[file] ||= Atoms::LineNumberResolver.known_identities(file, strict: true))
            matches = inventory.select do |identity|
              identity[:class_name] == failure["class_name"] && identity[:name] == failure["name"]
            end
            unless matches.one?
              raise Error, "Cannot repeat #{name}: expected one current declaration in #{file}. Select that file explicitly."
            end

            "#{file}:#{matches.first.fetch(:line)}"
          rescue SystemCallError
            raise Error, "Cannot repeat #{name}: its original file is unavailable"
          end.uniq
        end
      end
    end
  end
end
