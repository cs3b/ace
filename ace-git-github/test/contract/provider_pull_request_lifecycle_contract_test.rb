# frozen_string_literal: true

require "test_helper"

# PR-lifecycle contract parity suite for the GitHub provider.
# Shares identical assertions with ace-git-forgejo via
# Ace::TestSupport::PullRequestLifecycleContract; fixtures are `gh`-shaped.
class GithubProviderPullRequestLifecycleContractTest < AceGitGithubTestCase
  include Ace::TestSupport::PullRequestLifecycleContract

  CONTRACT = Ace::TestSupport::PullRequestLifecycleContract
  SERVER = Ace::Git::ResolvedServer.new(name: "forge-server", provider: :github, url: CONTRACT::SERVER_URL)
  SHA = CONTRACT::HEAD_SHA

  PR_FIELDS = "number,state,isDraft,title,body,author,headRefName,baseRefName,url,headRefOid,mergeCommit,mergedAt,headRepositoryOwner,headRepository"
  LIST_FIELDS = Ace::Git::Github::Provider::LIFECYCLE_LIST_FIELDS
  LOOKUP = "gh pr list --state open --head feature/x --base main --limit 200 --json #{LIST_FIELDS} --repo forge.example.com/owner/repo"
  VIEW = "gh pr view 25 --json #{PR_FIELDS} --repo forge.example.com/owner/repo"
  SNAPSHOT = "gh pr view 25 --json #{PR_FIELDS},baseRefOid --repo forge.example.com/owner/repo"
  READY = "gh pr ready 25 --repo forge.example.com/owner/repo"
  CREATE = "gh pr create --head feature/x --base main --title Ship it --draft --repo forge.example.com/owner/repo"
  BASE = "b" * 40

  def build_provider(runner)
    Ace::Git::Github::Provider.new(server: SERVER, runner: runner)
  end

  def ready_supported?
    true
  end

  def merge_supported?
    true
  end

  def lifecycle_runner(scenario)
    if scenario == :ready_ok
      return sequence([SNAPSHOT, snapshot], [READY, ""], [SNAPSHOT, snapshot("isDraft" => false)])
    end
    scripted_runner(scenario_responses.fetch(scenario))
  end

  def test_incomplete_or_unavailable_lookup_never_authorizes_creation
    valid = list_entry(25, SHA)
    [{}, nil, [nil], Array.new(200, valid), [valid.except("headRepositoryOwner")],
      [valid.merge("headRepository" => {})], [valid.merge("headRefOid" => nil)],
      [valid.merge("url" => "https://forge.example.com/elsewhere/repo/pull/25")],
      [valid.merge("isDraft" => nil)], [valid.merge("baseRefName" => "other")]].each do |data|
      assert_raises(Ace::Git::ProviderMalformedOutputError) { create_with([LOOKUP, data]) }
      assert_equal [LOOKUP], @calls
    end
    assert_raises(Ace::Git::ProviderUnreachableError) { create_with([LOOKUP, :offline]) }
    assert_equal [LOOKUP], @calls
  end

  def test_only_the_requested_fork_matches
    entry = list_entry(25, SHA).merge("headRepositoryOwner" => {"login" => "fork"})
    provider = build_provider(sequence([LOOKUP, [entry, list_entry(26, SHA)]]))
    identity = CONTRACT::IDENTITY.merge(head_repository_url: "https://forge.example.com/fork/repo")
    assert_equal [25], provider.find_open_pull_requests(**identity).map(&:number)
    assert_equal [LOOKUP], @calls
  end

  def test_creation_readback_requires_one_exact_open_draft
    [snapshot("isDraft" => false), snapshot("number" => 99), snapshot("state" => "CLOSED"),
      snapshot("headRefOid" => CONTRACT::OTHER_SHA), snapshot("baseRefName" => "other"),
      snapshot("headRepositoryOwner" => {"login" => "another"}), :offline].each do |data|
      assert_raises(Ace::Git::ProviderUnknownOutcomeError) do
        create_with([LOOKUP, []], [CREATE, snapshot["url"]], [VIEW, data])
      end
      assert_equal [LOOKUP, CREATE, VIEW], @calls
    end
    assert_raises(Ace::Git::ProviderUnknownOutcomeError) do
      create_with([LOOKUP, []], [CREATE, "https://elsewhere.test/owner/repo/pull/25"])
    end
    assert_equal [LOOKUP, CREATE], @calls
  end

  def test_ready_checks_reviewed_head_and_base_before_writing
    provider = build_provider(sequence)
    valid = {number: 25, expected_head: SHA, base_ref: "main", expected_base: BASE}
    [{expected_head: SHA[0, 7]}, {expected_base: BASE[0, 7]}, {base_ref: nil}, {expected_base: nil}].each do |change|
      assert_raises(ArgumentError) { provider.ready_pull_request_at_base(**valid.merge(change)) }
    end
    assert_empty @calls

    [snapshot("baseRefOid" => SHA), snapshot("baseRefName" => "elsewhere"),
      snapshot("headRefOid" => BASE), snapshot("state" => "CLOSED"), snapshot("isDraft" => nil),
      snapshot("headRepositoryOwner" => nil), snapshot.except("baseRefOid")].each do |data|
      assert_raises(Ace::Git::Error) { ready_with([SNAPSHOT, data]) }
      assert_equal [SNAPSHOT], @calls
    end
    assert_equal :existing, ready_with([SNAPSHOT, snapshot("isDraft" => false)]).idempotency
    assert_equal [SNAPSHOT], @calls
  end

  def test_ready_never_claims_an_unconfirmed_or_changed_result
    [snapshot, snapshot("isDraft" => nil), snapshot("state" => "MERGED"), snapshot("number" => 27),
      snapshot("baseRefOid" => SHA), snapshot("baseRefName" => "elsewhere"), snapshot("headRefOid" => BASE),
      snapshot("headRefName" => "another"), snapshot("headRepositoryOwner" => {"login" => "other"}),
      snapshot("url" => "https://elsewhere.test/owner/repo/pull/25"), :offline].each do |data|
      data = data.merge("isDraft" => false) if data.is_a?(Hash) && data != snapshot && data["isDraft"] == true
      error = assert_raises(Ace::Git::ProviderUnknownOutcomeError) do
        ready_with([SNAPSHOT, snapshot], [READY, ""], [SNAPSHOT, data])
      end
      assert_match(/Observed|GitHub request failed/, error.message)
      assert_equal [SNAPSHOT, READY, SNAPSHOT], @calls
    end
    assert_raises(Ace::Git::ProviderUnknownOutcomeError) { ready_with([SNAPSHOT, snapshot], [READY, :offline]) }
    assert_equal [SNAPSHOT, READY], @calls
  end

  def scenario_responses
    @scenario_responses ||= {
      find_single: {
        LOOKUP => {
          success: true, stdout: [list_entry(25, SHA)].to_json, stderr: "", exit_code: 0
        }
      },
      find_multi: {
        LOOKUP => {
          success: true, stdout: [list_entry(25, SHA), list_entry(26, CONTRACT::OTHER_SHA)].to_json,
          stderr: "", exit_code: 0
        }
      },
      create_new: {
        LOOKUP => {
          success: true, stdout: [].to_json, stderr: "", exit_code: 0
        },
        CREATE => {
          success: true, stdout: "#{CONTRACT::SERVER_URL}/pull/25\n", stderr: "", exit_code: 0
        },
        VIEW => {
          success: true, stdout: view_json(25, SHA).to_json, stderr: "", exit_code: 0
        }
      },
      create_existing: {
        LOOKUP => {
          success: true, stdout: [list_entry(25, SHA)].to_json, stderr: "", exit_code: 0
        }
      },
      create_unknown: {
        LOOKUP => {
          success: true, stdout: [].to_json, stderr: "", exit_code: 0
        },
        CREATE => [
          "network unreachable: cannot reach api.github.com", 1
        ]
      },
      update_stale: {
        VIEW => {
          success: true, stdout: view_json(25, SHA).to_json, stderr: "", exit_code: 0
        }
      },
      update_ok: {
        VIEW => {
          success: true, stdout: view_json(25, SHA).to_json, stderr: "", exit_code: 0
        },
        "gh pr edit 25 --title New title --repo forge.example.com/owner/repo" => {success: true, stdout: "", stderr: "", exit_code: 0}
      },
      merge_ok: {
        "gh pr merge 25 --squash --match-head-commit #{SHA} --repo forge.example.com/owner/repo" => {
          success: true, stdout: "Squashed and merged pull request #25", stderr: "", exit_code: 0
        },
        VIEW => {
          success: true, stdout: view_json(25, SHA).to_json, stderr: "", exit_code: 0
        }
      },
      merge_stale: {
        "gh pr merge 25 --squash --match-head-commit #{CONTRACT::OTHER_SHA} --repo forge.example.com/owner/repo" => [
          "X Pull request #25 head commit does not match --match-head-commit", 1
        ]
      }
    }
  end

  private

  def snapshot(changes = {})
    view_json(25, SHA).merge("baseRefOid" => BASE).merge(changes)
  end

  def create_with(*steps)
    build_provider(sequence(*steps)).create_pull_request(**CONTRACT::CREATE_IDENTITY, expected_head: SHA, title: "Ship it")
  end

  def ready_with(*steps)
    build_provider(sequence(*steps)).ready_pull_request_at_base(number: 25, expected_head: SHA,
      base_ref: "main", expected_base: BASE)
  end

  def sequence(*steps)
    @calls = []
    lambda do |args:, **|
      @calls << args.join(" ")
      command, data = steps.shift
      assert_equal command, @calls.last
      next {success: false, stderr: "connection lost", stdout: "", exit_code: 1} if data == :offline

      {success: true, stdout: data.is_a?(String) ? data : data.to_json, stderr: "", exit_code: 0}
    end
  end

  def list_entry(number, sha)
    {
      "number" => number,
      "title" => "Ship it",
      "state" => "OPEN",
      "isDraft" => true,
      "author" => {"login" => "lab-builder"},
      "headRefName" => "feature/x",
      "baseRefName" => "main",
      "url" => "#{CONTRACT::SERVER_URL}/pull/#{number}",
      "headRefOid" => sha,
      "headRepositoryOwner" => {"login" => "owner"},
      "headRepository" => {"name" => "repo"}
    }
  end

  def view_json(number, sha)
    list_entry(number, sha).merge(
      "mergeCommit" => nil,
      "mergedAt" => nil
    )
  end
end
