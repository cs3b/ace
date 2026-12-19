# frozen_string_literal: true

require "ace/llm"

module Ace
  module Assign
    module Molecules
      # ForkPolicy applies the versioned project model policy (`llm.policy`,
      # owned and enforced by ace-llm ModelPolicy) to fork execution before
      # any session starts: the forked driver must run on the policy model
      # (no other provider or model, no fallback), and under inline planning
      # a planner subtree is the forbidden external planner. Without a
      # declared policy nothing is enforced.
      class ForkPolicy
        PLANNER_SKILL = "as-task-plan".freeze
        PLANNER_WORKFLOW = "wfi://task/plan".freeze
        PLANNER_STEP_NAME = "plan-task".freeze
        PREFIX = "ace-assign fork-run refused: ".freeze

        class << self
          # @param provider [String] the resolved fork provider selector
          # @raise [Ace::Assign::Error] when the selector is not the policy model
          def refuse_non_policy_provider!(provider)
            policy = Ace::LLM::Molecules::ModelPolicy.load
            policy&.verify_selector!(provider)
            nil
          rescue Ace::LLM::PolicyViolation => e
            raise Error, "#{PREFIX}#{e.message}"
          end

          # @param steps [Array<Models::Step>] the steps of the subtree about to be forked
          # @param fork_root [String] subtree root number, for the message
          # @raise [Ace::Assign::Error] when inline planning is required and the subtree plans
          def refuse_planner_subtree!(steps, fork_root)
            policy = Ace::LLM::Molecules::ModelPolicy.load
            return nil unless policy&.policy&.inline_planning?

            planners = Array(steps).select { |step| planner_step?(step) }
            return nil if planners.empty?

            raise Error, "#{PREFIX}#{policy.refusal("declares llm.policy.planning: inline — " \
              "same-agent planning; no external planner, no planner subprocess. " \
              "Forked subtree #{fork_root} contains planner step(s) " \
              "#{planners.map { |step| "#{step.number} #{step.name}" }.join(', ')}. " \
              "Plan inline in the driving session.").message}"
          end

          # A planner step is one that runs the packaged planning skill or
          # workflow (as-task-plan / wfi://task/plan), whatever named it.
          def planner_step?(step)
            step.skill.to_s == PLANNER_SKILL ||
              step.workflow.to_s == PLANNER_WORKFLOW ||
              step.source.to_s.include?(PLANNER_WORKFLOW) ||
              step.source.to_s == "skill://#{PLANNER_SKILL}" ||
              step.name.to_s == PLANNER_STEP_NAME
          end
        end
      end
    end
  end
end
