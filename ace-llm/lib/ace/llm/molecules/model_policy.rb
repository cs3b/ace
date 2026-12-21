# frozen_string_literal: true

require "shellwords"
require "ace/support/config"
require_relative "../models/policy"
require_relative "provider_model_parser"

module Ace
  module LLM
    module Molecules
      # ModelPolicy enforces the versioned project model policy (`llm.policy`
      # in the `.ace` configuration cascade) at the points where a model is
      # selected: before any provider request or subprocess. A checkout that
      # declares no policy is not enforced; a declared policy is enforced
      # completely (single model, no fallback, planning mode), so a
      # non-compliant configuration refuses instead of silently downgrading.
      #
      # Owners that select a model reuse this molecule instead of duplicating
      # the policy: ace-llm QueryInterface (every query), ace-task plan
      # (inline planning), ace-assign fork execution (forked sessions and
      # planner subtrees) and ace-overseer executor launches.
      class ModelPolicy
        POLICY_KEYS = %w[llm policy].freeze
        FALLBACK_KEYS = %w[llm fallback].freeze
        ROLES_KEYS = %w[llm roles].freeze
        ACTIVE_KEYS = %w[llm providers active].freeze

        class << self
          # Load the policy that governs `root` (default: the current project).
          # The cascade is resolved from `root` so a caller in another
          # checkout (an overseer launching into a worktree) reads the
          # target's own versioned policy, never its own.
          #
          # @param root [String, nil] project root to resolve from
          # @param gem_path [String, nil] gem root supplying the defaults tier
          # @return [ModelPolicy] the policy governing `root` (`declared?` may be false)
          # @raise [Ace::LLM::PolicyViolation] when the declared policy is malformed
          def load(root: nil, gem_path: nil)
            root = File.expand_path(root || Dir.pwd)
            config = Ace::Support::Config.create(
              config_dir: ".ace",
              defaults_dir: ".ace-defaults",
              gem_path: gem_path || ConfigLoader.gem_root,
              start_path: root
            ).resolve_namespace("llm")
            new(config:, root:)
          end

          # Convenience for owners that only need the planning mode: the
          # policy declared for `root`, or nil when none is.
          def for(root: nil)
            load(root: root).policy
          end
        end

        attr_reader :config, :root, :policy

        # @param config [Ace::Support::Config::Models::Config] resolved `llm` namespace for `root`
        # @param root [String] project root the namespace was resolved from
        def initialize(config:, root:)
          @config = config
          @root = File.expand_path(root)
          @policy = declared_policy
        end

        def declared?
          !@policy.nil?
        end

        # Location named in every refusal: the versioned project file plus the
        # key, so the fix is a reviewed configuration change, never a host edit.
        def location
          source = config.source
          source ? "#{source} (llm.policy)" : "#{File.join(root, '.ace', 'llm', 'config.yml')} (llm.policy)"
        end

        # Refuse unless a policy is declared for this checkout. Owners whose
        # launch path must never run on an unpoliced configuration (a prior
        # branch, a resumed assignment) call this first.
        def require!
          raise refusal("no model policy is declared for #{root}; declare llm.policy (model, planning) in the project .ace/llm/config.yml") unless declared?

          self
        end

        # Verify a query before any provider request or subprocess: the
        # resolved target and every role fallback candidate must be the policy
        # model, and fallback must be disabled (configuration, environment and
        # per-call overrides all count).
        #
        # @param selector [String] the caller's selector, for the message
        # @param parse_result [ProviderModelParser::ParseResult] parsed selector
        # @param final_model [String, nil] the model that would execute
        # @param fallback_config [Models::FallbackConfig] merged fallback configuration
        def verify_query!(selector, parse_result, final_model:, fallback_config:)
          return self unless declared?

          verify_targets!(selector, ["#{parse_result.provider}:#{final_model}"] + Array(parse_result.role_fallbacks))
          verify_no_fallback!(selector, fallback_config)

          self
        end

        # Provider arguments are appended after the validated model. Pi
        # also accepts bare flags through the CLI provider's normalizer.
        def verify_cli_args!(arguments)
          return self unless declared? && policy.provider == "pi"

          tokens = Array(arguments).flat_map { |arg| Shellwords.split(arg.to_s) }
          if tokens.any? { |token| /\A(?:--)?(?:provider|models?)(?:=|\z)/.match?(token.strip) }
            raise refusal("provider CLI arguments cannot override #{policy.selector}")
          end
          self
        rescue ArgumentError
          raise refusal("invalid provider CLI arguments")
        end

        # Verify a selector an owner resolves outside QueryInterface (a forked
        # driver session): the role's first available candidate, every
        # remaining candidate and the configured fallback, all before any
        # session starts. Without a declared policy nothing is enforced.
        #
        # @param selector [String] provider:model, alias or role reference
        def verify_selector!(selector)
          return self unless declared?

          parsed = Molecules::ProviderModelParser.new.parse(selector)
          unless parsed.valid?
            raise refusal("#{selector.inspect} is not a selectable model: #{parsed.error}")
          end

          verify_targets!(selector, ["#{parsed.provider}:#{parsed.model}"] + Array(parsed.role_fallbacks))
          verify_no_fallback!(selector, fallback_config)

          self
        end

        # Verify a resolved launch model for a harness that does not go through
        # QueryInterface (a Pi session started directly by a launcher). The
        # harness must be the policy's CLI provider (pi) and vendor/model must
        # be the policy model, as the harness names them (`--model zai/glm-5.4`).
        def verify_launch!(provider:, model:, harness: "pi")
          return self unless declared?

          unless harness.to_s == policy.provider && "#{provider}/#{model}" == policy.model_id
            raise refusal("the resolved launch model is #{harness} #{provider}/#{model}; " \
              "every session must start on #{policy.selector}")
          end

          self
        end

        # Verify that the whole `llm` configuration of this checkout is the
        # policy and nothing else: every role resolves to exactly the policy
        # model as a single candidate, only the policy provider is active and
        # fallback is disabled. A checkout that fails this check would let a
        # nested selection start another model, so launch paths refuse it
        # (no grandfathering of prior branches).
        def verify_project!
          require!

          unless policy.inline_planning?
            raise refusal("llm.policy.planning must be inline (got #{policy.planning.inspect}): " \
              "executor roles plan in their own session; no external planner, no planner subprocess")
          end

          roles.each do |name, raw|
            candidates = Array(raw)
            unless raw.is_a?(Array) && candidates.length == 1
              raise refusal("role '#{name}' must list exactly one candidate (got #{candidates.length}); " \
                "every role resolves to #{policy.selector} only")
            end
            parsed = Molecules::ProviderModelParser.new.parse(candidates.first.to_s)
            unless parsed.valid? && policy.allows?(parsed.provider, parsed.model)
              raise refusal("role '#{name}' selects #{candidates.first.inspect}; every role resolves to #{policy.selector} only")
            end
          end

          active = Array(config.get(*ACTIVE_KEYS))
          unless active == [policy.provider]
            raise refusal("llm.providers.active must be [#{policy.provider}] (got #{active.inspect})")
          end

          unless fallback_config.disabled?
            raise refusal("llm.fallback.enabled must be false (no fallback of any kind)")
          end

          self
        end

        # Verify that a launcher's explicit model arguments carry the policy
        # model, or supply them when the launcher resolved none (a development
        # checkout whose Pi would otherwise start on the user's default model).
        #
        # @param arguments [Array<String>] the launcher's model arguments (e.g. ["--model", "zai/glm-5.4"])
        # @return [Array<String>] arguments that start the policy model
        def launch_arguments(arguments)
          require!

          arguments = Array(arguments)
          if arguments.empty?
            return ["--model", policy.model_id]
          end

          model = model_argument(arguments)
          unless model == policy.model_id && arguments.count { |arg| /\A--(?:provider|models?)(?:=|\z)/.match?(arg) } == 1
            raise refusal("launch arguments #{arguments.inspect} do not start #{policy.selector}")
          end

          arguments
        end

        # The configured fallback plus the environment override a forked child
        # would inherit; a per-call `fallback:` override is checked by the
        # caller that merges it (QueryInterface).
        def fallback_config
          configured = Models::FallbackConfig.from_hash(config.get(*FALLBACK_KEYS))
          override = ENV.fetch("ACE_LLM_FALLBACK_ENABLED", "").to_s.strip.downcase
          return configured if override.empty?

          configured.merge(enabled: override == "true")
        end

        def roles
          roles = config.get(*ROLES_KEYS)
          roles.is_a?(Hash) ? roles : {}
        end

        # The refusal every enforced owner raises (as its own error type):
        # names the policy location so the fix is a reviewed configuration change.
        def refusal(reason)
          Ace::LLM::PolicyViolation.new("model policy #{location}: #{reason}")
        end

        private

        def verify_targets!(selector, targets)
          targets.each do |target|
            parsed = Molecules::ProviderModelParser.new.parse(target)
            unless parsed.valid? && policy.allows?(parsed.provider, parsed.model)
              raise refusal("#{selector.inspect} resolves to #{target.inspect}; " \
                "every model call must run on #{policy.selector} (no other provider or model)")
            end
          end
        end

        def verify_no_fallback!(selector, fallback_config)
          return if fallback_config.disabled?

          raise refusal("fallback is enabled for #{selector.inspect}; the policy allows no fallback " \
            "(llm.fallback.enabled: false, no ACE_LLM_FALLBACK_ENABLED, no fallback: override)")
        end

        def declared_policy
          raw = config.get(*POLICY_KEYS)
          return nil unless raw.is_a?(Hash) && !raw.empty?

          Models::Policy.from_hash(raw, source: location)
        end

        def model_argument(arguments)
          index = arguments.index("--model")
          return arguments[index + 1] if index && arguments[index + 1]

          arguments.filter_map { |argument| argument.delete_prefix("--model=") if argument.start_with?("--model=") }.first
        end
      end
    end
  end
end
