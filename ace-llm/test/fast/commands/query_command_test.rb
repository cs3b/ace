# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/llm/cli"
require "ace/llm/cli/commands/query"
require "ace/test_support/config_helpers"
require "ace/test_support/cli_helpers"
require "webmock/minitest"

class QueryCommandTest < AceLlmTestCase
  include Ace::TestSupport::ConfigHelpers
  include Ace::TestSupport::CliHelpers

  def setup
    super
    WebMock.disable_net_connect!
  end

  def teardown
    WebMock.reset!
    WebMock.allow_net_connect!
    super
  end

  # Stub common LLM API endpoints for tests that verify CLI routing rather than
  # provider-specific HTTP wiring. Fallback selection can route through Google
  # or Z.ai depending on the active provider configuration.
  def stub_llm_api_success
    stub_request(:post, /generativelanguage\.googleapis\.com/)
      .to_return(
        status: 200,
        headers: {"Content-Type" => "application/json"},
        body: {
          "candidates" => [{
            "content" => {"parts" => [{"text" => "Mock response"}]}
          }],
          "usageMetadata" => {"promptTokenCount" => 5, "candidatesTokenCount" => 10}
        }.to_json
      )
    stub_request(:post, /api\.z\.ai/)
      .to_return(
        status: 200,
        headers: {"Content-Type" => "application/json"},
        body: {
          "choices" => [{
            "message" => {"content" => "Mock response"}
          }],
          "usage" => {"prompt_tokens" => 5, "completion_tokens" => 10}
        }.to_json
      )
  end

  def invoke_cli(cli_class, args)
    # This in-process test exercises checkout routing, not installed closure validation.
    Ace::Support::Cli::Toolchain.stub(:verify_loaded!, nil) { super }
  end

  # Helper method to invoke CLI
  def invoke_llm_cli(args)
    invoke_cli_stdout(Ace::LLM::CLI, args)
  end

  # Helper method to get full result (stdout + stderr)
  def invoke_llm_cli_result(args)
    result = invoke_cli(Ace::LLM::CLI, args)
    result[:stdout] + result[:stderr]
  end

  # --- Model Flag with Provider:Model Format Tests ---

  def test_model_flag_with_provider_model_format_works
    stub_llm_api_success
    with_real_config do
      # This should NOT show help, but should attempt to execute
      result = invoke_llm_cli_result(["--model", "google:gemini-2.5-flash", "What is Ruby?"])
      # Should show something other than just help/usage - either output or provider info
      # The output may include provider aliases or other info, but it shouldn't be the full help
      refute_match(/^Usage: ace-llm query/, result)
    end
  end

  def test_model_flag_with_provider_model_format_no_prompt_shows_help
    with_real_config do
      output = invoke_llm_cli(["--model", "google:gemini-2.5-flash"])
      # Should show provider help since no prompt
      assert_match(/alias|Usage:/i, output)
    end
  end

  def test_timeout_option_is_normalized_before_query
    captured_timeout = nil

    Ace::LLM::QueryInterface.stub(
      :query,
      ->(*_args, **kwargs) do
        captured_timeout = kwargs[:timeout]
        {text: "ok", usage: {}, metadata: {}}
      end
    ) do
      with_real_config do
        invoke_llm_cli_result(["google:gemini-2.5-flash", "What is Ruby?", "--timeout", "600"])
      end
    end

    assert_equal 600.0, captured_timeout
  end

  def test_no_fallback_option_disables_query_fallback
    captured_fallback = :unset

    Ace::LLM::QueryInterface.stub(
      :query,
      ->(*_args, **kwargs) do
        captured_fallback = kwargs[:fallback]
        {text: "ok", usage: {}, metadata: {}}
      end
    ) do
      with_real_config do
        invoke_llm_cli_result(["google:gemini-2.5-flash", "ping", "--no-fallback"])
      end
    end

    assert_equal false, captured_fallback
  end

  def test_default_query_does_not_override_fallback
    captured_fallback = :unset

    Ace::LLM::QueryInterface.stub(
      :query,
      ->(*_args, **kwargs) do
        captured_fallback = kwargs[:fallback]
        {text: "ok", usage: {}, metadata: {}}
      end
    ) do
      with_real_config do
        invoke_llm_cli_result(["google:gemini-2.5-flash", "ping"])
      end
    end

    assert_nil captured_fallback
  end

  def test_interactive_mode_builds_and_executes_invocation
    invocation = {
      command: ["codex", "$as-assign-drive abc123@010"],
      env: {"FOO" => "bar"},
      working_dir: "/tmp/project"
    }
    builder = Object.new
    builder.define_singleton_method(:build) do |**kwargs|
      @received = kwargs
      invocation
    end
    def builder.received = @received

    command = Ace::LLM::CLI::Commands::Query.new
    captured = nil
    command.define_singleton_method(:execute_interactive_invocation) do |payload|
      captured = payload
    end

    Ace::LLM::Molecules::InteractiveCommandBuilder.stub(:new, builder) do
      command.call(provider_model: "codex:gpt-5", prompt_text: "/as-assign-drive abc123@010", interactive: true)
    end

    assert_equal invocation, captured
    assert_equal "codex:gpt-5", builder.received[:provider_model]
    assert_equal "/as-assign-drive abc123@010", builder.received[:prompt]
    assert_equal Dir.pwd, builder.received[:working_dir]
    assert_equal ENV.to_h, builder.received[:subprocess_env]
  end

  def test_interactive_mode_rejects_output_options
    command = Ace::LLM::CLI::Commands::Query.new

    error = assert_raises(Ace::Support::Cli::Error) do
      command.call(provider_model: "codex:gpt-5", prompt_text: "hi", interactive: true, output: "/tmp/out.txt")
    end

    assert_includes error.message, "Interactive mode does not support --output"
  end

  def test_model_flag_with_invalid_provider_shows_error
    with_real_config do
      # When positional arg "test" is present, it's interpreted as provider_model
      # and --model is used for model override. Without prompt, shows provider help.
      output = invoke_llm_cli_result(["--model", "invalid:provider", "test"])
      # Should show aliases for the "test" provider (provider help)
      assert_match(/Available aliases/i, output)
    end
  end

  def test_model_flag_with_model_only_needs_provider
    with_real_config do
      # When positional arg "test" is present, it's interpreted as provider_model
      # and --model is used for model override. Without prompt, shows provider help.
      output = invoke_llm_cli_result(["--model", "unknown-model", "test"])
      # Should show aliases for the "test" provider (provider help)
      assert_match(/Available aliases/i, output)
    end
  end

  # --- Positional Provider Tests ---

  def test_positional_provider_takes_precedence
    stub_llm_api_success
    with_real_config do
      output = invoke_llm_cli_result(["google", "test", "--model", "gemini-2.0-flash-lite"])
      # Should not show help - CLI routing should work and return API response (mocked)
      refute_match(/^Usage: ace-llm query/, output)
    end
  end

  def test_positional_provider_model_still_works
    captured_provider_model = nil

    query_stub = lambda do |provider_model, prompt, **_kwargs|
      captured_provider_model = provider_model
      assert_equal "What is Ruby?", prompt
      {text: "Mock response", usage: {}, metadata: {}}
    end

    with_real_config do
      Ace::LLM::QueryInterface.stub(:query, query_stub) do
        output = invoke_llm_cli_result(["google:gemini-2.5-flash", "What is Ruby?"])
        # Should not show help - CLI routing should work and return query output
        refute_match(/^Usage: ace-llm query/, output)
      end
    end

    assert_equal "google:gemini-2.5-flash", captured_provider_model
  end

  def test_positional_provider_only_shows_help
    with_real_config do
      output = invoke_llm_cli(["google"])
      # Should show aliases/help for the provider
      assert_match(/alias|Usage:/i, output)
    end
  end

  def test_list_providers_shows_filtered_header_and_inactive_section
    registry = Struct.new(:list).new(
      [
        {
          name: "google",
          models: ["gemini-2.5-flash"],
          gem: "ace-llm",
          available: true,
          api_key_required: false,
          api_key_present: false,
          credential_env_keys: []
        }
      ]
    )
    def registry.list_providers_with_status
      list
    end

    configuration = Struct.new(:applied, :configured, :inactive) do
      def provider_filter_applied?
        applied
      end

      def configured_provider_names
        configured
      end

      def inactive_provider_names
        inactive
      end
    end.new(true, %w[google anthropic], ["anthropic"])

    Ace::LLM::Molecules::ClientRegistry.stub(:new, registry) do
      Ace::LLM.stub(:configuration, configuration) do
        output, = capture_io { Ace::LLM::CLI::Commands::Query.new.send(:list_providers) }
        assert_match(/Available LLM Providers \(filtered - 1 of 2 active\):/, output)
        assert_match(/google.*1 models/, output)
        assert_match(/Setup hint: no credential environment variable required/, output)
        assert_match(/Inactive providers \(1\):/, output)
        assert_match(/anthropic/, output)
      end
    end
  end

  def test_list_providers_shows_setup_hint_for_required_credentials
    registry = Struct.new(:list).new(
      [
        {
          name: "codexoai",
          models: ["gpt-5"],
          gem: "ace-llm",
          available: true,
          api_key_required: true,
          api_key_present: false,
          credential_env_keys: ["CODEX_OAI_API_KEY"]
        }
      ]
    )
    def registry.list_providers_with_status
      list
    end

    configuration = Struct.new(:applied).new(false)
    def configuration.provider_filter_applied?
      applied
    end

    Ace::LLM::Molecules::ClientRegistry.stub(:new, registry) do
      Ace::LLM.stub(:configuration, configuration) do
        output, = capture_io { Ace::LLM::CLI::Commands::Query.new.send(:list_providers) }
        assert_match(/codexoai.*Credentials required/, output)
        assert_match(/Setup hint: set CODEX_OAI_API_KEY/, output)
      end
    end
  end

end
