# frozen_string_literal: true

require "pathname"
require_relative "../atoms/line_number_resolver"

module Ace
  module TestRunner
    module Molecules
      # Intersects declared files, modules and explicit selectors before loading an engine.
      class JavaScriptScope
        attr_reader :entry, :root, :target, :groups

        def initialize(repository, entry, options)
          @repository = repository
          @entry = entry
          @root = entry.fetch("path")
          @target = options[:target] || "fast"
          @options = options
          @policy = entry["policy"] || {}
        end

        def describe(list:)
          if list
            return {engine: "javascript", targets: targets, modules: modules.keys, executed: false,
                    configuration_required: !targets.key?(:fast), detected_engines: entry["detected_engines"]}
          end

          plan = select!
          description = {engine: "javascript", target: target, modules: modules.keys, groups: plan,
                         files: plan.flat_map { |group| group.fetch(:files) }.uniq, executed: false}
          if plan.all? { |group| group[:expected_cases] }
            description[:expected_cases] = plan.sum { |group| group.fetch(:expected_cases) }
          end
          description
        end

        def select!
          return @groups if @groups
          unless targets.key?(:fast)
            detected = Array(entry["detected_engines"]).join(", ")
            raise Error, "Missing Fast policy for #{entry.fetch('name')} (#{detected.empty? ? 'JavaScript' : detected}). Declare javascript.packages in .ace/test-runner/config.yml."
          end
          if @options[:filter] || @options[:seed] || @options[:direct] || @options[:per_file]
            raise Error, "This JavaScript scope requires a declared module or exact file selector"
          end

          declarations = targets.fetch(target.to_sym) do
            raise Error, "Unknown JavaScript target #{target.inspect} for #{entry.fetch('name')}. Use --list."
          end
          unless declarations.is_a?(Array) && declarations.any?
            raise Error, "JavaScript target #{target.inspect} for #{entry.fetch('name')} requires a nonempty group list"
          end

          selected = selectors
          by_module = module_files
          all_groups = declarations.map { |declaration| resolve_vitest(declaration) }
          claims = all_groups.flat_map do |group|
            group.fetch(:files).map { |file| group.values_at(:engine, :project) + [file] }
          end
          raise Error, "Conflicting test ownership in #{entry.fetch('name')} / #{target}" unless claims.uniq == claims

          @groups = all_groups.filter_map do |group|
            original = group.fetch(:files)
            files = by_module ? original & by_module : original
            files &= selected if selected.any?
            next if files.empty?

            group.merge(files: files, expected_cases: original == files ? group[:expected_cases] : nil)
          end
          unknown = selected - @groups.flat_map { |group| group.fetch(:files) }
          unless unknown.empty?
            raise Error, "Test file is outside #{entry.fetch('name')} / #{target}: #{unknown.first}"
          end
          raise Error, "No test files in #{entry.fetch('name')} / #{target}" if @groups.empty?

          @groups
        end

        def verify_local_installation!
          return unless groups.any? { |group| group.fetch(:engine) == "vitest" }

          node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? do |directory|
            path = File.join(directory, "node")
            File.file?(path) && File.executable?(path)
          end
          raise Error, "Missing Node runtime for #{entry.fetch('name')}. Select the project's pinned toolchain." unless node

          manifest = Pathname.new(root).ascend.take_while do |path|
            path.to_s == @repository.root || path.to_s.start_with?(@repository.root + File::SEPARATOR)
          end.map { |path| path.join("node_modules/vitest/package.json") }.find(&:file?)
          unless manifest && manifest.realpath.to_s.start_with?(@repository.root + File::SEPARATOR)
            raise Error, "Missing local Vitest for #{entry.fetch('name')}. Install the project's locked dependencies."
          end
        end

        private

        def targets
          mapping(:targets)
        end

        def modules
          mapping(:modules)
        end

        def mapping(key)
          value = @policy.fetch(key, {})
          raise Error, "Expected JavaScript #{key} mapping for #{entry.fetch('name')}" unless value.is_a?(Hash)

          value
        end

        def resolve_vitest(group)
          unless group.is_a?(Hash) && group[:engine] == "vitest" && group[:project].is_a?(String) &&
              !group[:project].match?(/[?*\[\]{}]/) && group[:environment].is_a?(String) && !group[:environment].empty?
            raise Error, "JavaScript target #{target.inspect} requires a declared Vitest engine, exact project and environment"
          end
          count = group[:expected_cases]
          if count && !(count.is_a?(Integer) && count.positive?)
            raise Error, "expected_cases must be a positive integer in #{entry.fetch('name')} / #{target}"
          end
          config = owned_file(group[:config]) if group[:config]
          allowed = group.fetch(:allowed_skips, [])
          unless allowed.is_a?(Array) && allowed.all? { |item| item.is_a?(String) && !item.empty? }
            raise Error, "allowed_skips must list native Vitest test IDs"
          end
          {engine: "vitest", config: config, project: group.fetch(:project), environment: group.fetch(:environment),
           files: expand_patterns(group[:files]), expected_cases: count, allowed_skips: allowed}
        end

        def selectors
          Array(@options[:files]).map do |arg|
            selection = Atoms::LineNumberResolver.parse_file_with_line(arg)
            if selection[:line]
              raise Error, "Use a whole Vitest file selector: #{arg}"
            end
            owned_file(selection.fetch(:file), absolute: true)
          end.uniq
        end

        def module_files
          name = @options[:module]
          return unless name

          expand_patterns(modules.fetch(name.to_sym) { raise Error, "Unknown JavaScript module #{name.inspect}. Use --list." })
        end

        def expand_patterns(patterns)
          unless patterns.is_a?(Array) && patterns.any? && patterns.all? { |item| item.is_a?(String) && !item.empty? }
            raise Error, "Declare nonempty file patterns for #{entry.fetch('name')} / #{target}"
          end
          patterns.flat_map do |pattern|
            if Pathname.new(pattern).absolute? || pattern.split("/").any? { |part| part == ".." || part == "node_modules" }
              raise Error, "Test pattern must stay inside #{entry.fetch('name')}: #{pattern}"
            end
            files = Dir.glob(pattern, base: root).select { |file| File.file?(File.join(root, file)) }
            raise Error, "Test pattern matches no files in #{entry.fetch('name')}: #{pattern}" if files.empty?

            files.map { |file| owned_file(file) }
          end.uniq.sort
        end

        def owned_file(file, absolute: false)
          if !file.is_a?(String) || (!absolute && Pathname.new(file).absolute?)
            raise Error, "Expected package-relative file in #{entry.fetch('name')}"
          end
          path = File.realpath(File.expand_path(file, root))
          unless path.start_with?(root + File::SEPARATOR) && File.file?(path) && @repository.owner_of(path) == root &&
              !path.delete_prefix(root + File::SEPARATOR).split("/").include?("node_modules")
            raise Error, "Test file is outside ownership of #{entry.fetch('name')}: #{file}"
          end
          path
        rescue SystemCallError
          raise Error, "Cannot read test file in #{entry.fetch('name')}: #{file}"
        end
      end
    end
  end
end
