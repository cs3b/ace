# frozen_string_literal: true

module Ace
  module TestRunner
    module Molecules
      class PatternResolver
        INTERNAL_PATTERN_LABELS = {
          "feat_tests" => "feat",
          "fast_tests" => "fast"
        }.freeze

        attr_reader :using_catch_all

        def initialize(config)
          @config = config
          @patterns = normalize_keys(config.patterns || {})
          @targets = normalize_keys(config.targets || {})
          @using_catch_all = false
        end

        def resolve_target(target)
          return resolve_named_target("fast") if target.nil?
          return resolve_all_files if target == "all"
          return [target] if target.end_with?(".rb") && File.file?(target)

          # Normalize target to string for consistent lookup
          target_key = target.to_s
          raise_unsupported_target_error(target_key) if %w[e2e all-with-e2e system].include?(target_key)

          if @targets.key?(target_key)
            resolve_named_target(target_key)
          elsif @patterns.key?(target_key)
            expand_pattern(@patterns[target_key])
          elsif looks_like_file_path?(target)
            raise ArgumentError, "File not found: #{target}. " \
              "Make sure you're running from the correct directory or use an absolute path."
          else
            raise ArgumentError, "Unknown target: #{target}. Available targets: #{available_targets.join(", ")}"
          end
        end

        def resolve_multiple_targets(targets)
          targets.flat_map { |target| resolve_target(target) }.uniq
        end

        def resolve_target_sequential(target_name, seen = [], selected = {})
          target_key = target_name.to_s
          if seen.include?(target_key)
            raise ArgumentError, "Cyclic test target definition detected: #{(seen + [target_key]).join(' -> ')}"
          end

          target_members = @targets[target_key]
          return [] unless target_members

          target_members.flat_map do |member|
            member_key = member.to_s

            if @targets.key?(member_key)
              resolve_target_sequential(member_key, seen + [target_key], selected)
            elsif @patterns.key?(member_key)
              files = expand_pattern(@patterns[member_key]).reject { |file| selected.key?(file) }
              files.each { |file| selected[file] = true }
              files.empty? ? [] : [{name: display_name_for(member_key), files: files}]
            else
              files = expand_pattern(inline_pattern(member_key)).reject { |file| selected.key?(file) }
              files.each { |file| selected[file] = true }
              files.empty? ? [] : [{name: "other", files: files}]
            end
          end
        end

        def available_targets
          (@targets.keys + @patterns.keys)
            .map(&:to_s)
            .reject { |name| INTERNAL_PATTERN_LABELS.key?(name) }
            .sort
        end

        def classify_file(file_path)
          @patterns.each do |name, pattern|
            if File.fnmatch?(pattern, file_path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
              return display_name_for(name)
            end
          end
          "other"
        end

        private

        def display_name_for(name)
          INTERNAL_PATTERN_LABELS.fetch(name.to_s, name.to_s)
        end

        def raise_unsupported_target_error(target)
          if target == "e2e"
            raise ArgumentError, "Unsupported target: e2e. Use `ace-test-e2e <package>`."
          end

          raise ArgumentError, "Unsupported target: #{target}"
        end

        def looks_like_file_path?(target)
          target.include?("/") || target.end_with?(".rb")
        end

        def normalize_keys(hash)
          hash.transform_keys(&:to_s)
        end

        def resolve_named_target(target_name, seen = [])
          target_key = target_name.to_s
          if seen.include?(target_key)
            raise ArgumentError, "Cyclic test target definition detected: #{(seen + [target_key]).join(' -> ')}"
          end

          target_members = @targets[target_key]
          return [] unless target_members

          target_members.flat_map do |member|
            member_key = member.to_s

            if @targets.key?(member_key)
              resolve_named_target(member_key, seen + [target_key])
            elsif @patterns.key?(member_key)
              expand_pattern(@patterns[member_key])
            else
              expand_pattern(inline_pattern(member_key))
            end
          end.uniq
        end

        def inline_pattern(member)
          return member if member.end_with?(".rb") && (member.include?("/") || member.match?(/[?*\[{]/))

          raise ArgumentError, "Unknown member in test target: #{member}"
        end

        def expand_pattern(pattern)
          paths = Dir.glob(pattern).select { |f| File.file?(f) }
          if (unsupported = paths.find { |file| !file.end_with?(".rb") })
            raise ArgumentError, "Unsupported Ruby test selector: #{unsupported}"
          end
          paths
        end

        def resolve_all_files
          # Catch-all default selection should not silently widen back into
          # deterministic E2E tests when the configured "all" target excludes them.
          all_test_files = expand_pattern("test/**/*_test.rb")
          catch_all_files = all_test_files - expand_pattern("test/e2e/**/*_test.rb")
          @using_catch_all = false

          # First check if "all" target is defined
          if @targets.key?("all")
            return resolve_named_target("all")
          end

          # If no "all" group, try all defined patterns
          if @patterns && !@patterns.empty?
            pattern_files = []
            @patterns.each_value do |pattern|
              pattern_files.concat(expand_pattern(pattern))
            end
            pattern_files = pattern_files.uniq
            # If patterns miss any files, use the complete scan
            if pattern_files.size < all_test_files.size
              @using_catch_all = true
              return catch_all_files
            end
            return pattern_files
          end

          # No configuration - using catch-all pattern
          @using_catch_all = true
          catch_all_files
        end
      end
    end
  end
end
