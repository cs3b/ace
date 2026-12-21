# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/test_support/config_helpers"

# Project model policy (Captain 8zhsjs/8zilvs; 8zi.t.m4v): `llm.policy` in the
# .ace cascade names the single model every selection may resolve to and the
# planning mode. ModelPolicy is the one owner of that enforcement; every
# owner that selects a model refuses through it before any provider request
# or subprocess. A checkout that declares no policy is not enforced.
class ModelPolicyTest < AceLlmTestCase
  include Ace::TestSupport::ConfigHelpers

  REPO_ROOT = File.expand_path("../../../..", __dir__)
  POLICY = {"model" => "pi:zai/glm-5.4", "planning" => "inline"}.freeze

  def compliant(overrides = {})
    document = {
      "policy" => POLICY.dup,
      "providers" => {"active" => ["pi"]},
      "fallback" => {"enabled" => false},
      "roles" => {
        "assign-executor" => ["pi:zai/glm-5.4:medium@yolo"],
        "review-default" => ["pi:zai/glm-5.4:medium@ro"],
        "_utility" => ["pi:zai/glm-5.4:medium"]
      }
    }.merge(overrides)
    Ace::LLM::Molecules::ModelPolicy.new(
      config: Ace::Support::Config::Models::Config.new({"llm" => document}, source: "/project/.ace/llm/config.yml -> /gems/ace-llm/.ace-defaults/llm/config.yml"),
      root: "/project"
    )
  end

  def teardown
    ENV.delete("ACE_LLM_FALLBACK_ENABLED")
    super
  end

  # --- Policy (pure data) ------------------------------------------------------

  def test_policy_reads_the_declared_document
    policy = Ace::LLM::Models::Policy.from_hash({"model" => "pi:zai/glm-5.4", "planning" => "inline"})
    assert_equal "pi", policy.provider
    assert_equal "zai/glm-5.4", policy.model_id
    assert_equal "pi:zai/glm-5.4", policy.selector
    assert policy.inline_planning?
    assert_equal({"model" => "pi:zai/glm-5.4", "planning" => "inline"}, policy.to_h)
    assert policy.allows?("pi", "zai/glm-5.4")
    refute policy.allows?("pi", "zai/glm-5.3")
    refute policy.allows?("zai", "glm-5.4"), "the CLI provider is pi; zai is the model vendor"
  end

  def test_policy_planning_defaults_to_external_and_validates_its_values
    external = Ace::LLM::Models::Policy.from_hash({"model" => "pi:zai/glm-5.4"})
    refute external.inline_planning?
    error = assert_raises(Ace::LLM::PolicyViolation) do
      Ace::LLM::Models::Policy.from_hash({"model" => "pi:zai/glm-5.4", "planning" => "sometimes"})
    end
    assert_includes error.message, "llm.policy.planning must be one of: inline, external (got \"sometimes\")"
  end

  def test_policy_refuses_unknown_keys_and_malformed_models_naming_the_source
    error = assert_raises(Ace::LLM::PolicyViolation) do
      Ace::LLM::Models::Policy.from_hash({"model" => "pi:zai/glm-5.4", "fallback" => false}, source: "/p/.ace/llm/config.yml")
    end
    assert_equal "/p/.ace/llm/config.yml: llm.policy has unknown key 'fallback' (allowed: model, planning)", error.message

    ["glm-5.4", "pi:", "pi:zai/glm 5.4", nil, 5].each do |model|
      error = assert_raises(Ace::LLM::PolicyViolation, model.inspect) do
        Ace::LLM::Models::Policy.from_hash({"model" => model})
      end
      assert_includes error.message, "llm.policy.model is required as 'provider:model'", model.inspect
    end

    error = assert_raises(Ace::LLM::PolicyViolation) { Ace::LLM::Models::Policy.from_hash("pi:zai/glm-5.4") }
    assert_includes error.message, "llm.policy must be a mapping, got String"
  end

  # --- Declaration -------------------------------------------------------------

  def test_without_a_declared_policy_nothing_is_enforced
    bare = Ace::LLM::Molecules::ModelPolicy.new(config: Ace::Support::Config::Models::Config.new({"llm" => {"policy" => {}}}), root: "/project")
    refute bare.declared?
    assert_nil bare.policy
    with_test_config({}) do
      refute Ace::LLM::Molecules::ModelPolicy.load(root: "/project").declared?
    end
    with_test_config({"llm" => {"policy" => {}}}) do
      refute Ace::LLM::Molecules::ModelPolicy.load(root: "/project").declared?, "an empty policy section is not a declaration"
    end
    assert_same bare, bare.verify_selector!("codex:gpt")
    assert_same bare, bare.verify_launch!(provider: "openai", model: "gpt", harness: "codex")
    assert_same bare, bare.verify_query!("codex:gpt", Ace::LLM::Molecules::ProviderModelParser.new.parse("codex:gpt"),
      final_model: "gpt", fallback_config: Ace::LLM::Models::FallbackConfig.new(enabled: true))
  end

  def test_require_refuses_a_checkout_without_a_policy_naming_the_root
    bare = Ace::LLM::Molecules::ModelPolicy.new(config: Ace::Support::Config::Models::Config.new({}), root: "/prior-branch")
    error = assert_raises(Ace::LLM::PolicyViolation) { bare.require! }
    assert_equal "model policy /prior-branch/.ace/llm/config.yml (llm.policy): no model policy is declared for /prior-branch; " \
      "declare llm.policy (model, planning) in the project .ace/llm/config.yml", error.message
  end

  def test_load_reads_the_policy_declared_for_the_given_root
    with_test_config({"llm" => {"policy" => POLICY}}) do
      policy = Ace::LLM::Molecules::ModelPolicy.load(root: "/project")
      assert policy.declared?
      assert_equal "pi:zai/glm-5.4", policy.policy.selector
      assert policy.policy.inline_planning?
      assert_equal "test_mode (llm.policy)", policy.location, "test mode names its source; the cascade names the file"
      assert_equal policy.policy.to_h, Ace::LLM::Molecules::ModelPolicy.for(root: "/project").to_h
    end
  end

  # --- Queries and selectors ---------------------------------------------------

  def test_verify_query_accepts_the_policy_model_and_refuses_any_other_target
    policy = compliant
    parsed = Ace::LLM::Molecules::ProviderModelParser.new.parse("pi:zai/glm-5.4:medium@ro")
    assert_same policy, policy.verify_query!("pi:zai/glm-5.4:medium@ro", parsed, final_model: "zai/glm-5.4", fallback_config: policy.fallback_config)

    parsed = Ace::LLM::Molecules::ProviderModelParser.new.parse("pi:zai/glm-5.3:high")
    error = assert_raises(Ace::LLM::PolicyViolation) do
      policy.verify_query!("pi:zai/glm-5.3:high", parsed, final_model: "zai/glm-5.3", fallback_config: policy.fallback_config)
    end
    assert_equal "model policy /project/.ace/llm/config.yml -> /gems/ace-llm/.ace-defaults/llm/config.yml (llm.policy): " \
      "\"pi:zai/glm-5.3:high\" resolves to \"pi:zai/glm-5.3\"; every model call must run on pi:zai/glm-5.4 (no other provider or model)", error.message
  end

  def test_verify_query_refuses_a_role_fallback_candidate_that_is_not_the_policy_model
    policy = compliant
    parsed = Ace::LLM::Molecules::ProviderModelParser::ParseResult.new("pi", "zai/glm-5.4", "ro", "medium", true, nil,
      "role:review-default", ["pi:zai/glm-5.3:high@ro"])
    error = assert_raises(Ace::LLM::PolicyViolation) do
      policy.verify_query!("role:review-default", parsed, final_model: "zai/glm-5.4", fallback_config: policy.fallback_config)
    end
    assert_includes error.message, %("role:review-default" resolves to "pi:zai/glm-5.3:high@ro")
  end

  def test_verify_query_refuses_while_fallback_is_enabled
    policy = compliant
    parsed = Ace::LLM::Molecules::ProviderModelParser.new.parse("pi:zai/glm-5.4")
    enabled = Ace::LLM::Models::FallbackConfig.new(enabled: true)
    error = assert_raises(Ace::LLM::PolicyViolation) do
      policy.verify_query!("pi:zai/glm-5.4", parsed, final_model: "zai/glm-5.4", fallback_config: enabled)
    end
    assert_includes error.message, "fallback is enabled for \"pi:zai/glm-5.4\"; the policy allows no fallback " \
      "(llm.fallback.enabled: false, no ACE_LLM_FALLBACK_ENABLED, no fallback: override)"
  end

  def test_verify_selector_resolves_roles_and_refuses_a_second_candidate_before_resolution_picks_one
    single = compliant
    assert_same single, single.verify_selector!("pi:zai/glm-5.4:medium@yolo")

    # Role resolution reads llm.roles through the configuration the parser shares.
    with_test_config({"llm" => {"policy" => POLICY, "fallback" => {"enabled" => false},
      "roles" => {"assign-executor" => ["pi:zai/glm-5.4:medium@yolo"]}}}) do
      policy = Ace::LLM::Molecules::ModelPolicy.load(root: "/project")
      assert_same policy, policy.verify_selector!("role:assign-executor")
    end
    with_test_config({"llm" => {"policy" => POLICY, "fallback" => {"enabled" => false},
      "roles" => {"assign-executor" => ["pi:zai/glm-5.4:medium@yolo", "pi:zai/glm-5.3-flash:high@yolo"]}}}) do
      error = assert_raises(Ace::LLM::PolicyViolation) do
        Ace::LLM::Molecules::ModelPolicy.load(root: "/project").verify_selector!("role:assign-executor")
      end
      assert_includes error.message, %("role:assign-executor" resolves to "pi:zai/glm-5.3-flash:high@yolo")
    end
  end

  def test_verify_selector_refuses_an_unselectable_selector_and_an_enabled_fallback
    policy = compliant
    error = assert_raises(Ace::LLM::PolicyViolation) { policy.verify_selector!("role:nonexistent") }
    assert_match(/\Amodel policy .*: "role:nonexistent" is not a selectable model: /, error.message)

    ENV["ACE_LLM_FALLBACK_ENABLED"] = "true"
    error = assert_raises(Ace::LLM::PolicyViolation) { policy.verify_selector!("pi:zai/glm-5.4") }
    assert_includes error.message, "fallback is enabled"
    ENV["ACE_LLM_FALLBACK_ENABLED"] = "false"
    assert_same policy, policy.verify_selector!("pi:zai/glm-5.4")
  end

  # --- Launches ----------------------------------------------------------------

  def test_verify_launch_requires_the_policy_harness_and_model
    policy = compliant
    assert_same policy, policy.verify_launch!(provider: "zai", model: "glm-5.4")
    [
      {provider: "zai", model: "glm-5.3"},
      {provider: "openai", model: "glm-5.4", harness: "codex"},
      {provider: "zai", model: "glm-5.4", harness: "codex"}
    ].each do |launch|
      error = assert_raises(Ace::LLM::PolicyViolation, launch.inspect) { policy.verify_launch!(**launch) }
      assert_includes error.message, "every session must start on pi:zai/glm-5.4", launch.inspect
    end
  end

  def test_launch_arguments_are_supplied_when_the_launcher_resolved_none_and_verified_otherwise
    policy = compliant
    assert_equal ["--model", "zai/glm-5.4"], policy.launch_arguments([])
    assert_equal ["--model=zai/glm-5.4"], policy.launch_arguments(["--model=zai/glm-5.4"]), "a verified --model= form is kept as given"
    assert_equal ["--model", "zai/glm-5.4", "--thinking", "medium"], policy.launch_arguments(["--model", "zai/glm-5.4", "--thinking", "medium"])
    %w[--provider --models --model --model=other].each do |flag|
      assert_raises(Ace::LLM::PolicyViolation) { policy.launch_arguments(["--model", "zai/glm-5.4", flag, "other"]) }
    end
    error = assert_raises(Ace::LLM::PolicyViolation) { policy.launch_arguments(["--model", "zai/glm-5.3"]) }
    assert_includes error.message, %(launch arguments ["--model", "zai/glm-5.3"] do not start pi:zai/glm-5.4)
    error = assert_raises(Ace::LLM::PolicyViolation) { policy.launch_arguments(["--model"]) }
    assert_includes error.message, %(launch arguments ["--model"] do not start pi:zai/glm-5.4)

    bare = Ace::LLM::Molecules::ModelPolicy.new(config: Ace::Support::Config::Models::Config.new({}), root: "/prior")
    assert_raises(Ace::LLM::PolicyViolation) { bare.launch_arguments([]) }
  end

  # --- Whole-project verification (launch paths, no grandfathering) -----------

  def test_verify_project_accepts_exactly_the_policy
    policy = compliant
    assert_same policy, policy.verify_project!
  end

  def test_verify_project_refuses_each_way_a_checkout_can_differ_from_the_policy
    [
      ["planning", compliant("policy" => {"model" => "pi:zai/glm-5.4", "planning" => "external"}),
        "llm.policy.planning must be inline (got \"external\"): executor roles plan in their own session; no external planner, no planner subprocess"],
      ["roles (chain)", compliant("roles" => {"review-default" => ["pi:zai/glm-5.4:medium@ro", "pi:zai/glm-5.3:high@ro"]}),
        "role 'review-default' must list exactly one candidate (got 2); every role resolves to pi:zai/glm-5.4 only"],
      ["roles (other model)", compliant("roles" => {"_utility" => ["pi:zai/glm-5.3-flash:high"]}),
        "role '_utility' selects \"pi:zai/glm-5.3-flash:high\"; every role resolves to pi:zai/glm-5.4 only"],
      ["active providers", compliant("providers" => {"active" => %w[pi codex]}),
        "llm.providers.active must be [pi] (got [\"pi\", \"codex\"])"],
      ["fallback", compliant("fallback" => {"enabled" => true}),
        "llm.fallback.enabled must be false (no fallback of any kind)"]
    ].each do |label, policy, message|
      error = assert_raises(Ace::LLM::PolicyViolation, label) { policy.verify_project! }
      assert_includes error.message, message, label
    end

    ENV["ACE_LLM_FALLBACK_ENABLED"] = "true"
    error = assert_raises(Ace::LLM::PolicyViolation) { compliant.verify_project! }
    assert_includes error.message, "llm.fallback.enabled must be false"
  end

  def test_verify_project_refuses_a_checkout_without_a_policy
    bare = Ace::LLM::Molecules::ModelPolicy.new(config: Ace::Support::Config::Models::Config.new({"llm" => {"roles" => {"planner" => ["pi:zai/glm-5.4:medium@ro"]}}}), root: "/prior")
    error = assert_raises(Ace::LLM::PolicyViolation) { bare.verify_project! }
    assert_includes error.message, "no model policy is declared for /prior"
  end

  # --- The versioned file through the real cascade ----------------------------

  def test_this_projects_versioned_policy_verifies_and_a_prior_branch_does_not
    Dir.mktmpdir("ace-model-policy-") do |home|
      original = ENV["HOME"]
      ENV["HOME"] = home
      with_real_config do
        current = Ace::LLM::Molecules::ModelPolicy.load(root: REPO_ROOT, gem_path: File.expand_path("../../..", __dir__))
        assert current.declared?, "the project declares llm.policy"
        assert_equal "pi:zai/glm-5.4", current.policy.selector
        assert current.policy.inline_planning?
        assert_same current, current.verify_project!, "every shipped role is the single policy model"

        prior = Ace::LLM::Molecules::ModelPolicy.new(
          config: Ace::Support::Config::Models::Config.new({"llm" => YAML.safe_load_file(File.join(REPO_ROOT, ".ace/llm/config.yml"), aliases: true)["llm"].reject { |key, _| key == "policy" }}),
          root: REPO_ROOT
        )
        refute prior.declared?, "a branch that predates the policy section declares nothing"
        error = assert_raises(Ace::LLM::PolicyViolation) { prior.verify_project! }
        assert_includes error.message, "no model policy is declared"
      ensure
        ENV["HOME"] = original
      end
    end
  end
end
