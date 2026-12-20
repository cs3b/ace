# frozen_string_literal: true

require "yaml"

module Ace
  module Support
    module Config
      module Models
        # The selected bundle is the catalog. No network, lockfile parsing or generated index.
        class ModernizationCatalog
          attr_reader :packages, :documents

          def self.specs
            active = Gem.loaded_specs
            return active.values if defined?(Bundler) && Bundler.respond_to?(:load) && ENV["BUNDLE_GEMFILE"]

            Gem::Specification.latest_specs.map { |spec| active.fetch(spec.name, spec) }
          end

          def initialize(specs = self.class.specs)
            @packages = specs.select { |spec| spec.name.start_with?("ace-") }.sort_by(&:name).to_h { |s| [s.name, s] }
            @documents = {}
            @skipped = []
            @paths = {}
            packages.each_value do |spec|
              Dir.glob(File.join(spec.full_gem_path, "migrations", "*.md")).each { |path| read(spec, path) }
            end
          end

          def complete?(name)
            !@skipped.include?(name)
          end

          def fetch(id)
            documents.fetch(id) { raise Error, "Unknown suggestion: #{id}" }
          end

          def skill
            handbook = packages["ace-handbook"]
            path = handbook && File.join(handbook.full_gem_path, "handbook/skills/as-ace-modernize/SKILL.md")
            return File.read(path) if path && File.file?(path)

            raise Error, "Install or update ace-handbook in this bundle to use as-ace-modernize."
          end

          private

          def read(spec, path)
            # Only expose the short header to the caller until it requests the document.
            text = File.read(path)
            header = text.match(/\A---\r?\n(.*?)^---\r?\n/m)
            raise Error, "missing YAML header or advice" unless header && !header.post_match.strip.empty?

            data = YAML.safe_load(header[1])
            raise Error, "expected a mapping" unless data.is_a?(Hash)
            id = data.fetch("id")
            revision = data.fetch("revision")
            raise Error, "expected #{spec.name}.<topic>" unless /\A#{Regexp.escape(spec.name)}\.[a-z0-9_-]+\z/.match?(id.to_s)
            if @paths.key?(id)
              documents.delete(id)
              raise Error, "duplicate ID #{id} also in #{@paths[id]}"
            end
            @paths[id] = path
            raise Error, "expected a positive revision" unless revision.is_a?(Integer) && revision.positive?

            introduced, published = data.fetch_values("introduced_in", "published_in").map do |value|
              raise Error, "expected a version" if value.to_s.strip.empty?

              Gem::Version.new(value.to_s)
            end
            raise Error, "inconsistent versions" unless published.between?(introduced, spec.version)

            name = File.basename(path, ".md")
            stamp = name[/\A([0-9a-z]{2}[0-9a-u][0-9a-z]{3})-/, 1] unless name == id.split(".").last
            after = data.fetch("after", [])
            unless after.is_a?(Array) && after.all? { |ref| ref.is_a?(String) }
              warn "#{path}: ignoring invalid after (expected a list of IDs)"
              after = []
            end
            documents[id] = {gem: spec.name, id: id, revision: revision, title: data.fetch("title", id),
              introduced_in: introduced.to_s, published_in: published.to_s, path: path}
            documents[id][:b36ts] = stamp if stamp
            documents[id][:after] = after.uniq unless after.empty?
          rescue Error, Psych::Exception, ArgumentError, KeyError, SystemCallError => e
            @skipped << spec.name
            warn "Skipping #{path}: #{e.message}"
          end
        end
      end
    end
  end
end
