# frozen_string_literal: true

require "test_helper"
require "ace/git/cli"
require "ace/git/github"
require "ace/test_support/cli_helpers"

class PrRecoveryCliTest < AceGitTestCase
  include Ace::TestSupport::CliHelpers

  def test_lost_create_reply_and_two_independent_resumptions_send_one_write
    url = "https://forge.example.com/owner/repo"
    head = "a" * 40
    draft = {number: 25, url: "#{url}/pull/25", isDraft: true, state: "OPEN",
      headRefName: "feature", baseRefName: "main", headRefOid: head,
      headRepository: {name: "repo"}, headRepositoryOwner: {login: "owner"}}
    Ace::Git.instance_variable_set(:@config, Ace::Git.config.merge("servers" => [
      {"name" => "selected", "provider" => "github", "url" => url}]))
    calls = []
    runner = lambda do |args:, **|
      calls << args.fetch(2)
      case calls.last
      when "create"
        {success: false, stderr: "connection lost", stdout: "", exit_code: 1}
      when "list"
        {success: true, stdout: (calls.count("list") > 2 ? [draft] : []).to_json}
      when "view"
        {success: true, stdout: draft.to_json}
      else
        flunk("Unexpected provider operation #{calls.last}")
      end
    end
    lifecycle = Ace::Git::Organisms::PullRequestLifecycle
    constructor = lifecycle.method(:new)
    options = %W[--head feature --base main --expected-head #{head} --server selected --format json]
    delays = []
    build = lambda do |**params|
      instance = constructor.call(**params, runner: runner)
      instance.define_singleton_method(:sleep) { |seconds| delays << seconds }
      instance
    end
    lifecycle.stub(:new, build) do
      failed = invoke_cli(Ace::Git::CLI, %w[pr create --title Feature] + options)
      assert_equal "unknown_outcome", JSON.parse(failed[:stdout]).dig("error", "category")
      2.times do
        recovered = invoke_cli(Ace::Git::CLI, %w[pr reconcile] + options)
        assert_equal 25, JSON.parse(recovered[:stdout]).fetch("number")
      end
    end
    assert_equal %w[list create list list view list view], calls
    assert_equal [1], delays
  end
end
