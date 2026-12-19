# frozen_string_literal: true

module Ace
  module LLM
    module Models
      # Policy is the versioned project model policy (`llm.policy` in the
      # `.ace` configuration cascade): the single `provider:model` every
      # selector may resolve to, and how planning is done. Pure data with
      # validation; the enforcement that reads it lives in
      # Molecules::ModelPolicy.
      class Policy
        PLANNING_MODES = %w[inline external].freeze
        KEYS = %w[model planning].freeze
        DEFAULT_PLANNING = "external".freeze
        SELECTOR = /\A[a-z][a-z0-9_-]*:[^\s:]+\z/

        attr_reader :provider, :model_id, :planning, :source

        # @param provider [String] CLI provider name (e.g. "pi")
        # @param model_id [String] Model as the provider names it (e.g. "zai/glm-5.4")
        # @param planning [String] "inline" (same-agent planning; no external
        #   planner) or "external"
        # @param source [String, nil] Human-readable location of the policy
        def initialize(provider:, model_id:, planning: DEFAULT_PLANNING, source: nil)
          @provider = provider.to_s.strip.freeze
          @model_id = model_id.to_s.strip.freeze
          @planning = planning.to_s.strip.freeze
          @source = source&.to_s&.freeze
          validate!
        end

        # @param hash [Hash] the `llm.policy` mapping (string or symbol keys)
        # @param source [String, nil] location named in refusals
        # @raise [Ace::LLM::PolicyViolation] on an unknown key or a malformed value
        def self.from_hash(hash, source: nil)
          unless hash.is_a?(Hash)
            raise Ace::LLM::PolicyViolation, "#{location(source)}llm.policy must be a mapping, got #{hash.class}"
          end

          unknown = hash.keys.map(&:to_s) - KEYS
          unless unknown.empty?
            raise Ace::LLM::PolicyViolation,
              "#{location(source)}llm.policy has unknown key '#{unknown.sort.first}' (allowed: #{KEYS.join(', ')})"
          end

          raw_model = hash["model"] || hash[:model]
          unless raw_model.is_a?(String) && raw_model.match?(SELECTOR)
            raise Ace::LLM::PolicyViolation,
              "#{location(source)}llm.policy.model is required as 'provider:model' (got #{raw_model.inspect})"
          end

          provider, model_id = raw_model.split(":", 2)
          planning = hash["planning"] || hash[:planning] || DEFAULT_PLANNING
          unless PLANNING_MODES.include?(planning)
            raise Ace::LLM::PolicyViolation,
              "#{location(source)}llm.policy.planning must be one of: #{PLANNING_MODES.join(', ')} (got #{planning.inspect})"
          end

          new(provider: provider, model_id: model_id, planning: planning, source: source)
        end

        # The policy target as an ace-llm selector without thinking/preset.
        def selector
          "#{provider}:#{model_id}"
        end

        def inline_planning?
          planning == "inline"
        end

        def allows?(candidate_provider, candidate_model)
          candidate_provider.to_s == provider && candidate_model.to_s == model_id
        end

        def to_h
          {"model" => selector, "planning" => planning}.freeze
        end

        private

        def validate!
          if provider.empty? || model_id.empty?
            raise Ace::LLM::PolicyViolation, "#{self.class.location(source)}llm.policy.model is required as 'provider:model'"
          end
          unless PLANNING_MODES.include?(planning)
            raise Ace::LLM::PolicyViolation, "#{self.class.location(source)}llm.policy.planning must be one of: #{PLANNING_MODES.join(', ')}"
          end
        end

        def self.location(source)
          source ? "#{source}: " : ""
        end
      end
    end
  end
end
