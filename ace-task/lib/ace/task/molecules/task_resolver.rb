# frozen_string_literal: true

require "ace/support/items"

module Ace
  module Task
    module Molecules
      # Wraps ShortcutResolver for task-format IDs (9-char formatted IDs like "8pp.t.q7w").
      #
      # Normalizes various reference forms before resolving:
      #   "8pp.t.q7w"    → full ID lookup (9 chars)
      #   "t.q7w"        → strip marker, suffix lookup "q7w"
      #   "q7w"          → bare suffix lookup
      #   "8pp.t.q7w.a"  → subtask lookup (11 chars: parent + ".{char}")
      class TaskResolver
        # Task formatted IDs are 9 chars: "8pp.t.q7w"
        FULL_ID_LENGTH = 9

        # Short reference pattern: "t.q7w" → extract suffix "q7w"
        SHORT_REF_PATTERN = /^[a-z]\.([0-9a-z]{3})$/

        # Subtask reference pattern: "8pp.t.q7w.a" or nested "8pp.t.q7w.0.a"
        # (parent ID + one or more dot-separated subtask chars)
        SUBTASK_REF_PATTERN = /^([0-9a-z]{3}\.[a-z]\.[0-9a-z]{3}(?:\.[a-z0-9])*)\.([a-z0-9])$/

        # Short subtask reference: "q7w.a" or "t.q7w.a" (suffix + subtask char)
        SHORT_SUBTASK_REF_PATTERN = /^(?:[a-z]\.)?([0-9a-z]{3})\.([a-z0-9])$/

        # @param scan_results [Array<ScanResult>] Scan results to resolve against
        def initialize(scan_results)
          @resolver = Ace::Support::Items::Molecules::ShortcutResolver.new(
            scan_results,
            full_id_length: FULL_ID_LENGTH
          )
        end

        # Resolve a task reference to a ScanResult.
        # Handles full IDs, shortcuts, and subtask references.
        #
        # @param ref [String] Task reference (full ID, short, suffix, or subtask)
        # @param on_ambiguity [Proc, nil] Called with array of matches on ambiguity
        # @return [ScanResult, nil]
        def resolve(ref, on_ambiguity: nil)
          return nil if ref.nil? || ref.empty?

          cleaned = ref.strip.downcase

          if cleaned.match?(SUBTASK_REF_PATTERN)
            parts = cleaned.split(".")
            parent = resolve_primary(parts.take(3).join("."), on_ambiguity)
            parts.drop(3).each do |char|
              return nil unless parent

              parent = resolve_subtask(parent, char, on_ambiguity)
            end
            return parent
          end

          if (short_sub = cleaned.match(SHORT_SUBTASK_REF_PATTERN))
            parent = resolve_primary(short_sub[1], on_ambiguity)
            return parent && resolve_subtask(parent, short_sub[2], on_ambiguity)
          end

          resolve_primary(normalize_ref(cleaned), on_ambiguity)
        end

        private

        def resolve_primary(ref, on_ambiguity)
          if on_ambiguity && ref.length == FULL_ID_LENGTH
            matches = @resolver.all_matches(ref)
            on_ambiguity.call(matches) if matches.size > 1
            return matches.first
          end

          @resolver.resolve(ref, on_ambiguity: on_ambiguity)
        end

        def normalize_ref(ref)
          # Check for short ref pattern: "t.q7w" → "q7w"
          if (match = ref.match(SHORT_REF_PATTERN))
            match[1]
          else
            ref
          end
        end

        def resolve_subtask(parent_result, subtask_char, on_ambiguity)
          subtask_id = "#{parent_result.id}.#{subtask_char}"

          matches = Dir.entries(parent_result.dir_path).sort.filter_map do |entry|
            next if entry.start_with?(".")

            full_path = File.join(parent_result.dir_path, entry)
            next unless File.directory?(full_path)

            # Short format: "0-slug" or "a-slug"
            short_match = entry.match(/^([a-z0-9])-(.+)$/)
            next unless short_match
            next unless short_match[1] == subtask_char

            slug = short_match[2]

            spec_files = Dir.glob(File.join(full_path, "*.s.md"))
            next if spec_files.empty?

            Ace::Support::Items::Models::ScanResult.new(
              id: subtask_id,
              slug: slug,
              folder_name: entry,
              dir_path: full_path,
              file_path: spec_files.first,
              special_folder: parent_result.special_folder
            )
          end

          on_ambiguity.call(matches) if on_ambiguity && matches.size > 1
          matches.first
        end
      end
    end
  end
end
