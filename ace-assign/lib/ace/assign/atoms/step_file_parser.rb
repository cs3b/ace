# frozen_string_literal: true

require "yaml"
require "digest"

module Ace
  module Assign
    module Atoms
      # Pure functions for parsing step markdown files.
      #
      # Step files have frontmatter + body structure:
      # ---
      # name: step-name
      # status: pending
      # ---
      # # Instructions
      # ...
      module StepFileParser
        FRONTMATTER_REGEX = /\A---\s*\n(.*?)\n---\s*\n/m

        # Parse step file content into structured data
        #
        # @param content [String] File content with frontmatter + body
        # @return [Hash] Parsed data with :frontmatter and :body keys
        def self.parse(content)
          content = content.dup.force_encoding(Encoding::UTF_8)
          raise ArgumentError, "invalid UTF-8" unless content.valid_encoding?

          match = content.match(FRONTMATTER_REGEX)

          if match
            frontmatter_yaml = match[1]
            body = content[match.end(0)..]

            frontmatter = YAML.safe_load(frontmatter_yaml, permitted_classes: [Time, Date]) || {}
            raise ArgumentError, "invalid frontmatter" unless frontmatter.is_a?(Hash)

            {frontmatter: frontmatter, body: body.strip}
          else
            {frontmatter: {}, body: content.strip}
          end
        end

        # Bind an interrupted report to the exact input, including its
        # assignment, attempt, instructions and any retry link.
        def self.attempt_digest(file_path, content)
          assignment = File.basename(File.dirname(File.dirname(file_path)))
          Digest::SHA256.hexdigest([assignment, File.basename(file_path), content].join("\0"))
        end

        def self.parse_report(file_path, step_content, report_content)
          step = parse(step_content).fetch(:frontmatter)
          info = parse_filename(File.basename(file_path))
          report = parse(report_content)
          metadata = report.fetch(:frontmatter)
          timestamp = parse_time(metadata["completed_at"])
          number = info.fetch(:number)
          # A renumber can occur before and again after publication. Only
          # byte-matched reports can span more than one recorded rename.
          matching_number = metadata["step"] == number ||
            (step["renumbered_from"] && (metadata["step"] == step["renumbered_from"] || step.key?("report_sha256")))
          unless matching_number && metadata["name"] == info[:name] &&
              generate_filename(number, step["name"]) == File.basename(file_path) &&
              timestamp && !report[:body].empty?
            raise ArgumentError, "missing or mismatched completion evidence"
          end

          if step["status"] == "done"
            # Older reports used a separate clock read immediately before
            # stamping the step. Only those reports can span a one-second tick.
            completed = parse_time(step["completed_at"])
            unless completed == timestamp || (!metadata.key?("attempt_sha256") && completed == timestamp + 1)
              raise ArgumentError, "completion time mismatch"
            end
            # A report includes its assignment-bound attempt. Keep the entire
            # byte sequence paired with the done step through renumbering.
            if metadata.key?("attempt_sha256") || step.key?("report_sha256")
              unless step["report_sha256"] == Digest::SHA256.hexdigest(report_content)
                raise ArgumentError, "report does not match the completed attempt"
              end
            end
          elsif !%w[active pending].include?(step["status"]) ||
              metadata["attempt_sha256"] != attempt_digest(file_path, step_content)
            raise ArgumentError, "report belongs to a different attempt"
          end
          report
        end

        # Extract specific fields from parsed content
        #
        # @param parsed [Hash] Result from parse()
        # @return [Hash] Extracted fields
        def self.extract_fields(parsed)
          fm = parsed[:frontmatter]
          body = parsed[:body]

          raise ArgumentError, "invalid status" if fm["status"] && !fm["status"].is_a?(String)

          context = fm["context"]
          validate_context!(context)

          {
            name: fm["name"],
            status: (fm["status"] || "pending").to_sym,
            source: normalize_source(fm["source"], fm["workflow"], fm["skill"]),
            skill: fm["skill"],
            workflow: fm["workflow"],
            context: context, # "fork" triggers Task tool execution
            batch_parent: parse_boolean(fm["batch_parent"]),
            parallel: parse_boolean(fm["parallel"]),
            max_parallel: parse_positive_integer(fm["max_parallel"]),
            fork_retry_limit: parse_non_negative_integer(fm["fork_retry_limit"]),
            fork_options: parse_hash(fm["fork"]),
            started_at: parse_time(fm["started_at"]),
            completed_at: parse_time(fm["completed_at"]),
            fork_launch_pid: parse_integer(fm["fork_launch_pid"]),
            fork_tracked_pids: parse_integer_array(fm["fork_tracked_pids"]),
            fork_pid_updated_at: parse_time(fm["fork_pid_updated_at"]),
            fork_pid_file: fm["fork_pid_file"],
            error: fm["error"],
            stall_reason: fm["stall_reason"],
            added_by: fm["added_by"],
            parent: fm["parent"],
            instructions: body.strip,
            report: nil # Reports are loaded separately from reports/ dir
          }
        end

        # Extract instructions section from body
        # Body is now just instructions (report is in separate file)
        #
        # @param body [String] File body after frontmatter
        # @return [String] Instructions content
        def self.extract_instructions(body)
          body.strip
        end

        # Parse filename to extract number, name, and parent.
        #
        # @param filename [String] Filename like "010-init-project.st.md" or "010-init-project.r.md"
        # @return [Hash] Extracted number, name, and parent (if nested)
        def self.parse_filename(filename)
          # Remove .st.md or .r.md extension
          base = filename.sub(/\.(st|r)\.md$/, "")

          # Match number pattern (with optional dot-separated parts) and name
          match = base.match(/^([\d.]+)-(.+)$/)

          if match
            number = match[1]
            name = match[2]
            parent = extract_parent_from_number(number)
            {number: number, name: name, parent: parent}
          else
            {number: nil, name: base, parent: nil}
          end
        end

        # Extract parent number from a hierarchical step number.
        #
        # @param number [String] Step number (e.g., "010.01")
        # @return [String, nil] Parent number or nil for top-level
        def self.extract_parent_from_number(number)
          return nil if number.nil?

          parts = number.split(".")
          return nil if parts.length <= 1

          parts[0..-2].join(".")
        end

        # Generate step filename from number and name
        #
        # @param number [String] Step number
        # @param name [String] Step name
        # @return [String] Step filename with .st.md extension
        def self.generate_filename(number, name)
          # Sanitize name for filename
          safe_name = name.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/^-|-$/, "")
          "#{number}-#{safe_name}.st.md"
        end

        # Generate report filename from number and name
        #
        # @param number [String] Step number
        # @param name [String] Step name
        # @return [String] Report filename with .r.md extension
        def self.generate_report_filename(number, name)
          # Sanitize name for filename
          safe_name = name.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/^-|-$/, "")
          "#{number}-#{safe_name}.r.md"
        end

        private

        def self.validate_context!(context)
          return if context.nil?

          valid_contexts = Ace::Assign::Models::Step::VALID_CONTEXTS
          return if valid_contexts.include?(context)

          raise ArgumentError, "Invalid context '#{context}'. Valid values: #{valid_contexts.join(", ")}"
        end
        private_class_method :validate_context!

        def self.parse_time(value)
          return nil if value.nil?
          return value if value.is_a?(Time)

          Time.parse(value.to_s)
        rescue ArgumentError
          nil
        end
        private_class_method :parse_time

        def self.parse_integer(value)
          return nil if value.nil?

          Integer(value)
        rescue ArgumentError, TypeError
          nil
        end
        private_class_method :parse_integer

        def self.parse_integer_array(value)
          return [] if value.nil?

          Array(value).map { |v| parse_integer(v) }.compact.uniq.sort
        end
        private_class_method :parse_integer_array

        def self.parse_hash(value)
          return nil unless value.is_a?(Hash)

          normalized = value.each_with_object({}) do |(key, val), memo|
            memo[key.to_s] = val
          end
          normalized.empty? ? nil : normalized
        end
        private_class_method :parse_hash

        def self.parse_boolean(value)
          return nil if value.nil?
          return value if value == true || value == false

          normalized = value.to_s.strip.downcase
          return true if %w[true yes 1].include?(normalized)
          return false if %w[false no 0].include?(normalized)

          nil
        end
        private_class_method :parse_boolean

        def self.parse_positive_integer(value)
          parsed = parse_integer(value)
          return nil if parsed.nil? || parsed <= 0

          parsed
        end
        private_class_method :parse_positive_integer

        def self.parse_non_negative_integer(value)
          parsed = parse_integer(value)
          return nil if parsed.nil? || parsed.negative?

          parsed
        end
        private_class_method :parse_non_negative_integer

        def self.normalize_source(source, workflow, skill)
          source_ref = source.to_s.strip
          return source_ref unless source_ref.empty?

          workflow_ref = workflow.to_s.strip
          return workflow_ref unless workflow_ref.empty?

          skill_ref = skill.to_s.strip
          return nil if skill_ref.empty?

          "skill://#{skill_ref}"
        end
        private_class_method :normalize_source
      end
    end
  end
end
