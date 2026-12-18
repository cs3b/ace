# frozen_string_literal: true

module Ace
  module Coworker
    module Models
      # Pure view of `ace-assign status --format json` for one assignment.
      class AssignmentSnapshot
        Step = Struct.new(:number, :name, :status, :added_by, keyword_init: true) do
          def done?
            status == "done"
          end

          # Linked-retry provenance from the assignment owner
          # (added_by "retry_of:NNN"); nil for ordinary steps.
          def retry_of
            added_by.to_s.sub(/\Aretry_of:/, "") if added_by.to_s.start_with?("retry_of:")
          end
        end

        attr_reader :id, :name, :state, :steps, :progress, :recovery

        def initialize(id:, name:, state:, steps:, progress:, recovery: false)
          @id = id.freeze
          @name = name.freeze
          @state = state.freeze
          @steps = steps.map { |s| Step.new(number: s[:number], name: s[:name], status: s[:status], added_by: s[:added_by]) }.freeze
          @progress = progress.freeze
          @recovery = recovery == true
        end

        def self.from_status_json(payload)
          assignment = payload["assignment"] || {}
          steps = (payload["steps"] || []).map do |s|
            {number: s["number"], name: s["name"], status: s["status"], added_by: s["added_by"]}
          end
          new(
            id: assignment["id"].to_s,
            name: assignment["name"].to_s,
            state: assignment["state"].to_s,
            steps: steps,
            progress: payload["progress"].to_s,
            recovery: assignment["recovery"] == true
          )
        end

        # Managed-recovery eligibility as reported by ace-assign: the
        # assignment is in the failed state and the owner recorded a
        # pending linked retry of a failed step. The overseer uses this
        # for explicit recovery selection; it never reinterprets the
        # aggregate state itself.
        def recovery?
          recovery
        end

        # Only the assignment owner can declare completion. Verify that
        # each failed row belongs to a retry chain ending in a done step.
        def completion_verdict
          return :incomplete if state != "completed" || steps.empty?
          return :incomplete unless steps.all? { |s| s.done? || s.status == "failed" }

          unresolved_failure_count == 0 ? :complete : :incomplete
        end

        def incomplete_reasons
          reasons = []
          reasons << "assignment state is '#{state}' (not completed)" if state != "completed"
          reasons << "assignment plan is empty" if steps.empty?
          unrecovered = unresolved_failure_count
          if unrecovered.nil?
            reasons << "invalid retry chain"
          elsif unrecovered.positive?
            reasons << "#{unrecovered} failed step(s)"
          end
          pending = steps.count { |s| s.status == "pending" }
          active = steps.count { |s| s.status == "active" }
          reasons << "#{pending} pending step(s)" if pending.positive?
          reasons << "#{active} active step(s)" if active.positive?
          reasons
        end

        def to_h
          {"id" => id, "name" => name, "state" => state, "progress" => progress,
           "recovery" => recovery,
           "steps" => steps.map { |s| {"number" => s.number, "name" => s.name, "status" => s.status, "added_by" => s.added_by} },
           "complete" => completion_verdict == :complete}
        end

        private

        # Consume each failed predecessor at most once. A missing entry
        # means the reference is absent, cyclic or claimed by two retries.
        def unresolved_failure_count
          attempts = steps.to_h { |step| [step.number.to_s, step] }
          return nil if attempts.size != steps.size || attempts.key?("")

          steps.each do |step|
            next unless step.done?

            while (number = step.retry_of)
              step = attempts.delete(number)
              return nil unless step&.status == "failed"
            end
          end
          attempts.values.count { |step| step.status == "failed" }
        end
      end
    end
  end
end
