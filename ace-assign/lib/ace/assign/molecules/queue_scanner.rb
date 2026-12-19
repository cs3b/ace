# frozen_string_literal: true

require "set"

module Ace
  module Assign
    module Molecules
      # Scans and builds queue state from step files.
      #
      # Reconstructs queue by scanning steps/*.md files, sorting them,
      # and parsing each file to build the complete queue state.
      class QueueScanner
        # Scan a steps directory and build queue state
        #
        # @param steps_dir [String] Path to steps directory
        # @param assignment [Models::Assignment] Assignment metadata
        # @return [Models::QueueState] Queue state
        def scan(steps_dir, assignment:)
          return Models::QueueState.new(steps: [], assignment: assignment) unless File.directory?(steps_dir)

          reports_dir = File.join(File.dirname(steps_dir), "reports")
          steps = Dir.children(steps_dir).select { |name| name.end_with?(".st.md") }
          reports = File.directory?(reports_dir) ? Dir.children(reports_dir).select { |name| name.end_with?(".r.md") } : []
          scan_files(steps_dir, assignment, steps, reports) do |filename|
            directory = filename.end_with?(".r.md") ? reports_dir : steps_dir
            File.open(File.join(directory, filename), File::RDONLY | File::NOFOLLOW, &:read)
          end
        rescue SystemCallError => e
          raise StepErrors::InvalidState, "Unable to inspect queue: #{e.message}"
        end

        # Get current step from queue
        #
        # @param steps_dir [String] Path to steps directory
        # @param assignment [Models::Assignment] Assignment metadata
        # @return [Models::Step, nil] Current in-progress step
        def current(steps_dir, assignment:)
          state = scan(steps_dir, assignment: assignment)
          state.current
        end

        # Get all step numbers in the queue
        #
        # @param steps_dir [String] Path to steps directory
        # @return [Array<String>] Step numbers
        def step_numbers(steps_dir)
          return [] unless File.directory?(steps_dir)

          files = Dir.glob(File.join(steps_dir, "*.st.md"))
          files.map do |file|
            parsed = Atoms::StepFileParser.parse_filename(File.basename(file))
            parsed[:number]
          end.compact
        end

        # Source-authenticated callers retain exact step/report bytes through
        # validation and parsing. No pathname reopen chooses executable work.
        def scan_captured(steps:, assignment:, reports:)
          scan_files(assignment.steps_dir, assignment, steps.keys, reports.keys) do |filename|
            (filename.end_with?(".r.md") ? reports : steps).fetch(filename)
          end
        end

        private

        def scan_files(steps_dir, assignment, steps, reports)
          unmatched = reports.to_set
          numbers = Set.new
          parsed = Atoms::StepSorter.sort(steps).map do |filename|
            path = File.join(steps_dir, filename)
            info = Atoms::StepFileParser.parse_filename(filename)
            number = info[:number]
            unless number
              # Keep operator scratch files visible, but never execute them.
              scratch = parse_step_content(path, yield(filename), nil)
              raise ArgumentError, "missing step number" unless scratch.status == :pending

              next scratch
            end
            raise ArgumentError, "ambiguous step number" unless numbers.add?(number.sub(/^0+/, ""))

            report_name = Atoms::StepFileParser.generate_report_filename(number, info[:name])
            content = yield filename
            report = yield report_name if unmatched.delete?(report_name)
            parse_step_content(path, content, report)
          rescue ArgumentError, Psych::Exception, SystemCallError, TypeError => e
            raise StepErrors::InvalidState, "Cannot verify #{filename}: #{e.message}. Inspect step and report before resuming."
          end
          unless unmatched.empty?
            raise StepErrors::InvalidState, "Unmatched report #{unmatched.first}. Check renamed or renumbered steps before resuming."
          end

          validate_retry_links!(parsed)
          Models::QueueState.new(steps: parsed, assignment: assignment)
        end

        # A retry has one failed sibling as its predecessor. Older queues
        # place it after the last done step, sometimes before its predecessor.
        def validate_retry_links!(steps)
          failed = steps.select { |step| step.status == :failed }.to_h { |step| [step.number, step] }
          successors = {}
          steps.each do |step|
            next unless step.retry?

            original = failed[step.retry_of]
            unless step.number && original && !successors.key?(original.number) &&
                Atoms::StepNumbering.parent_of(step.number) == Atoms::StepNumbering.parent_of(original.number)
              raise StepErrors::InvalidState,
                "Cannot verify retry #{step.number} of #{step.retry_of}. Inspect the failed step and its attempts."
            end
            successors[original.number] = step.number
          end

          # Only cycles remain after consuming all chains rooted at a failure.
          failed.each_value do |step|
            next if step.retry?

            number = step.number
            number = successors.delete(number) while successors.key?(number)
          end
          return if successors.empty?

          raise StepErrors::InvalidState, "Cyclic retry links at #{successors.keys.join(', ')}. Inspect the failed steps."
        end

        def parse_step_content(file_path, content, report_content)
          parsed = Atoms::StepFileParser.parse(content)
          raise ArgumentError, "missing step status" unless parsed[:frontmatter]["status"]

          fields = Atoms::StepFileParser.extract_fields(parsed)
          filename_info = Atoms::StepFileParser.parse_filename(File.basename(file_path))
          if report_content
            report = Atoms::StepFileParser.parse_report(file_path, content, report_content).fetch(:body)
          elsif fields[:status] == :done
            raise ArgumentError, "missing completion report"
          end

          Models::Step.new(
            number: filename_info[:number],
            name: fields[:name] || filename_info[:name],
            status: fields[:status],
            instructions: fields[:instructions],
            report: report,
            error: fields[:error],
            started_at: fields[:started_at],
            completed_at: fields[:completed_at],
            fork_launch_pid: fields[:fork_launch_pid],
            fork_tracked_pids: fields[:fork_tracked_pids],
            fork_pid_updated_at: fields[:fork_pid_updated_at],
            fork_pid_file: fields[:fork_pid_file],
            added_by: fields[:added_by],
            parent: fields[:parent],
            source: fields[:source],
            skill: fields[:skill],
            workflow: fields[:workflow],
            context: fields[:context],
            batch_parent: fields[:batch_parent],
            parallel: fields[:parallel],
            max_parallel: fields[:max_parallel],
            fork_retry_limit: fields[:fork_retry_limit],
            fork_options: fields[:fork_options],
            stall_reason: fields[:stall_reason],
            file_path: file_path
          )
        end
      end
    end
  end
end
