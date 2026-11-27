# frozen_string_literal: true

require "open3"
require "rbconfig"
require_relative "../test_helper"

class CliContractTest < AceLlmTestCase
  def test_unknown_provider_reports_actionable_error
    result = run_cli("nope", "Reply with token OK")
    output = "#{result[:stdout]}#{result[:stderr]}"

    refute result[:status].success?
    assert_match(/Unknown provider: nope/i, output)
    assert_match(/ace-llm --list-providers/, output)
  end

  def test_no_fallback_query_failure_returns_non_zero_from_executable
    result = run_cli("nope:model", "ping", "--no-fallback", "--json")
    output = "#{result[:stdout]}#{result[:stderr]}"

    refute result[:status].success?
    assert_match(/Unknown provider: nope/i, output)
  end

  private

  def run_cli(*args)
    toolchain = Ace::Support::Cli::Toolchain
    exe_path = if toolchain.installed?
      spec = Gem::Specification.find_by_name("ace-llm")
      File.join(Gem.bindir(spec.base_dir), "ace-llm")
    else
      File.expand_path("../../exe/ace-llm", __dir__)
    end
    stdout, stderr, status = Open3.capture3(toolchain.child_environment, RbConfig.ruby, exe_path, *args)
    {stdout: stdout, stderr: stderr, status: status}
  end
end
