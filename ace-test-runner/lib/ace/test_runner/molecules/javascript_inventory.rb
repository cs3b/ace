# frozen_string_literal: true

require "json"
require "pathname"
require_relative "config_loader"

module Ace
  module TestRunner
    module Molecules
      # Reads package ownership and cost policy without invoking the Node toolchain.
      class JavaScriptInventory
        CONFIG_FILES = %w[.ace/test-runner/config.yml .ace/test/runner.yml].freeze
        ENGINE_DEPENDENCIES = %w[vitest @playwright/test].freeze
        attr_reader :packages, :global_targets, :affected_diagnostics

        def initialize(root, config_path: nil)
          @root = root
          @packages = []
          @global_targets = {}
          manifests = discover_manifests
          return if manifests.empty? && !config_path &&
            CONFIG_FILES.none? { |file| File.file?(File.join(root, file)) }

          config = Dir.chdir(root) { ConfigLoader.new.load(config_path) }.fetch(:javascript, {})
          @global_targets = config.fetch(:global_targets, {})
          @affected_diagnostics = config[:affected_diagnostics]
          unless @global_targets.is_a?(Hash) && @global_targets.all? do |target, scopes|
            !%i[fast full system all-with-e2e].include?(target) && scopes.is_a?(Hash) && !scopes.empty? &&
              scopes.values.all? { |scope| scope.is_a?(String) && !scope.empty? && !%w[full system all-with-e2e].include?(scope) }
          end
            raise Error, "JavaScript global_targets must map explicit targets to package target mappings"
          end
          declarations = config.fetch(:packages, {})
          raise Error, "javascript.packages must be a mapping" unless declarations.is_a?(Hash)

          @packages = declarations.map { |name, policy| declared_package(name.to_s, policy) }
          manifests.each do |path, manifest|
            add_candidate(path, manifest) unless @packages.any? { |entry| entry.fetch("path") == path }
          end
          reject_conflicts!
        end

        def find(path)
          return unless path

          packages.find { |package| package.fetch("path") == path }
        end

        private

        def declared_package(name, policy)
          raise Error, "Invalid JavaScript package declaration for #{name}" unless policy.is_a?(Hash)

          path = package_root(policy[:root])
          manifest = read_manifest(path)
          if manifest["name"] != name
            raise Error, "JavaScript package #{name} disagrees with #{File.join(path, 'package.json')} (#{manifest['name'].inspect})"
          end

          entry = {"name" => name, "path" => path, "javascript" => true, "policy" => policy,
                   "inputs" => policy.fetch(:inputs, []), "depends_on" => policy.fetch(:depends_on, [])}
          if policy[:fast] == false
            reason = policy[:fast_skip_reason]
            target = policy[:fast_skip_target]
            unless reason.is_a?(String) && !reason.strip.empty? && target.is_a?(String) &&
                target != "fast" && policy[:targets].is_a?(Hash) && policy[:targets].key?(target.to_sym)
              raise Error, "Integration-only package #{name} requires a Fast exclusion reason and explicit target"
            end
            entry.merge!("fast" => false, "fast_skip_reason" => reason, "fast_skip_target" => target)
          end
          entry
        end

        def package_root(value)
          unless value.is_a?(String) && !value.empty? && !Pathname.new(value).absolute?
            raise Error, "JavaScript package root must be a relative directory"
          end

          path = File.realpath(File.expand_path(value, @root))
          unless Dir.exist?(path) && (path == @root || path.start_with?(@root + File::SEPARATOR))
            raise Error, "JavaScript package root is outside the repository: #{value}"
          end
          path
        rescue SystemCallError
          raise Error, "Cannot read JavaScript package root: #{value}"
        end

        def discover_manifests
          root_manifest = File.join(@root, "package.json")
          manifest = read_manifest(@root) if File.file?(root_manifest)
          patterns = manifest&.fetch("workspaces", []) || []
          patterns = patterns.fetch("packages", []) if patterns.is_a?(Hash)
          unless patterns.is_a?(Array) && patterns.all? { |pattern| pattern.is_a?(String) && !pattern.start_with?("/") }
            raise Error, "Invalid npm workspaces in #{root_manifest}"
          end

          # Discover immediate independent installs as well as npm workspaces.
          candidates = patterns.flat_map do |pattern|
            Dir.glob(File.join(pattern, "package.json"), base: @root)
          end + Dir.glob("*/package.json", base: @root)
          candidates << "package.json" if manifest
          candidates = candidates.reject { |file| file.split("/").include?("node_modules") }
          candidates.map { |file| File.dirname(file) }.uniq.to_h do |directory|
            path = package_root(directory)
            [path, path == @root ? manifest : read_manifest(path)]
          end
        end

        def add_candidate(path, manifest)
          engines = %w[dependencies devDependencies].flat_map do |kind|
            manifest_map(path, manifest, kind).keys
          end & ENGINE_DEPENDENCIES
          scripts = manifest_map(path, manifest, "scripts")
          if scripts.values.any? { |command| command.is_a?(String) && command.match?(/\Anode\s+--test(?:\s|\z)/) }
            engines << "node"
          end
          return if engines.empty?

          name = manifest["name"]
          raise Error, "Missing package name in #{File.join(path, 'package.json')}" unless name.is_a?(String) && !name.empty?

          @packages << {"name" => name, "path" => path, "javascript" => true, "detected_engines" => engines}
        end

        def manifest_map(path, manifest, key)
          value = manifest[key]
          return {} if value.nil?
          return value if value.is_a?(Hash)

          raise Error, "Expected an object for #{key} in #{File.join(path, "package.json")}"
        end

        def read_manifest(path)
          manifest = File.join(path, "package.json")
          data = JSON.parse(File.read(manifest))
          raise Error, "Expected an object in #{manifest}" unless data.is_a?(Hash)

          data
        rescue JSON::ParserError, SystemCallError => e
          raise Error, "Cannot read JavaScript package manifest #{manifest}: #{e.message}"
        end

        def reject_conflicts!
          %w[name path].each do |key|
            conflict = @packages.group_by { |entry| entry.fetch(key) }.find { |_value, entries| entries.size > 1 }
            raise Error, "Conflicting JavaScript package #{key}: #{conflict.first}" if conflict
          end
        end
      end
    end
  end
end
