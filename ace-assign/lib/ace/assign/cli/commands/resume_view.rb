# frozen_string_literal: true

module Ace
  module Assign
    module CLI
      module Commands
        # A read-only projection of the same scoped snapshot as status. No task,
        # project file, provider or external effect is resolved here.
        class ResumeView
          def initialize(view, target)
            @view = view
            @target = target
            @state = view.scoped_state
          end

          def to_h
            latest = @state.done.reverse.max_by { |step| step.completed_at || Time.at(0) }
            failures = @state.unresolved_failures
            candidate = @view.next_step
            candidate = nil if failures.any? && !candidate&.retry?
            {
              target: @target,
              task_id: @view.scope_root ? nil : @view.assignment.task_id,
              state: @state.assignment_state,
              action: action(failures),
              progress: "#{@state.done.size}/#{@state.size}",
              fork_guide: !!@view.scope_root || @state.steps.any? { |s| s.fork? || s.batch_parent },
              active: @view.active_steps.map { |s| reference(s) },
              next: reference(candidate),
              interrupted: @state.recovery_steps.map { |s| reference(s) },
              unresolved: failures.map { |s| reference(s) },
              latest_report: reference(latest)
            }.compact
          end

          def to_s
            data = to_h
            lines = ["Assignment: #{@target} | #{data[:state]} | #{data[:progress]} | #{data[:action]}"]
            lines << "Primary task: #{data[:task_id]} (confirm step and access before ace-task plan REF --preview)" if data[:task_id]
            lines << "Fork or scoped work: consult wfi://assign/drive-forks" if data[:fork_guide]
            %i[interrupted unresolved active next latest_report].each do |key|
              rows = data[key].is_a?(Array) ? data[key] : [data[key]].compact
              rows.each do |row|
                label = "#{key}: #{row[:number]} #{row[:name]}"
                label += " (retry of #{row[:retry_of]})" if row[:retry_of]
                %i[context skill workflow batch_parent].each { |field| label += " #{field}=#{row[field]}" if row[field] }
                label += " [report]" if row[:report]
                lines << label
              end
            end
            if data[:action] == :blocked_by_assignment_recovery
              lines << "Stop and notify the assignment owner. Keep this scope until recovery is confirmed."
              return lines.join("\n")
            end
            lines << "Read failure reasons: ace-assign status --mode full --assignment TARGET" if data[:unresolved].any?
            lines << "Read one report: ace-assign step NUMBER --report --assignment TARGET"
            lines << "Verify ownership, revision and actual effects before reuse. Never replay an uncertain action."
            lines.join("\n")
          end

          private

          def action(failures)
            if @view.scope_root && @view.state.recovery_steps.any? { |s| !@state.in_subtree?(@view.scope_root, s.number) }
              return :blocked_by_assignment_recovery
            end
            return :verify_interruption if @state.recovery_steps.any?
            return :inspect_failure if failures.any?
            return :verify_active if @view.active_steps.any?
            return :inspect_next if @view.next_step
            return :verify_completion if @state.assignment_state == :completed

            :inspect_queue
          end

          def reference(step)
            return unless step

            {number: step.number, name: step.name, status: step.status, retry_of: step.retry_of,
             context: step.context, skill: step.skill, workflow: step.workflow, batch_parent: step.batch_parent,
             report: !step.report.nil?, completed_at: step.completed_at&.iso8601}.compact
          end
        end
      end
    end
  end
end
