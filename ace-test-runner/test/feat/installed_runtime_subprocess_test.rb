# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "fileutils"
require "json"
require "minitest/mock"
require "ace/support/cli/toolchain"

# Installed-runtime subprocess coverage (the commissioned 0.28.2 defect).
#
# On an installed toolchain the hermetic contract strips ambient GEM_*/BUNDLE_*
# keys from every child. Subprocess test children therefore need the selected
# runtime surface restored explicitly by the fixture environment (never as
# ambient preservation); without it a child cannot resolve bundler or any gem
# and dies before the first test runs ("Activating bundler failed").
#
# This test exercises THIS source tree's fixture builder and spawns a real
# subprocess test child (plain minitest, resolving its gems through the
# restored runtime surface) inside the sanitized fixture environment. The
# installed runtime refuses booting ACE itself from a checkout (Runner
# verify_loaded!), so the child here is the test process the runner would
# launch - the same spawn contract TestExecutor applies, minus the runner
# wrapper that only a published release can provide.
class InstalledRuntimeSubprocessTest < Minitest::Test
  def setup
    @original_dir = Dir.pwd
    load_checkout_runner_source
  end

  def teardown
    Dir.chdir(@original_dir) if Dir.pwd != @original_dir
  end

  def test_installed_fixture_environment_restores_runtime_surface_for_subprocess_children
    skip "covers the installed runtime subprocess path; this runner booted from a checkout" unless installed_runtime?

    observed_path = File.join(Dir.mktmpdir("t286-observed"), "observed.json")
    parent_env = {
      "PATH" => ENV["PATH"],
      "LANG" => ENV["LANG"],
      "TMPDIR" => Dir.tmpdir,
      "HOME" => "/nonexistent/probe-home",
      "ACE_TOOLCHAIN" => "installed",
      "LAB_SOCKET" => "/tmp/lab-poison.sock",
      "ACE_RUNTIME_ENDPOINT" => "http://10.9.8.7:9999",
      "ANTHROPIC_API_KEY" => "poison-key",
      "HTTP_PROXY" => "http://10.9.8.7:1"
    }

    fixture = nil
    Ace::Support::Cli::Toolchain.stub(:installed?, true) do
      fixture = Ace::TestRunner::Molecules::FixtureEnvironment.new(
        policy: Ace::TestRunner::Models::EnvironmentPolicy.new,
        parent_env: parent_env
      ).build
    end

    begin
      env = fixture.env

      assert_equal "installed", env["ACE_TOOLCHAIN"]
      assert_equal Gem.dir, env["GEM_HOME"]
      assert_equal Gem.path.join(File::PATH_SEPARATOR), env["GEM_PATH"]
      assert env["PATH"].start_with?(Gem.bindir), "runtime tools must lead PATH"
      refute env.key?("LAB_SOCKET")
      refute env.key?("ANTHROPIC_API_KEY")
      refute env.key?("HTTP_PROXY")
      refute env.key?("BUNDLE_GEMFILE")
      assert env["HOME"].start_with?(fixture.root), "HOME must be fixture-owned"

      stdout, stderr, status = Open3.capture3(
        env, RbConfig.ruby, "-e", probe_script(observed_path),
        chdir: Dir.tmpdir, unsetenv_others: true
      )

      assert status.success?, "probe child died before running tests:\n#{stdout}#{stderr}"

      observed = JSON.parse(File.read(observed_path))
      assert_equal "installed", observed.fetch("ace_toolchain")
      assert_equal Gem.dir, observed.fetch("gem_home")
      assert_equal Gem.path.join(File::PATH_SEPARATOR), observed.fetch("gem_path")
      assert observed.fetch("home").start_with?(fixture.root), "child HOME escaped the fixture"
      assert_empty observed.fetch("poison_keys"), "ambient configuration leaked to the child"
      assert observed.fetch("toolchain_gem_loaded"), "child could not resolve gems from the runtime surface"
    ensure
      fixture.cleanup
      FileUtils.rm_f(observed_path)
    end
  end

  private

  # Ruby feature matching keeps the first-loaded definition live: in-process
  # mode on an installed runtime boots the published runner first. Load this
  # checkout's fixture contract explicitly so the spawn below exercises this
  # source tree's surface restoration, not the published copy.
  def load_checkout_runner_source
    root = File.expand_path("../..", __dir__)
    load File.join(root, "lib/ace/test_runner/models/environment_policy.rb")
    load File.join(root, "lib/ace/test_runner/atoms/environment_sanitizer.rb")
    load File.join(root, "lib/ace/test_runner/molecules/fixture_environment.rb")
  end

  def installed_runtime?
    spec = Gem.loaded_specs["ace-test-runner"]
    spec && Ace::Support::Cli::Toolchain.installed_spec?(spec)
  end

  # The child is the deterministic test process the runner would spawn: it
  # resolves minitest and the toolchain gem through the restored runtime gem
  # surface, observes its environment, and reports JSON - no bundler, no
  # ambient state.
  def probe_script(observed_path)
    <<~RUBY
      require "json"
      require "minitest/autorun"
      require "tmpdir"

      observed = {
        "home" => ENV["HOME"],
        "ace_toolchain" => ENV["ACE_TOOLCHAIN"],
        "gem_home" => ENV["GEM_HOME"],
        "gem_path" => ENV["GEM_PATH"],
        "poison_keys" => ENV.keys.grep(/\\A(LAB_|ACE_RUNTIME|ANTHROPIC_|HTTP_PROXY|BUNDLE_GEMFILE)/).sort,
        "toolchain_gem_loaded" => begin
          require "ace/support/cli/toolchain"
          true
        rescue LoadError
          false
        end
      }
      File.write(#{observed_path.inspect}, JSON.generate(observed))

      class ProbeChildTest < Minitest::Test
        def test_child_runs_with_restored_runtime_surface
          assert Ace::Support::Cli::Toolchain.installed?,
            "child must stay on the installed toolchain"
          assert ENV["HOME"].start_with?(Dir.tmpdir), "HOME is not fixture-owned"
          assert_equal "installed", ENV["ACE_TOOLCHAIN"]
        end
      end
    RUBY
  end
end
