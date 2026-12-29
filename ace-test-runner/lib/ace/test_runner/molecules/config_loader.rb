# frozen_string_literal: true

require "yaml"
require "ostruct"
require "ace/support/config"

module Ace
  module TestRunner
    module Molecules
      # Load configuration using Ace::Support::Config.create() API
      # Follows ADR-022: Configuration Default and Override Pattern
      #
      # Configuration priority (highest to lowest):
      # 1. CLI options (handled by merge_with_options)
      # 2. Explicit config_path if provided
      # 3. Project config: .ace/test/runner.yml (nearest wins via cascade)
      # 4. User config: ~/.ace/test/runner.yml
      # 5. Gem defaults: ace-test-runner/.ace-defaults/test-runner/config.yml
      class ConfigLoader
        # Load gem defaults for direct access (used by tests)
        # @return [Hash] Default configuration with symbol keys
        def self.load_gem_defaults
          gem_root = Gem.loaded_specs["ace-test-runner"]&.gem_dir ||
            File.expand_path("../../../..", __dir__)

          resolver = Ace::Support::Config.create(
            config_dir: ".ace",
            defaults_dir: ".ace-defaults",
            gem_path: gem_root
          )

          config = resolver.resolve_namespace("test-runner").data
          deep_symbolize_keys(config)
        end

        # Reset method for test isolation (no-op since we don't cache at class level)
        def self.reset_gem_defaults!
          # No-op: Ace::Support::Config.create() is called fresh each time
        end

        def load(config_path = nil)
          gem_root = Gem.loaded_specs["ace-test-runner"]&.gem_dir ||
            File.expand_path("../../../..", __dir__)

          resolver = Ace::Support::Config.create(
            config_dir: ".ace",
            defaults_dir: ".ace-defaults",
            gem_path: gem_root
          )

          # Get merged config from cascade
          config = resolver.resolve_file(["test-runner/config.yml", "test/runner.yml"]).data

          # If explicit config_path provided, merge it on top
          if config_path
            user_config = load_from_file(config_path)
            config = Ace::Support::Config::Atoms::DeepMerger.merge(config, user_config)
          end

          # Convert to symbol keys for backward compatibility
          config = deep_symbolize_keys(config)

          validate_config(config)
          normalize_config(config)
        rescue Ace::Support::Config::Error, Psych::Exception, SystemCallError => e
          raise Error, "Cannot load test configuration#{config_path ? " #{config_path}" : ""}: #{e.message}"
        end

        # JavaScript installation roots may terminate the generic cascade at
        # package.json. Preserve the owning repository's settings.
        def load_for_package(repository, package, config_path = nil)
          return Dir.chdir(repository) { load(config_path) } if package == repository

          shared = Dir.chdir(repository) { load }
          local = Dir.chdir(package) { load(config_path) }
          Ace::Support::Config::Atoms::DeepMerger.merge(shared, local)
        end

        def merge_with_options(config, options)
          merged = deep_copy(config)

          # Override defaults with command-line options
          if options[:format]
            merged[:defaults] ||= {}
            merged[:defaults][:reporter] = options[:format]
          end

          if options.key?(:color)
            merged[:defaults] ||= {}
            merged[:defaults][:color] = options[:color]
          end

          if options.key?(:fail_fast)
            merged[:defaults] ||= {}
            merged[:defaults][:fail_fast] = options[:fail_fast]
          end

          if options[:report_dir]
            merged[:defaults] ||= {}
            merged[:defaults][:report_dir] = options[:report_dir]
          end

          # Override failure limits with command-line options
          if options[:max_display]
            merged[:failure_limits] ||= {}
            merged[:failure_limits][:max_display] = options[:max_display]
          end

          OpenStruct.new(merged)
        end

        private

        def load_from_file(path)
          data = YAML.safe_load_file(path, permitted_classes: [], aliases: true)
          raise Error, "Test configuration must be a mapping: #{path}" unless data.is_a?(Hash)

          data
        end

        # Recursively convert string keys to symbols
        def deep_symbolize_keys(obj)
          self.class.deep_symbolize_keys(obj)
        end

        # Class method version for use in self.load_gem_defaults
        def self.deep_symbolize_keys(obj)
          case obj
          when Hash
            obj.each_with_object({}) do |(key, value), result|
              result[key.to_sym] = deep_symbolize_keys(value)
            end
          when Array
            obj.map { |item| deep_symbolize_keys(item) }
          else
            obj
          end
        end

        def validate_config(config)
          raise Error, "Test configuration must be a mapping" unless config.is_a?(Hash)
          %i[patterns targets defaults failure_limits execution environment allowed_skips modules javascript protected_full].each do |section|
            next unless config.key?(section)
            raise Error, "Test configuration #{section} must be a mapping" unless config[section].is_a?(Hash)
          end
          config.fetch(:patterns, {}).each do |name, pattern|
            raise Error, "Invalid test pattern: #{name}" unless pattern.is_a?(String) && !pattern.empty?
          end
          config.fetch(:targets, {}).each do |name, members|
            valid = members.is_a?(Array) && members.all? { |member| member.is_a?(String) && !member.empty? }
            raise Error, "Invalid test target definition: #{name}" unless valid
          end
          config.fetch(:modules, {}).each do |name, patterns|
            valid = patterns.is_a?(Array) && patterns.any? && patterns.all? { |pattern| pattern.is_a?(String) && !pattern.empty? }
            raise Error, "Invalid test module declaration: #{name}" unless valid
          end
          config.fetch(:allowed_skips, {}).each do |platform, identities|
            valid = identities.is_a?(Array) && identities.all? { |identity| identity.is_a?(String) && identity.match?(/\A[^#]+#[^#]+\z/) }
            raise Error, "Invalid allowed_skips identities for platform #{platform}" unless valid
          end

          unless config[:version]
            warn "Warning: Configuration missing version field, assuming version 1"
            config[:version] = 1
          end

          if config[:version] > 1
            warn "Warning: Configuration version #{config[:version]} is newer than supported version 1"
          end

          config
        end

        def normalize_config(config)
          # Ensure all sections exist as hashes (defaults already merged in load)
          config[:patterns] ||= {}
          config[:targets] ||= {}
          config[:defaults] ||= {}
          config[:failure_limits] ||= {}
          config[:execution] ||= {}
          config[:environment] ||= {}

          config
        end

        def deep_copy(obj)
          Marshal.load(Marshal.dump(obj))
        end
      end
    end
  end
end
