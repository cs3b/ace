# frozen_string_literal: true

module Ace
  module Overseer
    module Atoms
      # Pure handoff gate for the overseer queue (L6.4): the SAME task
      # worktree may be handed to the next role in the prepared
      # role sequence only when the previous leg's assignment finished
      # successfully (ace-assign state "completed" — the existing state
      # model; no new status semantics) and no executor still holds the
      # worktree (the coworker ActiveExecutorRule verdict). A leg that
      # failed, is still in flight, or has an unreadable/unknown state is
      # never a finished predecessor: unknown state is not a free
      # resource and never permits starting (let alone overwriting) the
      # next executor. One managed exception keeps an honestly-failed leg
      # re-enterable: when its blocker was resolved and the owner recorded
      # a pending linked retry on the SAME assignment, the leg is selected
      # as an explicit recovery (verdict flag `recovery`) routed through
      # the launcher's recovery mode — same assignment, same binding,
      # failed history preserved.
      module HandoffReadiness
        COMPLETED_STATE = "completed"
        # A next leg may START from these states: "paused" is an
        # untouched pending queue (fresh leg), "empty" has no steps yet.
        STARTABLE_STATES = %w[paused empty].freeze
        # A failed leg is not startable — but an honestly-failed leg whose
        # blocker was resolved carries a pending linked retry (recorded by
        # `ace-assign retry` on the SAME assignment). The probe marks that
        # assignment recovery-eligible; selecting it is an explicit
        # managed recovery, never an aggregate reinterpretation: the
        # failed history stays failed and no new assignment is created.
        RECOVERY_STATE = "failed"

        # @param legs [Array<Hash>] ordered role-sequence legs, each
        #   {"role" => String|nil, "assignment" => String,
        #    "state" => String, "recovery" => Boolean} (state "" = not
        #    present in the assignment inventory = unknown)
        # @param active_executor [Hash] ActiveExecutorRule verdict
        #   ({active: bool, evidence: {...}|nil})
        # @return [Hash] {status: :ready, next: leg, recovery: Boolean} |
        #   {status: :sequence_complete} |
        #   {status: :refused, reasons: [String]}
        def self.evaluate(legs:, active_executor: {active: false})
          return {status: :refused, reasons: ["no role-sequence assignments for this task in the worktree"]} if legs.empty?

          incomplete = legs.reject { |leg| leg["state"] == COMPLETED_STATE }
          return {status: :sequence_complete} if incomplete.empty?

          # next_leg is the FIRST non-completed leg, so every leg before
          # it is completed by construction; the remaining gates are the
          # next leg's own state and start config.
          next_leg = incomplete.first
          recovery = recovery_eligible?(next_leg)

          if active_executor[:active]
            evidence = active_executor[:evidence] || {}
            # The coarse commission gate must not shadow an explicit
            # recovery selection: when the only active evidence is the
            # recovery-eligible leg itself (failed state + owner-recorded
            # pending linked retry), its executor has already ended and
            # the launcher's own receipt guards (retired / absent /
            # running) govern the replacement launch. A live executor —
            # or evidence on any other assignment — still refuses.
            holds_recovery_leg = recovery && evidence["assignment"].to_s == next_leg["assignment"].to_s
            unless holds_recovery_leg
              return {status: :refused, reasons: [
                "an executor still holds the worktree: assignment #{evidence["assignment"] || "unknown"} " \
                  "(state #{evidence["state"] || "unknown"}, source #{evidence["source"] || "config"})"
              ]}
            end
          end

          reason = next_leg_reason(next_leg, recovery: recovery)
          return {status: :refused, reasons: [reason]} if reason

          {status: :ready, next: next_leg, recovery: recovery}
        end

        # Private class-method section (kept inline for atom simplicity).

        # An explicit managed-recovery selection: the leg's assignment is
        # in the failed state AND the assignment owner recorded a pending
        # linked retry (probe-carried recovery eligibility). Anything else
        # — notably a failed leg without that recorded retry — stays
        # refused.
        def self.recovery_eligible?(leg)
          leg.is_a?(Hash) && leg["state"] == RECOVERY_STATE && leg["recovery"] == true
        end

        def self.next_leg_reason(leg, recovery: false)
          state = leg["state"]
          unless STARTABLE_STATES.include?(state) || recovery
            return "next leg #{leg["role"] || "?"} (assignment #{leg["assignment"]}) state " \
              "#{state.empty? ? "unknown" : state} - not startable; investigate or resume, " \
              "never start a second executor"
          end
          # Fail closed on an empty/blank role exactly like a missing
          # one, and require the probed start-config path.
          return nil if leg["role"].to_s.strip != "" && leg["start_config"]

          "assignment #{leg["assignment"]} has no usable start config " \
            "(.ace-local/coworker/prepare/<role>.yml); re-run ace-coworker prepare (idempotent)"
        end
        private_class_method :next_leg_reason, :recovery_eligible?
      end
    end
  end
end
