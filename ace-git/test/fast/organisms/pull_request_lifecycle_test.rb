# frozen_string_literal: true

require "test_helper"
require "tempfile"
require "ace/git/organisms/pull_request_lifecycle"

module Organisms
  class PullRequestLifecycleTest < AceGitTestCase
    SERVER = Ace::Git::ResolvedServer.new(
      name: "forgejo-lab", provider: :testforge, url: "https://forge.example.com/cs3b/ace"
    )
    FORK_SERVER = Ace::Git::ResolvedServer.new(
      name: "github-public", provider: :testforge2, url: "https://git.example.com/cs3b/ace"
    )

    def setup
      super
      Ace::Git.instance_variable_set(:@config, Ace::Git.config.merge(
        "servers" => [
          {"name" => "forgejo-lab", "provider" => "testforge", "url" => SERVER.url},
          {"name" => "github-public", "provider" => "testforge2", "url" => FORK_SERVER.url, "default" => true}
        ]
      ))
      @calls = []
      @runner = lambda do |args:, timeout: nil, env: nil|
        @calls << args
        {success: true, stdout: "{}", stderr: "", exit_code: 0}
      end
    end

    def teardown
      Ace::Git.reset_config!
      super
    end

    def with_test_providers
      original = snapshot_provider_registry
      Ace::Git::Providers.register(:testforge, RecordingProvider)
      Ace::Git::Providers.register(:testforge2, RecordingProvider)
      yield
    ensure
      restore_provider_registry(original)
    end

    def test_show_with_bare_number_resolves_remote_once
      with_test_providers do
        in_temp_repo_with_remote do
          lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new
          pr = lifecycle.show("25")
          assert_equal 25, pr.number
          assert_equal "forgejo-lab", pr.server_name
        end
      end
    end

    def test_delivery_identity_uses_explicit_repository_context_outside_current_directory
      with_test_providers do
        in_temp_repo_with_remote do
          repo = Dir.pwd
          Dir.chdir(Dir.tmpdir) do
            lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(repo_root: repo)
            assert_equal "forgejo-lab", lifecycle.resolved_identity.fetch("name")
          end
        end
      end
    end

    def test_identifier_delivery_identity_is_exact_and_refuses_before_provider_access
      with_test_providers do
        url = "#{SERVER.url}/pull/25"
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(runner: @runner)
        assert_equal SERVER.to_h.transform_keys(&:to_s).transform_values(&:to_s), lifecycle.resolved_identity(url)
        [ {server_name: "github-public"}, {use_default: true} ].each do |selection|
          assert_raises(Ace::Git::ProviderIdentityMismatchError) do
            Ace::Git::Organisms::PullRequestLifecycle.new(**selection, runner: @runner).resolved_identity(url)
          end
        end
        assert_raises(Ace::Git::AmbiguousRemoteError) { lifecycle.resolved_identity("https://absent.example.com/owner/repo/pull/25") }
        pinned = Ace::Git::Organisms::PullRequestLifecycle.new(resolved_server: SERVER, runner: @runner)
        Ace::Git.instance_variable_set(:@config, Ace::Git.config.merge("servers" => [
          {"name" => "renamed", "provider" => "testforge2", "url" => SERVER.url}]))
        assert_raises(Ace::Git::ProviderIdentityMismatchError) { pinned.resolved_identity(url) }
        Ace::Git.instance_variable_set(:@config, Ace::Git.config.merge("servers" => [
          {"name" => "first", "provider" => "testforge", "url" => SERVER.url},
          {"name" => "second", "provider" => "testforge2", "url" => SERVER.url}]))
        assert_raises(Ace::Git::AmbiguousRemoteError) { lifecycle.resolved_identity(url) }
        assert_empty @calls
      end
    end

    def test_pinned_delivery_identity_rejects_configuration_change_before_write
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab", resolved_server: SERVER,
          runner: @runner)
        Ace::Git.instance_variable_set(:@config, Ace::Git.config.merge("servers" => [
          {"name" => "forgejo-lab", "provider" => "testforge", "url" => FORK_SERVER.url}]))
        assert_raises(Ace::Git::ProviderIdentityMismatchError) do
          lifecycle.create(head_ref: "feature", base_ref: "main", expected_head: "a" * 40, title: "Task")
        end
        assert_empty @calls
      end
    end

    def test_create_reconciliation_is_read_only_and_rejects_wrong_base
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab", runner: @runner)
        matches = lifecycle.reconcile_create(head_repository_url: SERVER.url, head_ref: "feature",
          base_repository_url: SERVER.url, base_ref: "main")
        assert_equal 1, matches.size
        assert_empty @calls
        assert_raises(Ace::Git::ProviderIdentityMismatchError) do
          lifecycle.reconcile_create(head_repository_url: SERVER.url, head_ref: "feature",
            base_repository_url: FORK_SERVER.url, base_ref: "main")
        end
        assert_empty @calls
      end
    end

    def test_ready_never_silently_drops_the_reviewed_base
      with_recovery do |lifecycle, provider, draft, _input|
        options = {expected_head: draft.head_sha, base_ref: draft.base_ref}
        assert_raises(ArgumentError) { lifecycle.ready("25", **options) }
        options[:expected_base] = "b" * 40
        assert_raises(Ace::Git::ProviderUnsupportedCapabilityError) { lifecycle.ready("25", **options) }
        provider.define_singleton_method(:ready_pull_request_at_base) { |**args| args }
        assert_equal options.merge(number: 25), lifecycle.ready("25", **options)
      end
    end

    def test_recovery_retries_only_empty_reads_then_rechecks_the_exact_draft
      with_recovery do |lifecycle, provider, draft, input|
        replies = [[], [draft]]
        provider.stub(:find_open_pull_requests, ->(**) { replies.shift }) do
          provider.stub(:pull_request, draft) { assert_equal draft, lifecycle.recover_draft(**input) }
          assert_empty replies
        end
      end
    end

    def test_recovery_never_creates_on_absence_or_ambiguity
      with_recovery do |lifecycle, provider, draft, input|
        count = 0
        provider.stub(:find_open_pull_requests, ->(**) { count += 1; [] }) do
          assert_raises(Ace::Git::ProviderUnknownOutcomeError) { lifecycle.recover_draft(**input) }
          assert_equal 3, count
        end
        provider.stub(:find_open_pull_requests, [draft, draft.with(number: 26)]) do
          assert_raises(Ace::Git::ProviderConflictingMatchesError) { lifecycle.recover_draft(**input) }
        end
        provider.stub(:find_open_pull_requests, ->(**) { raise Ace::Git::ProviderUnreachableError }) do
          assert_raises(Ace::Git::ProviderUnreachableError) { lifecycle.recover_draft(**input) }
        end
      end
    end

    def test_recovery_rejects_stale_incomplete_and_changed_identity
      with_recovery do |lifecycle, provider, draft, input|
        provider.stub(:find_open_pull_requests, [draft]) do
          [{state: :closed}, {draft: false}, {draft: nil}, {number: 12}, {url: "#{SERVER.url}/pull/19"},
           {head_repository_url: nil}, {head_ref: "elsewhere"}, {base_ref: "elsewhere"},
           {base_repository_url: FORK_SERVER.url}, {head_sha: "b" * 40}].each do |change|
            provider.stub(:pull_request, draft.with(**change)) do
              assert_raises(Ace::Git::Error, change.inspect) { lifecycle.recover_draft(**input) }
            end
          end
        end
      end
    end

    def test_show_with_url_matching_one_server_uses_it_without_selection
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new
        pr = lifecycle.show("https://forge.example.com/cs3b/ace/pull/25")
        assert_equal "forgejo-lab", pr.server_name
      end
    end

    def test_show_with_url_contradicting_explicit_selection_fails_before_mutation
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "github-public")
        error = assert_raises(Ace::Git::ProviderIdentityMismatchError) do
          lifecycle.show("https://forge.example.com/cs3b/ace/pull/25")
        end
        assert_match(/does not match the selected server/, error.message)
        assert_empty @calls, "provider must not be invoked on identity mismatch"
      end
    end

    def test_show_with_ambiguous_owner_repo_requires_explicit_selection
      with_test_providers do
        Ace::Git.instance_variable_set(:@config, Ace::Git.config.merge(
          "servers" => [
            {"name" => "forgejo-lab", "provider" => "testforge", "url" => "https://forge.example.com/cs3b/ace"},
            {"name" => "forgejo-mirror", "provider" => "testforge", "url" => "https://mirror.example.com/cs3b/ace"}
          ]
        ))
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new
        error = assert_raises(Ace::Git::AmbiguousRemoteError) do
          lifecycle.show("cs3b/ace#25")
        end
        assert_match(/matches multiple configured servers/, error.message)

        selected = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-mirror")
        assert_equal "forgejo-mirror", selected.show("cs3b/ace#25").server_name
      end
    end

    def test_review_snapshot_accepts_complete_empty_diff_and_comments
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        snapshot = lifecycle.review_snapshot("25")
        assert_equal "", snapshot.diff
        assert_empty snapshot.files
        assert_empty snapshot.review_evidence.comments
        assert_equal "a" * 40, snapshot.pull_request.head_sha
        assert_equal "b" * 40, snapshot.base_sha
      end
    end

    def test_review_snapshot_rejects_head_change_during_collection
      with_test_providers do
        RecordingProvider.move_head = true
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        assert_raises(Ace::Git::ProviderExpectedHeadConflictError) do
          lifecycle.review_snapshot("25")
        end
      end
    ensure
      RecordingProvider.move_head = false
    end

    def test_review_snapshot_can_skip_comment_collection_explicitly
      with_test_providers do
        RecordingProvider.forbid_comments = true
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        snapshot = lifecycle.review_snapshot("25", include_comments: false)
        assert_empty snapshot.review_evidence.comments
      end
    ensure
      RecordingProvider.forbid_comments = false
    end

    def test_create_without_head_repo_uses_selected_server_repository
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        receipt = lifecycle.create(
          head_ref: "feature", base_ref: "main", expected_head: "a" * 40,
          title: "Add feature", body: "body"
        )
        assert_equal :created, receipt.idempotency
        assert_equal SERVER.url, receipt.pull_request.head_repository_url
        assert_equal SERVER.url, receipt.pull_request.base_repository_url
      end
    end

    def test_create_with_explicit_head_repo_preserves_fork_provenance
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(use_default: true)
        receipt = lifecycle.create(
          head_ref: "feature", head_repository_url: "https://git.example.com/fork/ace",
          base_ref: "main", expected_head: "a" * 40, title: "Fork PR"
        )
        assert_equal "https://git.example.com/fork/ace", receipt.pull_request.head_repository_url
        assert_equal FORK_SERVER.url, receipt.pull_request.base_repository_url
      end
    end

    def test_create_preserves_provider_unknown_outcome
      with_test_providers do
        error = Ace::Git::ProviderUnknownOutcomeError.new("accepted create; reconcile exact fork identity")
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        provider = RecordingProvider.new(server: SERVER)
        lifecycle.stub(:provider_for, provider) do
          provider.stub(:create_pull_request, ->(**) { raise error }) do
            raised = assert_raises(Ace::Git::ProviderUnknownOutcomeError) do
              lifecycle.create(head_ref: "feature", head_repository_url: "https://git.example.com/fork/ace",
                base_ref: "main", expected_head: "a" * 40, title: "Fork PR")
            end
            assert_same error, raised
          end
        end
      end
    end

    def test_create_reads_utf8_body_file_under_ascii_locale
      previous_encoding = Encoding.default_external
      Encoding.default_external = Encoding::US_ASCII
      text = "Review — zażółć"

      Tempfile.create("pr-body") do |file|
        File.binwrite(file.path, text)
        with_test_providers do
          lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
          provider = RecordingProvider.new(server: SERVER)
          received = nil
          lifecycle.stub(:provider_for, provider) do
            provider.stub(:create_pull_request, ->(body:, **) { received = JSON.generate(body) }) do
              lifecycle.create(head_ref: "feature", base_ref: "main", expected_head: "a" * 40,
                title: "Add feature", body_file: file.path)
            end
          end
          assert_equal text, JSON.parse(received)
        end
      end
    ensure
      Encoding.default_external = previous_encoding
    end

    def test_approval_reads_bounded_body_as_utf8_and_rejects_invalid_or_oversized_files
      Tempfile.create("approval-body") do |file|
        with_test_providers do
          lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
          provider = RecordingProvider.new(server: SERVER)
          approve = -> { lifecycle.approve("25", expected_head: "a" * 40, body_file: file.path, correlation: "review-1") }

          File.binwrite(file.path, "Review — zażółć")
          lifecycle.stub(:provider_for, provider) do
            provider.stub(:approve_pull_request, ->(body:, **) { body }) do
              assert_equal "Review — zażółć", approve.call
              File.truncate(file.path, 0)
              assert_equal "", approve.call
            end
          end

          File.binwrite(file.path, "\xFF")
          assert_match(/valid UTF-8/, assert_raises(ArgumentError, &approve).message)

          File.binwrite(file.path, "a" * (64 * 1024) + "—")
          assert_match(/exceeds 65536 bytes/, assert_raises(ArgumentError, &approve).message)
        end
      end
    end

    def test_create_rejects_unreadable_body_file
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        error = assert_raises(ArgumentError) do
          lifecycle.create(
            head_ref: "feature", base_ref: "main", expected_head: "a" * 40,
            title: "t", body_file: "/nonexistent/body.md"
          )
        end
        assert_match(/Body file not found/, error.message)
        assert_empty @calls
      end
    end

    def test_merge_rejects_invalid_and_missing_methods
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: "forgejo-lab")
        assert_raises(ArgumentError) { lifecycle.merge("25", expected_head: "a" * 40, method: "fast-forward") }
        assert_raises(ArgumentError) { lifecycle.merge("25", expected_head: "a" * 40, method: "") }
      end
    end

    def test_selection_flags_are_mutually_exclusive
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(
          server_name: "forgejo-lab", use_default: true
        )
        assert_raises(Ace::Git::ConfigError) { lifecycle.show("25") }
        assert_empty @calls
      end
    end

    private

    def with_recovery
      with_test_providers do
        lifecycle = Ace::Git::Organisms::PullRequestLifecycle.new(server_name: SERVER.name)
        provider = RecordingProvider.new(server: SERVER)
        draft = provider.pull_request(number: 25).with(head_repository_url: SERVER.url, url: "#{SERVER.url}/pull/25")
        input = {head_ref: "feature", base_ref: "main", expected_head: draft.head_sha}
        lifecycle.stub(:provider_for, provider) do
          lifecycle.stub(:sleep, nil) do
            provider.stub(:create_pull_request, ->(**) { flunk "recovery wrote to the forge" }) do
              yield lifecycle, provider, draft, input
            end
          end
        end
      end
    end

    def in_temp_repo_with_remote
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) do
          system("git", "init", "--quiet", "-b", "main", ".")
          system("git", "config", "user.email", "test@example.com")
          system("git", "config", "user.name", "Test")
          system("git", "remote", "add", "origin", "#{SERVER.url}.git")
          yield
        end
      end
    end

    # Minimal provider double returning fixed normalized evidence; the
    # shared @calls runner additionally proves when real commands would run.
    class RecordingProvider < Ace::Git::Providers::Base
      class << self
        attr_accessor :move_head, :forbid_comments
      end
      PR = Ace::Git::ProviderPullRequest.new(
        server_name: "x", number: 25, title: "t", state: :open, head_ref: "feature", body: nil,
        base_ref: "main", head_sha: "a" * 40, author: "u", url: nil, draft: true,
        merged_at: nil, head_repository_url: nil, base_repository_url: nil, merge_commit_sha: nil
      ).freeze

      def pull_request(number:)
        @reads = (@reads || 0) + 1
        Ace::Git::ProviderPullRequest.new(**PR.to_h.merge(
          server_name: server.name, number: number, base_repository_url: server.url,
          head_sha: (self.class.move_head && @reads > 1) ? "c" * 40 : "a" * 40
        ))
      end

      def pull_request_review_details(number:)
        Ace::Git::ProviderReviewDetails.new(
          server_name: server.name, repository_url: server.url,
          pr_number: number, base_sha: "b" * 40, files: []
        )
      end

      def pull_request_diff(number:)
        ""
      end

      def pull_request_review_evidence(number:, expected_head:)
        raise "Comments were fetched" if self.class.forbid_comments
        Ace::Git::ProviderReviewEvidence.new(
          server_name: server.name, repository_url: server.url,
          pr_number: number, head_sha: expected_head, comments: [], reviews: []
        )
      end

      def pull_request_checks(number:, head_sha:)
        []
      end

      def find_open_pull_requests(**selector)
        [pull_request(number: 25)]
      end

      def create_pull_request(head_ref:, head_repository_url:, base_ref:, expected_head:, title:, body: nil, draft: true)
        Ace::Git::ProviderMutationReceipt.new(
          server_name: server.name, operation: :create,
          pull_request: Ace::Git::ProviderPullRequest.new(**PR.to_h.merge(
            server_name: server.name,
            head_repository_url: head_repository_url,
            base_repository_url: server.url
          )),
          idempotency: :created
        )
      end

      def update_pull_request(number:, expected_head:, title: nil, body: nil)
        Ace::Git::ProviderMutationReceipt.new(
          server_name: server.name, operation: :update,
          pull_request: pull_request(number: number), idempotency: nil
        )
      end

      def ready_pull_request(number:, expected_head:)
        Ace::Git::ProviderMutationReceipt.new(
          server_name: server.name, operation: :ready,
          pull_request: pull_request(number: number), idempotency: nil
        )
      end

      def merge_pull_request(number:, expected_head:, method:)
        Ace::Git::ProviderMutationReceipt.new(
          server_name: server.name, operation: :merge,
          pull_request: pull_request(number: number), idempotency: nil
        )
      end
    end
  end
end
