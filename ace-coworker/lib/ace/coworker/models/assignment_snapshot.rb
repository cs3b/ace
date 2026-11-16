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

        # Deterministic completion verdict: complete only when the assignment
        # state is completed, the plan is non-empty, and every step is done —
        # or its recorded failure was recovered by a done linked retry (the
        # failed row itself stays failed for history). Empty plans, pending
        # or active steps, and failures without a done linked retry are not
        # complete.
        def completion_verdict
          return :incomplete if state != "completed" || steps.empty?
          return :complete if steps.all? { |s| s.done? || recovered_numbers.include?(s.number) }

          :incomplete
        end

        def incomplete_reasons
          reasons = []
          reasons << "assignment state is '#{state}' (not completed)" if state != "completed"
          reasons << "assignment plan is empty" if steps.empty?
          unrecovered = steps.count { |s| s.status == "failed" && !recovered_numbers.include?(s.number) }
          reasons << "#{unrecovered} failed step(s)" if unrecovered.positive?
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

        # Numbers of failed steps that have a done linked retry in this
        # snapshot (the owner's own recovered-success linkage).
        def recovered_numbers
          steps.select { |s| s.done? && s.retry_of }.map(&:retry_of)
        end
      end
    end
  end
end
