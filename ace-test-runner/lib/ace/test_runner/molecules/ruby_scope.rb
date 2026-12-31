# frozen_string_literal: true

require_relative "pattern_resolver"
require_relative "selection_resolver"
require_relative "../atoms/test_detector"

module Ace
  module TestRunner
    module Molecules
      # Computes the admitted Ruby files without loading test code.
      class RubyScope
        attr_reader :resolver, :target

        def initialize(configuration)
          @configuration = configuration
          @resolver = PatternResolver.new(configuration)
          @detector = Atoms::TestDetector.new(patterns: configuration.patterns)
          @target = configuration.target || "fast"
        end

        def files
          admitted = restrict(resolver.resolve_target(target))
          explicit = Array(@configuration.files)
          return admitted if explicit.empty?

          if @configuration.filter && explicit.any? { |file| file.match?(/:\d+$/) }
            raise Error, "Do not combine --filter with exact file:line selectors"
          end

          allowed = admitted.to_h { |file| [File.realpath(file), true] }
          seen = {}
          explicit.filter_map do |argument|
            selector = Atoms::LineNumberResolver.parse_file_with_line(argument)
            path = selector.fetch(:file)
            raise Error, "Cannot read test selector: #{path}" unless File.file?(path) && File.readable?(path)
            canonical = File.realpath(path)
            unless allowed.key?(canonical)
              raise Error, "Test selector is outside target #{target.inspect}: #{argument}"
            end

            key = [canonical, selector[:line]]
            next if seen[key]

            seen[key] = true
            argument
          end
        end

        def groups
          resolver.resolve_target_sequential(target).filter_map do |group|
            selected = restrict(group.fetch(:files))
            group.merge(files: selected) unless selected.empty?
          end
        end

        private

        def restrict(files)
          if (module_name = @configuration.module_name)
            patterns = @configuration.modules.fetch(module_name.to_sym) do
              available = @configuration.modules.keys.join(", ")
              raise Error, "Unknown test module #{module_name.inspect}. Available modules: #{available}"
            end
            module_files = patterns.flat_map { |pattern| Dir.glob(pattern) }.select { |file| File.file?(file) }
            module_paths = module_files.to_h { |path| [File.realpath(path), true] }
            files = files.select { |file| module_paths.key?(File.realpath(file)) }
          end
          return files unless @configuration.filter

          @detector.filter_by_pattern(files, @configuration.filter)
        end
      end
    end
  end
end
