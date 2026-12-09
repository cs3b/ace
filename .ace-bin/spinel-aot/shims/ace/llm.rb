# frozen_string_literal: true

# Stubs for ace-llm inside Spinel-compiled ace binaries.
#
# ace-support-config's setup_doctor requires ace-llm lazily to probe LLM
# provider health, so Spinel's whole-program analysis must type these
# names even though ace-llm itself is not compiled in. Every stub raises
# if invoked; the call sites rescue and degrade (`doctor` then reports
# the LLM checks as blockers). A compiled `ace-config doctor` therefore
# cannot answer the provider questions; the answer to that is compiling
# ace-llm too, not widening these stubs.

module Ace
  module LLM
    def self.configuration
      raise "ace-llm unavailable in compiled binary"
    end

    module Molecules
      class ClientRegistry
        def initialize(options = nil)
          raise "ace-llm unavailable in compiled binary"
        end

        def list_providers_with_status
          raise "ace-llm unavailable in compiled binary"
        end

        def available_aliases
          raise "ace-llm unavailable in compiled binary"
        end

        def get_provider(_name)
          raise "ace-llm unavailable in compiled binary"
        end
      end

      class LlmAliasResolver
        def initialize(alias_map: nil, registry: nil)
          raise "ace-llm unavailable in compiled binary"
        end
      end

      class ProviderModelParser
        class ParsedModel
          def invalid?
            true
          end

          def provider
            ""
          end

          def model
            ""
          end

          def error
            "ace-llm unavailable in compiled binary"
          end
        end

        def initialize(alias_resolver: nil, registry: nil)
          raise "ace-llm unavailable in compiled binary"
        end

        def parse(_text)
          ParsedModel.new
        end
      end
    end

    module Models
      class RoleConfig
        def self.from_hash(_hash)
          raise "ace-llm unavailable in compiled binary"
        end

        def candidates_for(_role)
          raise "ace-llm unavailable in compiled binary"
        end
      end
    end
  end
end
