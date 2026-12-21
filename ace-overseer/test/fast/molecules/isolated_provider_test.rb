# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/git/forgejo"
require "open3"

class IsolatedProviderTest < AceOverseerTestCase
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
          head_ref: "candidate", base_ref: "main", expected_head: SHA, title: "Work")
      end
      assert_raises(Ace::Git::ProviderIdentityMismatchError) { create.call("wrong") }
      refute @requests.any? { |request| request.first == "POST" }
      assert_equal :created, create.call("project").idempotency
      client = Ace::Git::Forgejo::HttpClient.new(server: server, timeout: 1, runner: method(:exchange))
      %w[pulls/8/reviews pulls/8/files issues/8/comments].each { |suffix| client.paginate(suffix) }
      assert_equal 1, @requests.count { |request| request.first == "POST" }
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

  private

  def exchange(args:, **)
    _, method, url, body = args
    conn = Faraday.new(url: ORIGIN)
    request = conn.build_request(method.downcase.to_sym) { |r| r.url(url) }
    uri = request.to_env(conn).url.request_uri
    @requests << [method, uri, body]
    base = {"id" => 1, "full_name" => "owner/project", "owner" => {"id" => 10, "login" => "owner"}}
    fork = {"id" => 2, "full_name" => "builder/project", "owner" => {"id" => 20, "login" => "builder"}}
    payload = case uri
    when "/api/v1/version" then {"version" => "8.0.5"}
    when "/api/v1/repos/owner/project" then base
    when %r{/forks\?limit=50&page=1\z} then [fork]
    when %r{/pulls(?:/8)?\z}
      {"number" => 8, "title" => "WIP: Work", "body" => "Work", "state" => "open", "draft" => true,
       "merged" => false, "user" => {"login" => "builder"},
       "head" => {"ref" => "candidate", "sha" => SHA, "repo" => fork, "label" => "builder:candidate"},
       "base" => {"ref" => "main", "sha" => "e" * 40, "repo" => base, "label" => "owner:main"}}
    else []
    end
    {success: true, status: (method == "POST") ? 201 : 200, stdout: JSON.generate(payload), stderr: "", exit_code: 0}
  end
end
