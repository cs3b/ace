# frozen_string_literal: true

require "pathname"
require "prism"
require "yaml"
require_relative "git_changes"
require_relative "package_inputs"

module Ace
  module TestRunner
    module Molecules
      # Computes package impact using ownership and dependency declarations
      # on both sides of the comparison.
      class PackageImpact
        DEPENDENCIES = %i[add_dependency add_runtime_dependency add_development_dependency].freeze
        SHARED_INPUT = %r{\A(?:\.ace/(?:test/|test-runner/)|\.bundle/|bin/(?:ace-test|ace-test-suite)\z|Gemfile(?:\.lock)?\z|Rakefile\z|mise\.toml\z|\.ruby-version\z|\.node-version\z|package(?:-lock)?\.json\z|pnpm-lock\.yaml\z|yarn\.lock\z|bun\.lockb?\z)}
        DOCUMENTATION = %r{\A(?:docs/|\.ace-(?:tasks|retros|ideas)/|(?:README|CHANGELOG)(?:\.md)?\z)}

        attr_reader :git, :changes, :reasons, :excluded

        def initialize(repository, requested_base:)
          @repository = repository
          @root = repository.root
          @git = GitChanges.new(@root, requested_base: requested_base)
          @changes = git.entries
          @current = current_inventory
          @previous = previous_inventory
          @reasons = Hash.new { |hash, name| hash[name] = [] }
          @excluded = []
          discover_changes
          expand_consumers unless reasons.empty?
        end

        def packages
          @current.filter_map do |name, package|
            package.merge("reasons" => reasons.fetch(name)) if reasons.key?(name)
          end
        end

        def removed_packages
          reasons.keys.reject { |name| @current.key?(name) }
        end

        private

        def current_inventory
          if @repository.packages.empty?
            name = File.basename(@root)
            return {name => {"name" => name, "path" => @root}}
          end
          by_name(@repository.packages)
        end

        def previous_inventory
          document = git.read_base(".ace/test/suite.yml")
          return @current if document.nil? && @repository.packages.empty?
          entries = document ? YAML.safe_load(document, aliases: true).dig("test_suite", "packages") : []
          unless entries.is_a?(Array) && entries.all? { |entry| entry.is_a?(Hash) && %w[name path].all? { |key| entry[key].is_a?(String) } }
            raise Error, "Cannot identify packages in the base suite configuration"
          end
          entries += previous_javascript_packages
          by_name(entries.map { |entry| entry.merge("path" => File.expand_path(entry.fetch("path"), @root)) })
        rescue Psych::Exception, NoMethodError, TypeError, KeyError, ArgumentError
          raise Error, "Cannot identify packages in the base suite configuration"
        end

        def previous_javascript_packages
          config = JavaScriptInventory::CONFIG_FILES.reverse.reduce({}) do |merged, file|
            source = git.read_base(file)
            source ? Ace::Support::Config::Atoms::DeepMerger.merge(merged, YAML.safe_load(source, aliases: true)) : merged
          end
          config.dig("javascript", "packages").to_h.map do |name, policy|
            {"name" => name, "path" => policy.fetch("root"), "javascript" => true,
             "inputs" => policy.fetch("inputs", []), "depends_on" => policy.fetch("depends_on", [])}
          end
        end

        def by_name(entries)
          groups = entries.group_by { |entry| entry.fetch("name") }
          groups.transform_values do |group|
            if group.map { |entry| entry.fetch("path") }.uniq.size > 1
              raise Error, "Ambiguous affected package #{group.first.fetch("name")}"
            end
            group.first
          end
        end

        def discover_changes
          changes.each do |change|
            owner_for(change[:old_path], @previous) if change[:old_path]
            owner_for(change[:path], @current) if change[:path]
          end
        end

        def owner_for(path, inventory)
          if SHARED_INPUT.match?(path)
            (@current.keys | @previous.keys).each { |name| reasons[name] << "shared input #{path}" }
            return
          end
          if DOCUMENTATION.match?(path)
            excluded << {path: path, reason: "documentation or task metadata"}
            return
          end

          absolute = File.expand_path(path, @root)
          owner = inventory.values.select { |package| absolute.start_with?(package.fetch("path") + File::SEPARATOR) }
            .max_by { |package| package.fetch("path").length }
          consumers = inventory.values.select { |package| PackageInputs.consumes?(package, path) }
          unless owner || consumers.any?
            raise Error, "Cannot prove package ownership of #{path}. Review the impact or request global Fast explicitly."
          end
          reasons[owner.fetch("name")] << "changed #{path}" if owner
          consumers.each { |package| reasons[package.fetch("name")] << "declared input #{path}" }
        end

        def expand_consumers
          reverse = Hash.new { |hash, name| hash[name] = [] }
          add_dependencies(reverse, @current, base: false)
          add_dependencies(reverse, @previous, base: true)
          pending = reasons.keys.dup
          until pending.empty?
            name = pending.shift
            reverse[name].uniq.each do |consumer|
              pending << consumer unless reasons.key?(consumer)
              reasons[consumer] << "depends on #{name}"
            end
            reasons[name].uniq!
          end
        end

        def add_dependencies(reverse, inventory, base:)
          paths = base ? git.base_paths : []
          owner_of_gem = inventory.keys.to_h { |name| [name, name] }
          specs = inventory.flat_map do |name, package|
            directory = package.fetch("path")
            relative = Pathname.new(directory).relative_path_from(Pathname.new(@root)).to_s
            raise Error, "Package #{name} lies outside the repository" if relative == ".." || relative.start_with?("../")

            files = if base
              prefix = relative == "." ? "" : relative + "/"
              paths.select { |path| path.start_with?(prefix) && path.delete_prefix(prefix).match?(/\A[^\/]+\.gemspec\z/) }
            else
              Dir.glob(File.join(directory, "*.gemspec"))
            end
            files.map do |file|
              gem_name = File.basename(file, ".gemspec")
              if owner_of_gem.key?(gem_name) && owner_of_gem.fetch(gem_name) != name
                raise Error, "Multiple affected package owners for gem #{gem_name}"
              end
              owner_of_gem[gem_name] = name
              [file, name]
            end
          end
          specs.each do |file, consumer|
            source = base ? git.read_base(file) : File.read(file)
            raise Error, "Cannot inspect dependency declarations in #{file}" unless source

            self.class.dependencies(source, file).each do |gem_name|
              dependency = owner_of_gem[gem_name]
              reverse[dependency] << consumer if dependency && dependency != consumer
            end
          end
          inventory.each do |consumer, package|
            manifest = File.join(package.fetch("path"), "package.json")
            source = if package["javascript"]
              base ? git.read_base(manifest.delete_prefix(@root + File::SEPARATOR)) :
                (File.read(manifest) if File.file?(manifest))
            end
            PackageInputs.dependencies(package, inventory, manifest: source).each do |dependency|
              reverse[dependency] << consumer
            end
          end
        end

        def self.dependencies(source, file)
          parsed = Prism.parse(source)
          raise Error, "Cannot inspect malformed gemspec #{file}" unless parsed.success?

          pending = [parsed.value]
          names = []
          until pending.empty?
            node = pending.pop
            if node.is_a?(Prism::CallNode) && DEPENDENCIES.include?(node.name)
              argument = node.arguments&.arguments&.first
              unless argument.is_a?(Prism::StringNode)
                raise Error, "Cannot prove dynamic dependency in #{file}:#{node.location.start_line}"
              end
              names << argument.unescaped
            end
            pending.concat(node.compact_child_nodes)
          end
          names.uniq
        end
      end
    end
  end
end
