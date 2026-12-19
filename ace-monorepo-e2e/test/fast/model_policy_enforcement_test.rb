# frozen_string_literal: true

require_relative "../test_helper"
require "yaml"

# Captain policy process enforcement (8zhsjs/8zilvs; 8zi.t.m4v).
#
# The order — every Lab model call on Pi zai/glm-5.4 only, same-agent inline
# planning, no external planner, no fallback — is carried by ONE versioned
# project document (`.ace/llm/config.yml` → `llm.policy`) and by the shipped
# workflow text every executor role is launched with. This file is the
# cross-cutting contract: the policy is declared in the shape the tools
# enforce, no shipped role or task workflow keeps a planner path, and each
# executor role workflow instructs same-agent inline planning. The behavioral
# refusals themselves are proven in the owning packages (ace-llm, ace-task,
# ace-assign, ace-overseer) against their own sources.
class ModelPolicyEnforcementTest < AceMonorepoE2eTestCase
  REPO_ROOT = File.expand_path("../../..", __dir__)
  POLICY_FILE = File.join(REPO_ROOT, ".ace", "llm", "config.yml")
  ROLE_WORKFLOWS = Dir.glob(File.join(REPO_ROOT, "ace-coworker/handbook/workflow-instructions/coworker/*.wf.md")).sort.freeze
  TASK_WORKFLOW = File.join(REPO_ROOT, "ace-task/handbook/workflow-instructions/task/work.wf.md")
  EXECUTOR_ROLES = %w[worker reviewer integrator bootstrap-worker bootstrap-verifier].freeze
  INLINE_PLANNING = /same-agent planning/
  PLANNER_COMMAND = /ace-task plan/

  def test_the_project_declares_the_policy_the_tools_enforce
    document = YAML.safe_load_file(POLICY_FILE, aliases: true).fetch("llm")
    policy = document.fetch("policy")

    assert_equal "pi:zai/glm-5.4", policy.fetch("model"), "the single model every selection may resolve to"
    assert_equal "inline", policy.fetch("planning"), "same-agent planning; ace-task plan and planner forks refuse"
    assert_equal %w[model planning], policy.keys.sort, "no other key: the enforcement owns the rest"

    assert_equal ["pi"], document.fetch("providers").fetch("active")
    assert_equal false, document.fetch("fallback").fetch("enabled")
    document.fetch("roles").each_value do |candidates|
      assert_equal 1, candidates.length, "every role is a single candidate"
      assert_match(/\Api:zai\/glm-5\.4(:medium)?(@\w+)?\z/, candidates.first, candidates.inspect)
    end
  end

  def test_the_policy_file_documents_the_process_enforcement_it_triggers
    text = File.read(POLICY_FILE)
    %w[ace-llm ace-task ace-assign ace-overseer].each do |owner|
      assert_includes text, owner, "the policy names the owner that refuses"
    end
    assert_includes text, "Prior branches that predate the"
    assert_includes text, "model_policy_enforcement_test.rb", "the regression coverage is named for readback"
  end

  def test_every_shipped_executor_role_workflow_is_present
    names = ROLE_WORKFLOWS.map { |path| File.basename(path, ".wf.md") }
    EXECUTOR_ROLES.each { |role| assert_includes names, role }
  end

  def test_no_role_or_task_workflow_keeps_a_planner_path
    files = ROLE_WORKFLOWS + [TASK_WORKFLOW]
    files.each do |path|
      text = File.read(path)
      refute_match PLANNER_COMMAND, "#{path.sub("#{REPO_ROOT}/", "")} still names the plan command"
      refute_match(/wfi:\/\/task\/plan/, "#{path.sub("#{REPO_ROOT}/", "")} still routes to the planner workflow")
    end
  end

  def test_each_executor_role_workflow_instructs_same_agent_inline_planning
    EXECUTOR_ROLES.each do |role|
      text = File.read(ROLE_WORKFLOWS.find { |path| File.basename(path, ".wf.md") == role })
      assert_match INLINE_PLANNING, "#{role} workflow must state same-agent planning"
      assert_match(/never (invoke a planning command|start a planning|start another model)/, text, "#{role} workflow must forbid an external planner")
    end
  end

  def test_the_task_work_workflow_plans_inline_and_composes_no_planner_step
    text = File.read(TASK_WORKFLOW)
    assert_match(/## Same-Agent Inline Planning/, text)
    assert_match INLINE_PLANNING, text
    refute_match(/Plan Retrieval Guard/, text)
    refute_match(/plan-task/, text.split("## Start State").first, "the assign sub-steps compose no planner step")
    sub_steps = text[/^assign:\n(.*?)(?=^[a-z-]+:)/m, 1]
    refute_nil sub_steps
    refute_match(/plan-task/, sub_steps)
    assert_match(/- work-on-task/, sub_steps)
  end

  def test_the_plan_workflow_states_its_inline_mode_and_the_forbidden_shortcuts
    text = File.read(File.join(REPO_ROOT, "ace-task/handbook/workflow-instructions/task/plan.wf.md"))
    assert_match(/## Planning Mode/, text)
    assert_match INLINE_PLANNING, text
    assert_match(/Never invoke a plan generator and never start\nanother model or session to plan for you/, text)
  end

  def test_the_gem_defaults_document_the_policy_and_ship_it_undeclared
    defaults = YAML.safe_load_file(File.join(REPO_ROOT, "ace-llm/.ace-defaults/llm/config.yml"), aliases: true).fetch("llm")
    assert_equal({}, defaults.fetch("policy"), "no enforcement for projects that declare nothing")
    text = File.read(File.join(REPO_ROOT, "ace-llm/.ace-defaults/llm/config.yml"))
    assert_includes text, "policy:", "the schema is documented where every other llm setting is"
    assert_includes text, "planning:"
  end

  def test_the_project_readback_documents_the_enforcement_table
    readme = File.read(File.join(REPO_ROOT, ".ace/README.md"))
    assert_includes readme, "### Process enforcement (Captain 8zhsjs/8zilvs, 2026-12-19)"
    %w[ace-llm `ace-task plan` `ace-assign fork-run` bootstrap-verifier].each do |owner|
      assert_includes readme, owner
    end
    assert_includes readme, "refusals under the policy, not exemptions"
  end

  def test_the_coworker_sequences_compose_no_planner_step
    Dir.glob(File.join(REPO_ROOT, "ace-coworker/.ace-defaults/coworker/sequences/*.yml")).sort.each do |path|
      steps = YAML.safe_load_file(path, aliases: true)
      names = steps.to_s
      refute_match(/plan-task/, names, "#{File.basename(path)} composes a planner step")
    end
  end
end
