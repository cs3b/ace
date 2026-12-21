# frozen_string_literal: true

require_relative "../test_helper"
require "ace/test_support/config_helpers"

# Project model policy (Captain 8zhsjs/8zilvs; 8zi.t.m4v): QueryInterface is
# the seam every ace-llm model call goes through. Under a declared llm.policy
# it refuses — before any client is obtained, before any provider request or
# subprocess — a selector (or role fallback candidate) that is not the policy
# model, and any query while fallback is enabled. Without a declared policy
# nothing changes.
class QueryInterfacePolicyTest < AceLlmTestCase
  include Ace::TestSupport::ConfigHelpers

  POLICY = {
    "llm" => {
      "policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"},
      "fallback" => {"enabled" => false},
      "roles" => {"planner" => ["pi:zai/glm-5.4:medium@ro"]}
    }
  }.freeze


  class FakeClient
    attr_reader :calls

    def initialize
      @calls = []
    end

    def interactive_supported? = true

    def build_interactive_invocation(messages, **options)
      {messages: messages, options: options}
    end

    def generate(messages, **options)
      @calls << [messages, options]
      {text: "ok", metadata: {"model" => "zai/glm-5.4", "input_tokens" => 1, "output_tokens" => 1}}
    end
  end

  # Everything the parser and role resolver ask of the registry comes from the
  # real registry; only client construction is intercepted so a refusal can be
  # proven to precede it.
  class InterceptingRegistry
    attr_reader :clients

    def initialize
      @real = Ace::LLM::Molecules::ClientRegistry.new
      @clients = []
    end

    def get_client(provider, model:, timeout: nil)
      @clients << [provider, model]
      FakeClient.new
    end

    def method_missing(name, *arguments, **keywords, &block)
      if @real.respond_to?(name)
        @real.public_send(name, *arguments, **keywords, &block)
      else
        super
      end
    end

    def respond_to_missing?(name, include_private = false)
      @real.respond_to?(name, include_private) || super
    end
  end

  def with_intercepted_registry
    registry = InterceptingRegistry.new
    Ace::LLM::Molecules::ClientRegistry.stub(:new, registry) { yield registry }
  end

  def teardown
    ENV.delete("ACE_LLM_FALLBACK_ENABLED")
    super
  end

  def test_interactive_and_query_guard_final_model_and_cli_before_client_creation
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        builder = Ace::LLM::Molecules::InteractiveCommandBuilder.new(registry: registry)
        options = {provider_model: "pi:zai/glm-5.4:medium@ro", prompt: "hello"}
        [{model: "zai/glm-5.3"}, {provider_model: "claude:sonnet"}].each do |override|
          assert_raises(Ace::LLM::PolicyViolation) { builder.build(**options.merge(override)) }
        end
        ["--model other", "models=other", ["--provider", "other"]].each do |args|
          assert_raises(Ace::LLM::PolicyViolation) { builder.build(**options, cli_args: args) }
          assert_raises(Ace::LLM::PolicyViolation) do
            Ace::LLM::QueryInterface.query(options[:provider_model], "hello", cli_args: args)
          end
        end
        assert_empty registry.clients
        assert_equal "zai/glm-5.4", builder.build(**options)[:model]
        assert_equal [["pi", "zai/glm-5.4"]], registry.clients
      end
    end
  end

  def test_the_policy_model_runs_and_the_client_is_obtained_once
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        result = Ace::LLM::QueryInterface.query("role:planner", "hello", fallback: false)

        assert_equal "ok", result[:text]
        assert_equal [["pi", "zai/glm-5.4"]], registry.clients
      end
    end
  end

  def test_another_model_of_the_policy_provider_is_refused_before_any_client
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        error = assert_raises(Ace::LLM::PolicyViolation) do
          Ace::LLM::QueryInterface.query("pi:zai/glm-5.3:high", "hello")
        end

        assert_match(/\Amodel policy .*: "pi:zai\/glm-5\.3:high" resolves to "pi:zai\/glm-5\.3"; every model call must run on pi:zai\/glm-5\.4/, error.message)
        assert_empty registry.clients, "no client, no provider request, no subprocess"
      end
    end
  end

  def test_another_provider_is_refused_before_any_client
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        error = assert_raises(Ace::LLM::PolicyViolation) do
          Ace::LLM::QueryInterface.query("codex:gpt", "hello")
        end

        assert_includes error.message, %("codex:gpt" resolves to "codex:gpt-)
        assert_empty registry.clients
      end
    end
  end

  def test_a_role_whose_chain_keeps_another_model_is_refused_before_resolution_picks_one
    chained = {"llm" => POLICY["llm"].merge("roles" => {"review-default" => ["pi:zai/glm-5.4:medium@ro", "codex:gpt@ro"]})}
    with_test_config(chained) do
      with_intercepted_registry do |registry|
        error = assert_raises(Ace::LLM::PolicyViolation) do
          Ace::LLM::QueryInterface.query("role:review-default", "hello")
        end

        assert_includes error.message, %("role:review-default" resolves to "codex:gpt-)
        assert_empty registry.clients
      end
    end
  end

  def test_the_model_kwarg_override_cannot_leave_the_policy_model
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        error = assert_raises(Ace::LLM::PolicyViolation) do
          Ace::LLM::QueryInterface.query("pi", "hello", model: "zai/glm-5.3")
        end

        assert_includes error.message, %("pi" resolves to "pi:zai/glm-5.3")
        assert_empty registry.clients
      end
    end
  end

  def test_fallback_enabled_by_configuration_environment_or_per_call_is_refused
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        ENV["ACE_LLM_FALLBACK_ENABLED"] = "true"
        error = assert_raises(Ace::LLM::PolicyViolation) { Ace::LLM::QueryInterface.query("pi:zai/glm-5.4", "hello") }
        assert_includes error.message, "fallback is enabled"
        ENV.delete("ACE_LLM_FALLBACK_ENABLED")

        error = assert_raises(Ace::LLM::PolicyViolation) do
          Ace::LLM::QueryInterface.query("pi:zai/glm-5.4", "hello", fallback: true)
        end
        assert_includes error.message, "fallback is enabled"
        assert_empty registry.clients
      end
    end
    with_test_config({"llm" => POLICY["llm"].merge("fallback" => {"enabled" => true})}) do
      with_intercepted_registry do |registry|
        error = assert_raises(Ace::LLM::PolicyViolation) { Ace::LLM::QueryInterface.query("pi:zai/glm-5.4", "hello") }
        assert_includes error.message, "fallback is enabled"
        assert_empty registry.clients
      end
    end
  end

  def test_the_refusal_is_an_ace_llm_error_that_holds_only_the_call
    with_test_config(POLICY) do
      with_intercepted_registry do |registry|
        error = assert_raises(Ace::LLM::PolicyViolation) { Ace::LLM::QueryInterface.query("codex:gpt", "hello") }
        assert_kind_of Ace::LLM::Error, error

        assert_equal "ok", Ace::LLM::QueryInterface.query("pi:zai/glm-5.4:medium", "still here")[:text], "the next compliant call runs"
        assert_equal [["pi", "zai/glm-5.4"]], registry.clients
      end
    end
  end

  def test_without_a_declared_policy_the_query_path_is_unchanged
    with_test_config({}) do
      with_intercepted_registry do |registry|
        assert_equal "ok", Ace::LLM::QueryInterface.query("pi:zai/glm-5.4", "hello")[:text]
        assert_equal [["pi", "zai/glm-5.4"]], registry.clients
      end
    end
  end
end
