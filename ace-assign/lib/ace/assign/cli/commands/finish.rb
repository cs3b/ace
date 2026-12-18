# frozen_string_literal: true

module Ace
  module Assign
    module CLI
      module Commands
        # Complete active step with report content
        class Finish < Ace::Support::Cli::Command
          include Ace::Support::Cli::Base
          include AssignmentTarget

          desc "Complete active step with report content"

          argument :step, required: false, desc: "Step number to finish"
          option :message, aliases: ["-m"], desc: "Report content: string, file path, or pipe stdin"
          option :assignment, desc: "Target specific assignment ID"
          option :quiet, aliases: ["-q"], type: :boolean, default: false, desc: "Suppress non-essential output"
          option :debug, aliases: ["-d"], type: :boolean, default: false, desc: "Show debug output"

          def call(step: nil, **options)
            target = resolve_assignment_target(options)
            executor = build_executor_for_target(target)
            report_content = resolve_report_content(options)
            result = executor.finish_step(
              report_content: report_content,
              step_number: step,
              pinned: !target.assignment_id.nil?,
              fork_root: target.scope
            )

            return if options[:quiet]

            completed = result[:completed]
            puts "Step #{completed.number} (#{completed.name}) completed"

            assignment = result[:assignment]
            report_filename = Atoms::StepFileParser.generate_report_filename(completed.number, completed.name)
            report_path = File.join(assignment.reports_dir, report_filename)
            puts "Report saved to: #{report_path}"

            scoped_state = if target.scope && !target.scope.to_s.strip.empty?
              Ace::Assign::Models::QueueState.new(
                steps: result[:state].subtree_steps(target.scope.strip),
                assignment: assignment
              )
            else
              result[:state]
            end

            active_steps = scoped_state.active_steps
            if active_steps.any?
              focused = scoped_state.current
              puts "Active steps remaining: #{active_steps.map { |step| "#{step.number} #{step.name}" }.join(', ')}"
              puts "Next: ace-assign step#{step_target_suffix(focused.number, options[:assignment])}" if focused
            elsif (next_step = next_pending_step(result[:state], scoped_state, target.scope))
              puts "No active step selected."
              puts "Next pending step: #{next_step.number} - #{next_step.name}"
            else
              fork_root = target.scope&.strip
              if scoped_state.unresolved_failures.any?
                puts "Unresolved failures: #{scoped_state.unresolved_failures.map(&:number).join(', ')}"
              elsif fork_root && result[:state].subtree_complete?(fork_root)
                puts "Fork subtree #{fork_root} completed."
              elsif result[:state].assignment_state == :completed
                puts scoped_state.failed.any? ? "Assignment completed after verified retry." : "Assignment completed! All steps done."
              else
                puts "No active step selected."
              end
            end
          end

          private

          def resolve_report_content(options)
            message = options[:message]&.strip
            return File.read(message) if message && !message.empty? && File.exist?(message)
            return message if message && !message.empty?

            content = read_stdin_if_piped

            raise Error, "Missing report input: provide --message <string|file> or pipe stdin." if content.nil? || content.strip.empty?

            content
          end

          def read_stdin_if_piped
            stdin = $stdin
            return nil unless stdin.respond_to?(:tty?) && !stdin.tty?

            stdin.read
          rescue IOError, Errno::EBADF
            nil
          end

          def step_target_suffix(step_number, assignment_target)
            return " #{step_number}" if assignment_target.nil? || assignment_target.to_s.strip.empty?

            %( #{step_number} --assignment "#{assignment_target}")
          end

          def next_pending_step(state, scoped_state, scope_root)
            scope_ref = scope_root.to_s.strip
            return scoped_state.next_workable if scope_ref.empty?

            state.next_workable_in_subtree(scope_ref)
          end
        end
      end
    end
  end
end
