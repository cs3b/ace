# frozen_string_literal: true

require_relative "../../test_helper"
require_relative "../../support/auto_toolchain"
require "ace/git/forgejo"
require "open3"
require "ace/git/cli"
require "ace/test_support/cli_helpers"

class IsolatedProviderTest < AceOverseerTestCase
  # The in-process Git CLI uses checkout sources and the synthetic exchange.
  include AutoToolchain
  include Ace::TestSupport::CliHelpers

  ORIGIN = "https://forge.invalid"
  BASE = "#{ORIGIN}/owner/project"
  SHA = "a" * 40

  def test_default_remote_and_fork_creation_through_serialized_routes
    Dir.mktmpdir do |repo|
      assert system("git", "init", "--quiet", repo)
      assert system("git", "-C", repo, "remote", "add", "origin", "#{BASE}.git")
      previous = ENV["GIT_EXEC_PATH"]
      ENV["GIT_EXEC_PATH"] = File.expand_path("../../../libexec", __dir__)
      config = {"name" => "forge", "url" => BASE, "provider" => "forgejo"}
      Ace::Git.instance_variable_set(:@config, {"servers" => [config], "remote" => "origin"})
      server = Ace::Git::ServerRegistry.resolve_remote(repo_root: repo)
      assert_equal BASE, server.url
      @requests = []
      provider = Ace::Git::Forgejo::Provider.new(server: server, runner: method(:exchange))
      create = lambda do |repo_name|
        provider.create_pull_request(head_repository_url: "#{ORIGIN}/builder/#{repo_name}",
          head_ref: "candidate", base_ref: "main", expected_head: SHA, title: "Work", draft: false)
      end
      assert_raises(Ace::Git::ProviderIdentityMismatchError) { create.call("wrong") }
      refute @requests.any? { |request| request.first == "POST" }
      lifecycle = Ace::Git::Organisms::PullRequestLifecycle
      constructor = lifecycle.method(:new)
      body_file = File.join(repo, "body")
      File.write(body_file, "Work")
      build = ->(**options) { constructor.call(**options, runner: method(:exchange)) }
      lifecycle.stub(:new, build) do
        args = %W[pr create --head candidate --head-repo #{ORIGIN}/builder/project --base main --expected-head #{SHA}
          --title Work --body-file #{body_file} --no-draft --server forge --format json]
        result = invoke_cli(Ace::Git::CLI, args)
        refute_empty result[:stdout], result[:stderr]
        assert_equal false, JSON.parse(result[:stdout]).fetch("draft"), result.inspect
        @existing_draft = true
        blocked = invoke_cli(Ace::Git::CLI, args)
        refute_empty blocked[:stdout], blocked[:stderr]
        assert JSON.parse(blocked[:stdout]).key?("error"), blocked.inspect
      end
      client = Ace::Git::Forgejo::HttpClient.new(server: server, timeout: 1, runner: method(:exchange))
      %w[pulls/8/reviews pulls/8/files issues/8/comments].each { |suffix| client.paginate(suffix) }
      writes = @requests.reject { |request| request.first == "GET" }
      assert_equal 1, writes.size
      assert_equal ["POST", "/api/v1/repos/owner/project/pulls",
        {"title" => "Work", "head" => "builder:candidate", "base" => "main", "body" => "Work"}], writes.first
      script = <<~JS
        import {route} from './routes.mjs'
        import fs from 'node:fs'
        import assert from 'node:assert/strict'
        const policy = {origin:'https://forge.invalid', repo:'owner/project', account:'builder', role:'worker',
          branch:'candidate', fork:'builder/project', base:'main', expires_at:Math.floor(Date.now()/1000)+60}
        for (const [method, uri, body] of JSON.parse(fs.readFileSync(0))) {
          assert.equal(route(policy,method,uri,JSON.stringify(body))?.kind,'forge',uri)
        }
      JS
      out, status = Open3.capture2e("/usr/bin/node", "--input-type=module", "-e", script,
        chdir: ENV.fetch("GIT_EXEC_PATH"), stdin_data: JSON.generate(@requests))
      assert status.success?, out
    ensure
      ENV["GIT_EXEC_PATH"] = previous
      Ace::Git.reset_config!
    end
  end

  def test_repository_only_formal_approval_and_independent_readback
    previous = ENV.to_h.slice("ACE_LAB_FORGEJO_ORIGIN", "ACE_LAB_FORGEJO_ACCOUNT")
    ENV.update("ACE_LAB_FORGEJO_ORIGIN" => ORIGIN, "ACE_LAB_FORGEJO_ACCOUNT" => "reviewer")
    @requests = []
    @reviews = []
    server = Ace::Git::ResolvedServer.new(name: "forge", provider: :forgejo, url: BASE)
    provider = Ace::Git::Forgejo::Provider.new(server: server, runner: method(:exchange))
    receipt = provider.approve_pull_request(number: 8, expected_head: SHA, body: "Reviewed",
      correlation: "approval-fixture")
    assert_equal "reviewer", receipt.reviewer
    assert_equal SHA, receipt.head_sha
    assert receipt.effective
    assert_equal 1, @requests.count { |method,| method == "POST" }
    assert_role_routes("verifier", "reviewer")
    @requests.clear
    ENV["ACE_LAB_FORGEJO_ACCOUNT"] = "merger"
    reader = Ace::Git::Forgejo::Provider.new(server: server, runner: method(:exchange))
    result = reader.pull_request_approval(number: 8, expected_head: SHA, review_id: receipt.review_id)
    assert_equal "reviewer", result.reviewer
    refute_equal ENV.fetch("ACE_LAB_FORGEJO_ACCOUNT"), result.reviewer
    assert_equal receipt.reviewer_id, result.reviewer_id
    assert_equal SHA, result.head_sha
    assert result.effective
    assert_raises(Ace::Git::ProviderExpectedHeadConflictError) do
      reader.pull_request_approval(number: 8, expected_head: "b" * 40, review_id: receipt.review_id)
    end
    assert @requests.all? { |method,| method == "GET" }
    assert_role_routes("integrator", "merger")
  ensure
    ENV.delete("ACE_LAB_FORGEJO_ORIGIN")
    ENV.delete("ACE_LAB_FORGEJO_ACCOUNT")
    ENV.update(previous)
  end

  private

  def assert_role_routes(role, account)
    script = <<~JS
      import {route} from './routes.mjs'
      import fs from 'node:fs'
      import assert from 'node:assert/strict'
      const policy = {origin:'https://forge.invalid', repo:'owner/project', role:process.argv[1],
        account:process.argv[2], number:8, head:'a'.repeat(40), expires_at:Math.floor(Date.now()/1000)+60}
      for (const [method, uri, body] of JSON.parse(fs.readFileSync(0))) {
        assert.equal(route(policy,method,uri,JSON.stringify(body))?.kind,'forge',uri)
      }
    JS
    out, status = Open3.capture2e("/usr/bin/node", "--input-type=module", "-e", script, role, account,
      chdir: File.expand_path("../../../libexec", __dir__), stdin_data: JSON.generate(@requests))
    assert status.success?, out
  end

  def exchange(args:, **)
    _, method, url, body = args
    conn = Faraday.new(url: ORIGIN)
    request = conn.build_request(method.downcase.to_sym) { |r| r.url(url) }
    uri = request.to_env(conn).url.request_uri
    @requests << [method, uri, body]
    base = {"id" => 1, "full_name" => "owner/project", "owner" => {"id" => 10, "login" => "owner"}}
    fork = {"id" => 2, "full_name" => "builder/project", "owner" => {"id" => 20, "login" => "builder"}}
    pr = {"number" => 8, "title" => (@existing_draft ? "WIP: Work" : "Work"), "body" => "Work", "state" => "open", "draft" => !!@existing_draft,
      "merged" => false, "user" => {"login" => "builder"},
      "head" => {"ref" => "candidate", "sha" => SHA, "repo" => fork, "label" => "builder:candidate"},
      "base" => {"ref" => "main", "sha" => "e" * 40, "repo" => base, "label" => "owner:main"}}
    payload = case uri
    when "/api/v1/version" then {"version" => "16.0.5"}
    when "/api/v1/user" then flunk("Repository-only grant used the account API")
    when "/api/v1/repos/owner/project/pulls/8/reviews"
      assert_equal "APPROVED", body.fetch("event")
      assert_equal SHA, body.fetch("commit_id")
      @reviews << body.merge("id" => 45, "state" => "APPROVED", "official" => true,
        "stale" => false, "dismissed" => false, "comments_count" => 0,
        "user" => {"id" => 7, "login" => "reviewer"}, "html_url" => "#{BASE}/pulls/8#review-45")
      @reviews.last
    when %r{/reviews\?limit=50&page=1\z} then @reviews || []
    when "/api/v1/repos/owner/project" then base
    when %r{/forks\?limit=50&page=1\z} then [fork]
    when %r{/pulls(?:/8)?\z} then pr
    when %r{/pulls\?limit=50&page=1&state=open\z} then @existing_draft ? [pr] : []
    else []
    end
    {success: true, status: (method == "POST") ? 201 : 200, stdout: JSON.generate(payload), stderr: "", exit_code: 0}
  end
end
