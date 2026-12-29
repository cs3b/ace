# frozen_string_literal: true

require "pathname"
require "yaml"
require_relative "package_resolver"

module Ace
  module TestRunner
    module Molecules
      # Reads the existing suite inventory at the owning repository root.
      class RepositoryScope
        attr_reader :root, :suite_config

        def self.find_root(directory = Dir.pwd)
          path = Pathname.new(File.realpath(directory))
          git_root = path.ascend.find { |parent| parent.join(".git").exist? }
          standalone = path.ascend.find do |parent|
            parent.join(".ace/test/suite.yml").file? || parent.join("Gemfile").file?
          end
          (git_root || standalone || path).to_s
        end

        def initialize(directory = Dir.pwd)
          @root = self.class.find_root(directory)
          @suite_config = load_suite
        end

        def packages
          suite_config ? suite_config.fetch("test_suite").fetch("packages") : []
        end

        def resolver
          PackageResolver.new(project_root: root, packages: packages)
        end

        def global_fast?(options)
          !options[:package_dir] && !options[:files] && [nil, "fast"].include?(options[:target])
        end

        def owner_of(path)
          packages.map { |entry| entry.fetch("path") }.uniq
            .select { |directory| path.start_with?(directory + File::SEPARATOR) }
            .max_by(&:length) || root
        end

        def exclusions
          packages.filter_map do |entry|
            next unless entry["fast"] == false

            {name: entry.fetch("name"), path: entry.fetch("path"), reason: entry.fetch("fast_skip_reason"),
             target: entry.fetch("fast_skip_target", "feat")}
          end
        end

        private

        def load_suite
          source = File.join(root, ".ace/test/suite.yml")
          return unless File.exist?(source)

          config = YAML.safe_load_file(source, aliases: true)
          suite = config["test_suite"] if config.is_a?(Hash)
          packages = suite["packages"] if suite.is_a?(Hash)
          unless packages.is_a?(Array) && packages.any?
            raise Error, "No package inventory in #{source}"
          end
          packages.each { |entry| validate_entry!(entry) }
          limit = suite.fetch("max_parallel", 1)
          raise Error, "Suite max_parallel must be a positive integer" unless limit.is_a?(Integer) && limit.positive?

          config
        rescue Psych::Exception, SystemCallError => e
          raise Error, "Cannot read suite inventory #{source}: #{e.message}"
        end

        def validate_entry!(entry)
          unless entry.is_a?(Hash) && %w[name path].all? { |key| entry[key].is_a?(String) && !entry[key].empty? }
            raise Error, "Each suite package requires a name and path"
          end
          path = File.realpath(File.expand_path(entry.fetch("path"), root))
          unless File.directory?(path) && (path == root || path.start_with?(root + File::SEPARATOR))
            raise Error, "Suite package lies outside the repository: #{entry.fetch("path")}"
          end
          entry["path"] = path
          return unless entry["fast"] == false

          reason = entry["fast_skip_reason"]
          unless reason.is_a?(String) && !reason.strip.empty?
            raise Error, "Integration-only package #{entry.fetch("name")} requires a Fast exclusion reason"
          end
        end
      end
    end
  end
end
