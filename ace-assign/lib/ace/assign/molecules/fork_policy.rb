# frozen_string_literal: true

require "ace/llm"
require "yaml"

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
          def refuse_non_policy_provider!(provider, cli_args: nil)
            policy = Ace::LLM::Molecules::ModelPolicy.load
            policy&.verify_selector!(provider)
            policy&.verify_cli_args!(cli_args)
            nil
          rescue Ace::LLM::PolicyViolation => e
            raise Error, "#{PREFIX}#{e.message}"
          end

          # A direct fork-session has no trusted snapshot from fork-run.
          # Resolve the assignment from the project, never from --cache-dir.
          def verify_assignment!(assignment_id, fork_root, cache_dir)
            policy = Ace::LLM::Molecules::ModelPolicy.load
            return unless policy&.policy&.inline_planning?

            refusal = "#{PREFIX}cannot verify assignment and fork root under inline planning"
            raise Error, refusal unless /\A[a-zA-Z0-9_-]+\z/.match?(assignment_id.to_s)

            base = Ace::Assign.cache_dir
            expected = File.expand_path(assignment_id, base)
            raise Error, refusal if (cache_dir && File.expand_path(cache_dir) != expected) || File.symlink?(expected)

            metadata = File.join(expected, "assignment.yaml")
            data = File.open(metadata, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
              raise Error, refusal unless file.stat.file?

              YAML.safe_load(file.read, permitted_classes: [Time, Date])
            end
            raise Error, refusal unless data.is_a?(Hash) && data["session_id"] == assignment_id

            assignment = Models::Assignment.from_h(data, cache_dir: expected)
            raise Error, refusal if File.symlink?(assignment.steps_dir) || File.symlink?(assignment.reports_dir)

            state = QueueScanner.new.scan(assignment.steps_dir, assignment: assignment)
            state.check_recovery!
            root = state.find_by_number(fork_root)
            raise Error, refusal unless root&.fork? && root.number == fork_root && !root.complete?
            raise Error, refusal if state.active_branch_conflict_in_subtree?(fork_root)

            refuse_planner_subtree!(state.subtree_steps(fork_root), fork_root)
          rescue Psych::Exception, SystemCallError, ArgumentError, KeyError, TypeError
            raise Error, refusal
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
