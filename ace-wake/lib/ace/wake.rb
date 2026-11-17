# frozen_string_literal: true

require_relative "wake/version"

# The gem retains its ace-wake identity and provides the standalone ace-watch
# runtime plus an optional Pi adapter projected by the standard installers.
module Ace
  module Wake
    def self.gem_version
      Gem::Version.new(VERSION)
    end

    # Absolute path to the published extension tree
    # (handbook/extensions/ace-wake) inside this package — the single
    # copy projected into .pi/extensions. The one source of truth for
    # cross-package tests that execute the extension's JavaScript; no
    # consumer hardcodes the package layout.
    def self.extension_root
      File.expand_path("../../handbook/extensions/ace-wake", __dir__)
    end

    def self.runtime_root
      File.expand_path("../../libexec/ace-watch", __dir__)
    end
  end
end
