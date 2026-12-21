# frozen_string_literal: true

require "ace/support/config"
require_relative "task_config_loader"

module Ace
  module Task
    module Molecules
      # TaskPlanPolicy applies the versioned project model policy
      # (`.ace` cascade → `llm.policy`, the document ace-llm owns and
      # documents in Ace::LLM::Models::Policy) to plan generation. Under
      # `planning: inline` the plan command is the forbidden external planner:
      # it refuses before the task is resolved, before the plan cache is read
      # and before any model is selected, so no planner subprocess and no
      # provider request can start.
      #
      # ace-task declares no ace-llm dependency (plan generation soft-requires
      # it), so the planning mode is read through the generic configuration
      # cascade from the project root, exactly where every other ace-task
      # setting is read. Nothing here selects a model; ace-llm enforces the
      # model half of the same policy at the query.
      class TaskPlanPolicy
        INLINE_PLANNING = "inline"
        POLICY_KEYS = %w[llm policy].freeze

        REFUSAL = "ace-task plan refused: %s declares llm.policy.planning: inline — " \
          "same-agent planning; no external planner, no ace-task plan, no model call. " \
          "Derive the implementation plan inline in your own session from the task spec " \
          "(and the approved plan the task names) and proceed; when a plan is genuinely " \
          "missing, write it into the task folder yourself."

        # @param root [String, nil] project root the policy is read from
        # @return [Boolean] whether the project requires same-agent inline planning
        def self.inline_planning?(root: nil)
          planning_mode(root: root) == INLINE_PLANNING
        end

        # @raise [Ace::Support::Cli::Error] when the project requires inline planning
        def self.refuse_external_planning!(root: nil)
          root = File.expand_path(root || TaskConfigLoader.project_root)
          return unless planning_mode(root: root) == INLINE_PLANNING

          raise Ace::Support::Cli::Error.new(format(REFUSAL, policy_location(root)))
        end

        def self.planning_mode(root: nil)
          config = Ace::Support::Config.create(
            config_dir: ".ace",
            defaults_dir: ".ace-defaults",
            start_path: File.expand_path(root || TaskConfigLoader.project_root)
          ).resolve_namespace("llm")
          policy = config.get(*POLICY_KEYS)
          return nil unless policy.is_a?(Hash)

          policy["planning"] || policy[:planning]
        end

        def self.policy_location(root)
          File.join(root, ".ace", "llm", "config.yml")
        end
        private_class_method :policy_location
      end
    end
  end
end
