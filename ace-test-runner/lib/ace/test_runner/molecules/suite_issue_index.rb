# frozen_string_literal: true

require "json"
require "pathname"
require "tempfile"
require "fileutils"
require_relative "../formatters/compact_output"

module Ace
  module TestRunner
    module Molecules
      class SuiteIssueIndex
        def initialize(directory)
          @directory = directory
        end

        def save(summary)
          entries = summary.fetch(:results).reject { |package| package[:success] }.flat_map do |package|
            package_entries(package)
          end
          return [] if entries.empty?

          entries.each_with_index do |entry, index|
            entry[:id] = format("F%02d", index + 1)
            write_notice(entry) unless entry[:path]
          end
          data = {execution_id: summary.fetch(:execution_id), target: summary.fetch(:target), issues: entries}
          publish(File.join(@directory, "issues.json")) { |file| file.write(JSON.pretty_generate(data)) }
          entries
        end

        private

        def package_entries(package)
          entry = {package: package.fetch(:package), entry_id: package.fetch(:entry_id),
            child_run: package[:execution_id], child_report: package[:report_dir]}
          issues = child_issues(package).filter_map do |child|
            next unless child.is_a?(Hash) && child[:id].is_a?(String)

            path = child[:path]
            next unless path == "issues/#{child[:id]}.md" && child[:id].match?(/\AF\d+\z/)

            full_path = Pathname.new(File.join(package.fetch(:report_dir), path))
            next unless full_path.file?

            relative = full_path.relative_path_from(Pathname.new(@directory)).to_s
            entry.merge(title: clean(child[:title]), child_issue: child[:id], path: relative)
          end
          return issues if issues.any?

          title = package[:error] || "Package execution could not be verified"
          [entry.merge(title: clean(title))]
        end

        def child_issues(package)
          return [] unless package[:report_dir]

          data = JSON.parse(File.read(File.join(package.fetch(:report_dir), "issues.json")), symbolize_names: true)
          return [] unless data.is_a?(Hash) && data[:execution_id] == package[:execution_id] &&
            data[:entry_id] == package[:entry_id] && data[:issues].is_a?(Array)

          data.fetch(:issues)
        rescue Errno::ENOENT, JSON::ParserError, KeyError, TypeError
          []
        end

        def write_notice(entry)
          FileUtils.mkdir_p(File.join(@directory, "issues"))
          entry[:path] = "issues/#{entry.fetch(:id)}.md"
          title = entry.fetch(:title).gsub(/[<>`]/, "")
          publish(File.join(@directory, entry.fetch(:path))) do |file|
            file.puts "# #{entry.fetch(:id)} #{clean(entry.fetch(:package))}", "", title,
              "", "[Suite summary](../summary.json)"
          end
        end

        # SIGINT can restart finalization after any notice or the index was
        # written. Publish complete files inside this run's reserved directory.
        def publish(path)
          directory = File.dirname(path)
          raise Error, "Unsafe suite issue directory" if File.symlink?(directory)

          Tempfile.create(".issue-", directory) do |file|
            yield file
            file.flush
            file.fsync
            File.rename(file.path, path)
          end
        end

        def clean(text)
          Formatters::CompactOutput.truncate(Formatters::CompactOutput.clean(text), 384)
        end
      end
    end
  end
end
