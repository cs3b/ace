# frozen_string_literal: true

# Minimal RubyGems stub for Spinel-compiled ace binaries.
#
# A compiled binary has no RubyGems: no registry, no installed gems.
# The ace gems reach it through three APIs, and each one answers that:
#   Gem.loaded_specs["gem-name"]           -> nil, so the caller takes its
#                                             source-tree fallback
#   Gem::Specification.each { |spec| ... } -> never yields
#   Gem::Specification.find_all_by_name(n) -> []
# With no registry every caller takes the source-tree fallback, which
# resolves correctly as long as the .rb sources ship beside the binary
# (true for this pilot; embedding defaults for fully standalone
# distribution is a follow-up — see REPORT.md).

module Gem
  class Specification
    def initialize(dir)
      @dir = dir
    end

    def gem_dir
      @dir
    end

    # ace-support-config's package discovery iterates the installed gems
    # inside `rescue StandardError`; a missing method would be a
    # NoMethodError there, so the empty registry is answered, not raised.
    def self.each
    end

    def self.find_all_by_name(*)
      []
    end
  end

  REGISTRY = {}

  def self.loaded_specs
    REGISTRY
  end
end
