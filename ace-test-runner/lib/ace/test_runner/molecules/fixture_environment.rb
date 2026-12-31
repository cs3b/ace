# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "ace/support/cli/toolchain"

module Ace
  module TestRunner
    module Molecules
      # Builds a launch-ready hermetic environment for deterministic test children.
      #
      # The fixture environment:
      # - starts from the sanitized allowlisted base (Atoms::EnvironmentSanitizer)
      # - replaces HOME and XDG locations with test-owned directories
      # - restores the selected installed runtime surface (explicit overrides,
      #   never ambient preservation)
      # - applies explicit fixture overrides after sanitization
      # - validates required explicit configuration, naming missing keys not values
      #
      # Cleanup owns only the temporary root created here; the parent home,
      # project directories, and system temp locations are never touched.
      class FixtureEnvironment
        attr_reader :policy, :root, :env

        def initialize(policy:, parent_env:, root_factory: Dir.method(:mktmpdir))
          @policy = policy
          @parent_env = parent_env
          @root_factory = root_factory
          @root = nil
          @env = nil
        end

        # Build the fixture environment. Returns self for chaining.
        # A failed build cleans up the temporary root it created before raising.
        def build
          @root = @root_factory.call("ace-test-fixture-")
          @env = build_environment
          self
        rescue StandardError
          cleanup
          raise
        end

        # Remove the test-owned fixture root. Safe to call multiple times.
        def cleanup
          return unless @root

          FileUtils.remove_entry(@root) if File.exist?(@root)
          @root = nil
          @env = nil
        end

        private

        def build_environment
          env = Atoms::EnvironmentSanitizer.sanitize(@parent_env, @policy)
          env["MT_NO_AUTORUN"] = "1"
          apply_fixture_homes(env)
          apply_selected_runtime_surface(env)
          @policy.overrides.each { |key, value| env[key] = value }
          validate_required_keys!(env)
          env
        end

        # On an installed toolchain the runner itself resolves gems through an
        # explicit dependency home (GEM_HOME/GEM_PATH). The hermetic contract
        # strips ambient GEM_*/BUNDLE_* keys from children, so without an
        # explicit surface a child cannot resolve bundler or any gem and dies
        # before the first test runs. Restore the selected runtime as explicit
        # overrides derived from the running toolchain's Gem environment:
        # deterministic per runtime, credential-free, applied after
        # sanitization - never as ambient preservation (which stays rejected).
        # Per-fixture configuration overrides remain more specific and win.
        # Keys the policy REQUIRES stay runner-unprovided: a required key names
        # fixture configuration the package demands explicitly, so requiring
        # GEM_HOME/GEM_PATH/ACE_TOOLCHAIN still fails setup naming the key
        # unless the package itself overrides it. PATH is a preserved toolchain
        # key, not a dependency-home selector, so it is always restored.
        def apply_selected_runtime_surface(env)
          return unless Ace::Support::Cli::Toolchain.installed?

          required = @policy.required_keys
          env["ACE_TOOLCHAIN"] = "installed" unless required.include?("ACE_TOOLCHAIN")
          unless required.include?("GEM_HOME")
            env["GEM_HOME"] = Gem.dir
          end
          unless required.include?("GEM_PATH")
            env["GEM_PATH"] = Gem.path.join(File::PATH_SEPARATOR)
          end
          path_entries = [Gem.bindir, File.dirname(Gem.ruby),
            *env["PATH"].to_s.split(File::PATH_SEPARATOR)].compact.uniq
          env["PATH"] = path_entries.join(File::PATH_SEPARATOR)
        end

        def apply_fixture_homes(env)
          home = File.join(@root, "home")
          config_home = File.join(home, ".config")
          cache_home = File.join(home, ".cache")
          data_home = File.join(home, ".local", "share")

          [home, config_home, cache_home, data_home].each { |dir| FileUtils.mkdir_p(dir) }

          @policy.fixture_home_keys.each do |key|
            env[key] = case key
            when "HOME" then home
            when "XDG_CONFIG_HOME" then config_home
            when "XDG_CACHE_HOME" then cache_home
            when "XDG_DATA_HOME" then data_home
            end
          end
        end

        def validate_required_keys!(env)
          missing = @policy.required_keys.select { |key| env[key].to_s.empty? }
          return if missing.empty?

          raise EnvironmentSetupError,
            "Missing required fixture environment for deterministic test mode: #{missing.join(", ")}." \
            " Supply the listed keys via runner configuration environment.overrides."
        end
      end
    end
  end
end
