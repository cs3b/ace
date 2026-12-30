# frozen_string_literal: true

require "json"
require "fileutils"
require "shellwords"
require "uri"
require_relative "../atoms/line_number_resolver"
require_relative "../formatters/compact_output"

module Ace
  module TestRunner
    module Molecules
      # Writes shareable summaries inside the actual execution's report.
      class FailureCards
        def initialize(directory, evidence, target:, environment:)
          @directory = directory
          @evidence = evidence
          @target = target
          @secrets = environment.overrides.filter_map do |key, value|
            value if environment.credential_like?(key) && !value.empty?
          end.sort_by { |value| -value.size }
        end

        def save(result)
          entries = case_entries(result) + operation_entries(result) + incomplete_entries(result)
          return [] if entries.empty?

          FileUtils.mkdir_p(File.join(@directory, "issues"))
          entries.each_with_index do |entry, index|
            entry[:id] = format("F%02d", index + 1)
            entry[:path] = "issues/#{entry.fetch(:id)}.md"
            if entry.delete(:repeatable_native)
              entry[:reproduction] = ["ace-test", @target, "--failed", @evidence.identity, "--issue", entry.fetch(:id)]
            end
            write_card(entry)
          end
          issue_index = {execution_id: @evidence.identity, entry_id: @evidence.entry_id,
            package: @evidence.package, target: @target, issues: entries}
          File.open(File.join(@directory, "issues.json"), "wx") do |file|
            file.write(JSON.pretty_generate(issue_index))
          end
          entries
        end

        private

        def case_entries(result)
          failures = result.failures_detail.to_h { |failure| [failure.full_test_name, failure] }
          result.cases.sort_by { |entry| entry.values_at(:file, :class_name, :name).map(&:to_s) }.filter_map do |entry|
            next unless %w[failed error].include?(entry.fetch(:status))
            next native_case_entry(entry) if entry[:engine]

            identity = entry.slice(:class_name, :name, :file, :line)
            failure = failures["#{entry[:class_name]}##{entry[:name]}"]
            location = failure&.location || identity.values_at(:file, :line).compact.join(":")
            entry_id = "#{entry[:class_name]}##{entry[:name]}"
            title = tidy([entry_id, location].reject(&:empty?).join(" at "))
            {kind: "case", title: title, diagnostic: tidy(entry[:message]), cases: [identity],
             location: location, blocked_count: 0, reproduction: reproduction(identity)}
          end
        end

        def native_case_entry(case_data)
          identity = case_data.slice(:engine, :package, :project, :environment, :file, :line, :column, :suite_path,
            :name, :parameter_row, :occurrence, :engine_id, :browser, :variant)
          location = identity.values_at(:file, :line).compact.join(":")
          title = [case_label(identity), location].join(" at ")
          explicit_scope = case_data[:explicit_scope] if case_data[:engine] == "playwright"
          explicit_scope ||= ["ace-test", "--package", @evidence.package, @target, identity.fetch(:file)] unless case_data[:engine] == "playwright"
          {kind: "case", title: tidy(title), diagnostic: tidy(case_data[:message]), cases: [identity],
           location: location, blocked_count: 0,
           repeatable_native: case_data[:independently_selectable], attachments: Array(case_data[:attempts]).flat_map { |attempt| Array(attempt[:attachments]) },
           reproduction: explicit_scope}
        end

        def incomplete_entries(result)
          return [] if result.execution_success

          groups = result.incomplete_groups
          groups = [{kind: "incomplete", files: [], reason: "Execution could not be verified"}] if groups.empty?
          observed = result.cases.map { |entry| entry.values_at(:class_name, :name, :file) }.to_h { |identity| [identity, true] }
          groups.map do |group|
            files = group.fetch(:files).map { |file| Atoms::LineNumberResolver.parse_file_with_line(file).fetch(:file) }
            planned = group[:identities] || files.grep(/\.rb\z/).flat_map do |file|
              Atoms::LineNumberResolver.known_identities(File.expand_path(file, @evidence.package_path))
            end
            blocked = planned.reject do |identity|
              observed.key?(identity.values_at(:class_name, :name, :file))
            end
            {kind: group.fetch(:kind), title: tidy(group.fetch(:reason)), diagnostic: tidy(group[:diagnostic]),
             cases: blocked, files: files, blocked_count: blocked.size, reproduction: group[:reproduction]}
          end
        end

        def operation_entries(result)
          result.operations.filter_map do |operation|
            next unless operation.fetch(:status) == "failed"

            path = operation.fetch(:file)
            {kind: "operation", title: tidy("Operation #{operation.fetch(:name)} failed"),
             diagnostic: "Process exited #{operation.fetch(:exit)}", cases: [], files: [path], blocked_count: 0,
             reproduction: ["ace-test", "--package", @evidence.package, @target, path]}
          end
        end

        def reproduction(identity)
          return unless identity[:file] && identity[:line].to_i.positive?

          plan = Atoms::LineNumberResolver.resolve_identity(identity[:file], identity[:line])
          return unless plan.values_at(:class_name, :name) == identity.values_at(:class_name, :name)

          ["ace-test", "--package", @evidence.package_path, @target, "#{identity[:file]}:#{identity[:line]}"]
        rescue Atoms::LineNumberResolver::SelectionError
          nil
        end

        def write_card(entry)
          lines = [
            "# #{entry.fetch(:id)} #{markdown_text(entry.fetch(:title))}",
            "", "Scope: #{markdown_text(@evidence.package)} / #{markdown_text(@target)}",
            "Run: #{@evidence.identity}"
          ]
          unless entry.fetch(:diagnostic).empty?
            lines.concat(["", markdown_text(entry.fetch(:diagnostic))])
          end
          if entry.fetch(:kind) != "case" && entry.fetch(:kind) != "operation"
            lines.concat(["", "Known blocked cases: #{entry.fetch(:blocked_count)}. Dynamic cases may require scoped collection."])
          end
          if entry[:files]&.any?
            lines.concat(["", "Files in this group:"])
            entry.fetch(:files).each { |file| lines << "- `#{markdown_text(file)}`" }
          end
          entry.fetch(:cases).each do |identity|
            lines << "- `#{markdown_text(case_label(identity))}`"
          end
          if entry[:reproduction]
            lines.concat(["", "Focused diagnostic:", "", "    #{Shellwords.join(entry.fetch(:reproduction))}"])
          else
            lines.concat(["", "Inspect the group before requesting another run."])
          end
          Array(entry[:attachments]).each do |attachment|
            path = attachment.fetch(:path)
            next unless path.match?(%r{\Aartifacts/[\p{L}\p{M}\p{N}_ ./-]+\z})
            next if path.split("/", -1).any? { |part| part.empty? || %w[. ..].include?(part) }

            link = URI::DEFAULT_PARSER.escape(path)
            lines << "- [#{markdown_text(attachment.fetch(:name))}](../#{link})"
          end
          lines.concat(["", "[Private report](../report.json) · [Private output](../raw_output.txt)", ""])
          File.open(File.join(@directory, entry.fetch(:path)), "wx") { |file| file.write(lines.join("\n")) }
        end

        def case_label(identity)
          if identity[:engine]
            ([identity.fetch(:project)] + identity.fetch(:suite_path) + [identity.fetch(:name)]).reject(&:empty?).join(" > ")
          else
            "#{identity[:class_name]}##{identity[:name]}"
          end
        end

        def tidy(value)
          message = @secrets.reduce(value.to_s) { |text, secret| text.gsub(secret, "[redacted]") }
          Formatters::CompactOutput.truncate(Formatters::CompactOutput.clean(message), 512)
        end

        def markdown_text(value)
          tidy(value).gsub(/[<>`]/, "")
        end
      end
    end
  end
end
