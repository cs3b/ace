# frozen_string_literal: true

require_relative "saved_run"
require_relative "../atoms/line_number_resolver"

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
          raise Error, "Run #{source.identity} has no failed Minitest methods" if selected.empty?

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
              raise Error, "Suite issue #{@options[:issue]} has no independently repeatable case"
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
          failed = Array(report.dig("result", "cases")).select { |result| %w[failed error].include?(result["status"]) }
          if issue
            card = run.issue(issue)
            identities = Array(card["cases"])
            unless card["kind"] == "case" && identities.any? && identities.all? { |identity| failed.any? { |f| same_case?(f, identity) } }
              raise Error, "Issue #{issue} has no independently repeatable failure"
            end
            failed = failed.select { |result| identities.any? { |identity| same_case?(result, identity) } }
          end
          return if failed.empty?

          target = @options[:target] || "fast"
          original_target = report.dig("configuration", "target") || "fast"
          if target != "fast" && original_target != target
            raise Error, "Original run used #{original_target.inspect}. Repeat that target explicitly."
          end
          selectors = reconcile(failed, path)
          seeds = failed.map { |result| result["seed"] }.uniq
          seed = @options[:seed] || (seeds.first if seeds.one? && seeds.first.is_a?(Integer))
          {package_dir: path, target: target, files: selectors, seed: seed, source_entry: entry_id,
           source_package_run: run.identity, original_target: original_target}
        end

        def same_case?(left, right)
          right.is_a?(Hash) && %w[class_name name file line].all? { |key| left[key] == right[key] }
        end

        def reconcile(failures, package_dir)
          inventories = {}
          failures.map do |failure|
            file = failure["file"]
            name = "#{failure['class_name']}##{failure['name']}"
            unless file.is_a?(String) && file.start_with?(package_dir + File::SEPARATOR) && File.realpath(file) == file
              raise Error, "Cannot repeat #{name}: its original file is outside the package"
            end

            inventory = (inventories[file] ||= Atoms::LineNumberResolver.known_identities(file))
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
