# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/assign/molecules/fork_policy"

# Captain 8zhsjs/8zilvs (8zi.t.m4v): a forked driver session is a model call
# the project model policy governs. Under llm.policy the fork refuses, before
# any query or interactive command is built, a provider that is not the policy
# model, an enabled fallback, and — under inline planning — a planner subtree.
# Without a declared policy nothing is enforced.
class ForkPolicyTest < AceAssignTestCase
  include Ace::TestSupport::ConfigHelpers

  POLICY = {
    "llm" => {
      "policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"},
      "fallback" => {"enabled" => false}
    }
  }.freeze
  EXTERNAL = {
    "llm" => {
      "policy" => {"model" => "pi:zai/glm-5.4", "planning" => "external"},
      "fallback" => {"enabled" => false}
    }
  }.freeze

  def teardown
    ENV.delete("ACE_LLM_FALLBACK_ENABLED")
    super
  end

  def with_env(key, value)
    original = ENV[key]
    ENV[key] = value
    yield
  ensure
    original ? ENV[key] = original : ENV.delete(key)
  end

  # --- Provider ---------------------------------------------------------------

  def test_the_policy_model_passes
    with_test_config(POLICY) do
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("pi:zai/glm-5.4:medium@yolo")
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("pi:zai/glm-5.4")
    end
  end

  def test_another_provider_refuses_and_names_the_policy
    with_test_config(POLICY) do
      error = assert_raises(Ace::Assign::Error) do
        Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("claude:sonnet")
      end
      assert_equal 1, error.exit_code
      assert_match(/\Aace-assign fork-run refused: model policy .*\(llm\.policy\): "claude:sonnet" resolves to "claude:[^"]+"; every model call must run on pi:zai\/glm-5\.4/, error.message)
    end
  end

  def test_another_model_of_the_policy_provider_refuses
    with_test_config(POLICY) do
      error = assert_raises(Ace::Assign::Error) do
        Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("pi:zai/glm-5.3:high@yolo")
      end
      assert_includes error.message, %("pi:zai/glm-5.3:high@yolo" resolves to "pi:zai/glm-5.3"; every model call must run on pi:zai/glm-5.4)
    end
  end

  def test_a_role_with_a_second_candidate_refuses_before_resolution_picks_one
    with_test_config(POLICY.merge("llm" => POLICY["llm"].merge("roles" => {
      "assign-executor" => ["pi:zai/glm-5.4:medium@yolo", "pi:zai/glm-5.3-flash:high@yolo"]
    }))) do
      error = assert_raises(Ace::Assign::Error) do
        Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("role:assign-executor")
      end
      assert_includes error.message, %("pi:zai/glm-5.3-flash:high@yolo")
    end
  end

  def test_a_single_candidate_role_passes
    with_test_config(POLICY.merge("llm" => POLICY["llm"].merge("roles" => {
      "assign-executor" => ["pi:zai/glm-5.4:medium@yolo"]
    }))) do
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("role:assign-executor")
    end
  end

  def test_an_enabled_fallback_refuses_even_for_the_policy_model
    with_test_config(POLICY.merge("llm" => POLICY["llm"].merge("fallback" => {"enabled" => true}))) do
      error = assert_raises(Ace::Assign::Error) do
        Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("pi:zai/glm-5.4:medium@yolo")
      end
      assert_includes error.message, "fallback is enabled"
    end
  end

  def test_the_fallback_environment_override_a_forked_child_would_inherit_refuses
    with_test_config(POLICY) do
      with_env("ACE_LLM_FALLBACK_ENABLED", "true") do
        error = assert_raises(Ace::Assign::Error) do
          Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("pi:zai/glm-5.4:medium@yolo")
        end
        assert_includes error.message, "fallback is enabled"
      end
      with_env("ACE_LLM_FALLBACK_ENABLED", "false") do
        assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("pi:zai/glm-5.4:medium@yolo")
      end
    end
  end

  def test_without_a_declared_policy_nothing_is_enforced
    with_test_config({}) do
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("claude:sonnet")
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_non_policy_provider!("role:assign-executor")
    end
  end

  # --- Planner subtree --------------------------------------------------------

  def step(number:, name:, skill: nil, workflow: nil, source: nil)
    Ace::Assign::Models::Step.new(
      number: number, name: name, status: :pending, instructions: "do",
      skill: skill, workflow: workflow, source: source
    )
  end

  def test_a_planner_subtree_refuses_under_inline_planning_whatever_named_the_step
    with_test_config(POLICY) do
      [
        step(number: "010.03", name: "plan-task", skill: "as-task-plan"),
        step(number: "010.03", name: "derive-plan", workflow: "wfi://task/plan"),
        step(number: "010.03", name: "derive-plan", source: "wfi://task/plan"),
        step(number: "010.03", name: "derive-plan", source: "skill://as-task-plan"),
        step(number: "010.03", name: "plan-task")
      ].each do |planner|
        steps = [step(number: "010", name: "work-on-task"), planner, step(number: "010.04", name: "work-on-task")]
        error = assert_raises(Ace::Assign::Error, planner.inspect) do
          Ace::Assign::Molecules::ForkPolicy.refuse_planner_subtree!(steps, "010")
        end
        assert_match(/\Aace-assign fork-run refused: model policy .*\(llm\.policy\): declares llm\.policy\.planning: inline — same-agent planning; no external planner, no planner subprocess\. Forked subtree 010 contains planner step\(s\) 010\.03 /, error.message)
        assert_includes error.message, "Plan inline in the driving session."
      end
    end
  end

  def test_a_subtree_without_planner_steps_passes_under_inline_planning
    with_test_config(POLICY) do
      steps = [step(number: "010", name: "work-on-task"),
        step(number: "010.01", name: "work-on-task", workflow: "wfi://coworker/worker"),
        step(number: "010.02", name: "verify-test", skill: "as-task-verify")]
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_planner_subtree!(steps, "010")
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_planner_subtree!([], "010")
    end
  end

  def test_a_planner_subtree_passes_under_external_or_absent_policy
    with_test_config(EXTERNAL) do
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_planner_subtree!([step(number: "010.03", name: "plan-task", skill: "as-task-plan")], "010")
    end
    with_test_config({}) do
      assert_nil Ace::Assign::Molecules::ForkPolicy.refuse_planner_subtree!([step(number: "010.03", name: "plan-task", skill: "as-task-plan")], "010")
    end
  end

  def test_planner_step_detection_reads_the_step_identity_not_its_instructions
    detector = Ace::Assign::Molecules::ForkPolicy
    assert detector.planner_step?(step(number: "1", name: "x", skill: "as-task-plan"))
    refute detector.planner_step?(step(number: "1", name: "x", skill: "as-task-work")),
      "as-task-work only mentions planning in its instructions"
    refute detector.planner_step?(step(number: "1", name: "work-on-task", workflow: "wfi://coworker/worker"))
  end
end
