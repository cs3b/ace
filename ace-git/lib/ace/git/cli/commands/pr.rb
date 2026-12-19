# frozen_string_literal: true

require "json"
require "ace/support/cli"

module Ace
  module Git
    module CLI
      module Commands
        # Forge-neutral pull request lifecycle commands.
        #
        # Every subcommand accepts `--server NAME` / `--default-server`
        # (mutually exclusive; remote resolution when neither is given) and
        # `--format json`. Success output carries the resolved server,
        # provider, and exact PR identity; failures exit nonzero with the
        # classified provider error and never claim success. JSON failures
        # put the error category and message on stdout so machine callers
        # can parse the classification; text goes to stderr via the runner.
        module Pr
          # Shared plumbing for all pr subcommands.
          class BaseCommand < Ace::Support::Cli::Command
            include Ace::Support::Cli::Base

            option :server, type: :string, desc: "Explicit configured forge server name"
            option :default_server, type: :boolean, desc: "Use the configured default forge server"
            option :remote, type: :string, desc: "Git remote used for server resolution when nothing is selected"
            option :format, type: :string, default: "text", desc: "Output format: text, json"

            ERROR_CATEGORIES = {
              "ProviderAuthenticationError" => "authentication",
              "ProviderUnreachableError" => "unreachable",
              "ProviderMalformedOutputError" => "malformed",
              "ProviderObjectNotFoundError" => "not_found",
              "ProviderCliMissingError" => "cli_missing",
              "ProviderIdentityMismatchError" => "identity_mismatch",
              "ProviderConflictingMatchesError" => "conflicting_matches",
              "ProviderExpectedHeadConflictError" => "expected_head_conflict",
              "ProviderUnsupportedCapabilityError" => "unsupported_capability",
              "ProviderUnknownOutcomeError" => "unknown_outcome"
            }.freeze

            private

            def lifecycle(options)
              Organisms::PullRequestLifecycle.new(
                server_name: options[:server],
                use_default: options[:default_server] == true,
                remote_name: options[:remote]
              )
            end

            def render_evidence(options, header: nil, **fields)
              if options[:format] == "json"
                puts JSON.pretty_generate(fields)
              else
                puts header if header
                fields.each do |label, value|
                  next if value.nil?

                  puts "#{label.to_s.tr("_", "-")}: #{format_value(value)}"
                end
              end
            end

            # JSON mode keeps the classified failure parseable on stdout;
            # the human-readable line still reaches stderr through the
            # raised Cli::Error with a nonzero exit.
            def render_failure(options, error)
              return unless options[:format] == "json"

              puts JSON.pretty_generate(
                error: {category: ERROR_CATEGORIES.fetch(error.class.name.split("::").last, "error"),
                        message: error.message}
              )
            end

            def format_value(value)
              case value
              when Hash
                value.compact.map { |key, nested| "#{key}=#{nested}" }.join(" ")
              else
                value.to_s
              end
            end

            def emit_receipt(options, operation, receipt)
              pr = receipt.pull_request
              render_evidence(
                options,
                header: "#{operation} PR ##{pr.number} on #{receipt.server_name}",
                server: receipt.server_name,
                operation: receipt.operation,
                idempotency: receipt.idempotency,
                number: pr.number,
                url: pr.url,
                title: pr.title,
                state: pr.state,
                draft: pr.draft,
                head: pr.head_sha,
                head_ref: pr.head_ref,
                head_repository: pr.head_repository_url,
                base_ref: pr.base_ref,
                base_repository: pr.base_repository_url,
                merge_commit: pr.merge_commit_sha
              )
            end

            def emit_pr(options, pr)
              render_evidence(
                options,
                header: "PR ##{pr.number} on #{pr.server_name}",
                server: pr.server_name,
                number: pr.number,
                url: pr.url,
                title: pr.title,
                author: pr.author,
                state: pr.state,
                draft: pr.draft,
                head: pr.head_sha,
                head_ref: pr.head_ref,
                head_repository: pr.head_repository_url,
                base_ref: pr.base_ref,
                base_repository: pr.base_repository_url,
                merge_commit: pr.merge_commit_sha,
                **(options[:with_body] ? {body: pr.body} : {})
              )
            end
          end

          # `ace-git pr show ID`
          class Show < BaseCommand
            desc "Show normalized pull request evidence"

            argument :identifier, required: true, desc: "PR number, owner/repo#number, or URL"
            option :with_body, type: :boolean, desc: "Include the remote description in the output"

            def call(identifier:, **options)
              emit_pr(options, lifecycle(options).show(identifier))
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          class BranchCommand < BaseCommand
            option :head, type: :string, required: true, desc: "Source branch/ref"
            option :head_repo, type: :string, desc: "Source repository URL (fork); defaults to the base repository"
            option :base, type: :string, required: true, desc: "Base branch/ref"
            option :expected_head, type: :string, required: true, desc: "Exact SHA the pushed source ref must resolve to"
          end

          class Reconcile < BranchCommand
            desc "Read an exact open draft after an uncertain create, without sending a mutation"

            def call(head:, base:, expected_head:, **options)
              pr = lifecycle(options).recover_draft(head_ref: head, base_ref: base,
                head_repository_url: options[:head_repo], expected_head: expected_head)
              emit_pr(options, pr)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          # `ace-git pr create --head REF --head-repo URL --base REF --expected-head SHA --title TEXT [--body-file PATH] [--draft]`
          class Create < BranchCommand
            desc "Create a pull request once (default draft). Recover with pr reconcile"

            option :title, type: :string, required: true, desc: "Pull request title"
            option :body_file, type: :string, desc: "Path to the pull request body text"
            option :draft, type: :boolean, default: true, desc: "Create as draft when the provider supports it"

            def call(head:, base:, expected_head:, title:, **options)
              receipt = lifecycle(options).create(
                head_ref: head,
                head_repository_url: options[:head_repo],
                base_ref: base,
                expected_head: expected_head,
                title: title,
                body_file: options[:body_file],
                draft: options[:draft] != false
              )
              emit_receipt(options, "created", receipt)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          # `ace-git pr update ID --expected-head SHA [--title TEXT] [--body-file PATH]`
          class Update < BaseCommand
            desc "Update pull request title/body after head verification"

            argument :identifier, required: true, desc: "PR number, owner/repo#number, or URL"
            option :expected_head, type: :string, required: true, desc: "Exact SHA the PR head must still be"
            option :title, type: :string, desc: "New title"
            option :body_file, type: :string, desc: "Path to the new body text"

            def call(identifier:, expected_head:, **options)
              receipt = lifecycle(options).update(
                identifier,
                expected_head: expected_head,
                title: options[:title],
                body_file: options[:body_file]
              )
              emit_receipt(options, "updated", receipt)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          # `ace-git pr ready ID --expected-head SHA`
          class Ready < BaseCommand
            desc "Mark a draft pull request ready for review"

            argument :identifier, required: true, desc: "PR number, owner/repo#number, or URL"
            option :expected_head, type: :string, required: true, desc: "Exact SHA the PR head must still be"
            option :base, type: :string, desc: "Reviewed target branch (requires --expected-base)"
            option :expected_base, type: :string, desc: "Reviewed base SHA (requires --base)"

            def call(identifier:, expected_head:, **options)
              receipt = lifecycle(options).ready(identifier, expected_head: expected_head,
                base_ref: options[:base], expected_base: options[:expected_base])
              emit_receipt(options, "readied", receipt)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          class Approve < BaseCommand
            desc "Publish a formal approval under the configured reviewer identity"
            argument :identifier, required: true, desc: "PR number, owner/repo#number, or URL"
            option :expected_head, type: :string, required: true, desc: "Exact accepted head SHA"
            option :body_file, type: :string, required: true, desc: "Accepted review report file"
            option :correlation, type: :string, required: true, desc: "Stable approval publication identity"

            def call(identifier:, expected_head:, body_file:, correlation:, **options)
              result = lifecycle(options).approve(identifier, expected_head: expected_head,
                body_file: body_file, correlation: correlation)
              render_evidence(options, header: "Formal approval confirmed", **result.to_h)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          class Approval < BaseCommand
            desc "Read and verify an effective exact-head approval without mutation"
            argument :identifier, required: true, desc: "PR number, owner/repo#number, or URL"
            option :expected_head, type: :string, required: true, desc: "Exact accepted head SHA"
            option :review_id, type: :integer, required: true, desc: "Review ID from the approval receipt"

            def call(identifier:, expected_head:, review_id:, **options)
              result = lifecycle(options).approval(identifier, expected_head: expected_head, review_id: review_id)
              render_evidence(options, header: "Formal approval verified", **result.to_h)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end

          # `ace-git pr merge ID --expected-head SHA --method squash|merge|rebase`
          class Merge < BaseCommand
            desc "Merge with provider-side expected-head enforcement; no default method"

            argument :identifier, required: true, desc: "PR number, owner/repo#number, or URL"
            option :expected_head, type: :string, required: true, desc: "Exact SHA enforced by the provider"
            option :method, type: :string, required: true, desc: "Merge method: squash, merge, rebase"

            def call(identifier:, expected_head:, method:, **options)
              receipt = lifecycle(options).merge(identifier, expected_head: expected_head, method: method)
              emit_receipt(options, "merged", receipt)
            rescue Ace::Git::Error, ArgumentError => e
              render_failure(options, e)
              raise Ace::Support::Cli::Error.new(e.message)
            end
          end
        end
      end
    end
  end
end
