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
    with_runtime_dependencies { check_subprocess_environment }
  end

  def test_inner_fixture_contract_supersedes_the_released_0282_worker_only_preservation
    with_runtime_dependencies { check_inner_environment }
  end

  private

  # In a checkout Bundler resolves ace-support-cli as a path dependency.
  # Give the unbundled child an isolated RubyGems copy of that exact library.
  # Installed runs exercise the actual selected gem paths unchanged.
  def with_runtime_dependencies
    return yield if installed_runtime?

    spec = Gem.loaded_specs.fetch("ace-support-cli")
    Dir.mktmpdir("ace-child-gems") do |home|
      directory = File.join(home, "gems", spec.full_name)
      FileUtils.mkdir_p([directory, File.join(home, "specifications")])
      FileUtils.cp_r(File.join(spec.full_gem_path, "lib"), directory)
      File.write(File.join(home, "specifications", spec.spec_name), spec.to_ruby)
      Gem.stub(:path, [File.realpath(home), *Gem.path]) { yield }
    end
  end

  def check_subprocess_environment
    observed_dir = Dir.mktmpdir("t286-observed")
    observed_path = File.join(observed_dir, "observed.json")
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
    begin
      Ace::Support::Cli::Toolchain.stub(:installed?, true) do
        fixture = Ace::TestRunner::Molecules::FixtureEnvironment.new(
          policy: Ace::TestRunner::Models::EnvironmentPolicy.new,
          parent_env: parent_env
        ).build
      end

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
      fixture&.cleanup
      FileUtils.rm_rf(observed_dir) if defined?(observed_dir) && observed_dir
    end
  end

  def check_inner_environment
    # origin/main acb22a288 (released in ace-test-runner 0.28.2) restores the
    # selected runtime for suite workers only and asserts, in
    # test_installed_suite_worker_uses_selected_runtime_without_loading_project_gemfile,
    # that the inner fixture environment for a worker's own test children
    # carries NO ACE_TOOLCHAIN/GEM_HOME/GEM_PATH. The host factual correction
    # on 8yf.t.1al supersedes that contract for installed runtimes: every
    # hermetic child needs the restored surface, otherwise it dies on bundler
    # activation before the first test runs. This pins the corrected contract
    # in the exact conflict scenario - a suite-worker child (runtime surface
    # restored by the suite monitor) builds the inner fixture for its own
    # test children - so the merge-time reconciliation with main replaces the
    # upstream assertion instead of re-introducing it.
    observed_dir = nil
    worker_fixture = nil
    begin
      observed_dir = Dir.mktmpdir("t286-inner")
      inner_observed = File.join(observed_dir, "inner.json")
      poison_env = {
        "LAB_SOCKET" => "/tmp/lab-poison.sock",
        "ACE_RUNTIME_ENDPOINT" => "http://10.9.8.7:9999",
        "ANTHROPIC_API_KEY" => "poison-key",
        "BUNDLE_GEMFILE" => "/nonexistent/Gemfile"
      }

      Ace::Support::Cli::Toolchain.stub(:installed?, true) do
        worker_fixture = Ace::TestRunner::Molecules::FixtureEnvironment.new(
          policy: Ace::TestRunner::Models::EnvironmentPolicy.new,
          parent_env: ENV.to_h.merge(poison_env)
        ).build
      end

      worker_env = worker_fixture.env
      assert_equal "installed", worker_env["ACE_TOOLCHAIN"]
      assert_equal Gem.dir, worker_env["GEM_HOME"]
      poison_env.each_key { |key| refute worker_env.key?(key), "#{key} leaked into the worker env" }

      stdout, stderr, status = Open3.capture3(
        worker_env, RbConfig.ruby, "-e", inner_fixture_probe_script(inner_observed),
        chdir: Dir.tmpdir, unsetenv_others: true
      )
      assert status.success?, "worker child died before building the inner fixture:\n#{stdout}#{stderr}"

      inner = JSON.parse(File.read(inner_observed))
      assert_equal "installed", inner.fetch("ace_toolchain"),
        "inner fixture must carry the restored runtime surface (supersedes the 0.28.2 no-GEM_HOME assertion)"
      assert_equal Gem.dir, inner.fetch("gem_home"),
        "inner fixture must carry the restored GEM_HOME (supersedes the 0.28.2 no-GEM_HOME assertion)"
      assert_equal Gem.path.join(File::PATH_SEPARATOR), inner.fetch("gem_path")
      assert_empty inner.fetch("poison_keys"), "ambient configuration leaked through the worker into the inner fixture"
      assert inner.fetch("home").start_with?(Dir.tmpdir), "inner fixture HOME is not fixture-owned"
    ensure
      worker_fixture&.cleanup
      FileUtils.rm_rf(observed_dir) if observed_dir
    end
  end

  # Ruby feature matching keeps the first-loaded definition live: in-process
  # mode on an installed runtime boots the published runner first. Load this
  # checkout's fixture contract explicitly so the spawn below exercises this
  # source tree's surface restoration, not the published copy.
  # Ordering assumption: these loads re-open shared constants for the rest of
  # a direct-mode batch, so files relying on their own definition-liveness
  # guards must not run after this one in the same process; ace-test executes
  # each feat file as its own subprocess child, keeping the loads scoped here.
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

  # Runs inside the suite-worker child: builds the inner fixture environment
  # for the worker's own test children (default policy, no overrides) from
  # the inherited, runtime-surfaced worker env and reports the resulting
  # surface as JSON.
  def inner_fixture_probe_script(observed_path)
    checkout_root = File.expand_path("../..", __dir__)
    <<~RUBY
      require "json"
      require "tmpdir"
      require "ace/support/cli/toolchain"
      Ace::Support::Cli::Toolchain.verify_loaded!
      module Ace
        module TestRunner
          class Error < StandardError; end
        end
      end
      load #{File.join(checkout_root, "lib/ace/test_runner/models/environment_policy.rb").inspect}
      load #{File.join(checkout_root, "lib/ace/test_runner/atoms/environment_sanitizer.rb").inspect}
      load #{File.join(checkout_root, "lib/ace/test_runner/molecules/fixture_environment.rb").inspect}

      fixture = Ace::TestRunner::Molecules::FixtureEnvironment.new(
        policy: Ace::TestRunner::Models::EnvironmentPolicy.new,
        parent_env: ENV.to_h
      ).build
      env = fixture.env
      observed = {
        "ace_toolchain" => env["ACE_TOOLCHAIN"],
        "gem_home" => env["GEM_HOME"],
        "gem_path" => env["GEM_PATH"],
        "home" => env["HOME"],
        "poison_keys" => env.keys.grep(/\\A(LAB_|ACE_RUNTIME|ANTHROPIC_|HTTP_PROXY|BUNDLE_GEMFILE)/).sort
      }
      File.write(#{observed_path.inspect}, JSON.generate(observed))
      fixture.cleanup
    RUBY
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
          Ace::Support::Cli::Toolchain.verify_loaded!
          Ace::Support::Cli::Toolchain.installed_spec?(Gem.loaded_specs.fetch("ace-support-cli"))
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
