# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "fileutils"
require "json"
require "minitest/mock"
require "rubygems/package"

# Operational/project separation contract (acceptance evidence, overseer gate
# on task 8yf.t.286): project tests must resolve their OWN development/test
# dependencies even when those dependencies are absent from the operational
# release - through explicit per-fixture GEM_*/BUNDLE_* overrides applied
# after sanitization. Ambient GEM_*/BUNDLE_* preservation stays rejected and
# sanitization is not weakened: the child receives ONLY the explicit override
# values, never the ambient ones.
#
# This test builds a real pure-Ruby gem (unique name and version absent from
# every operational release), installs it into a fixture-owned dependency
# home, and proves a hermetic project-test child resolves and executes
# against it while the ambient surface stays stripped.
class FixtureDependencyResolutionTest < Minitest::Test
  DEP_NAME = "t286-fixture-only"
  DEP_VERSION = "0.0.1"
  DEP_MARK = "resolved-from-fixture-home-0.0.1"

  def setup
    @original_dir = Dir.pwd
    load_checkout_runner_source
  end

  def teardown
    Dir.chdir(@original_dir) if Dir.pwd != @original_dir
  end

  def test_project_test_children_resolve_own_dependencies_absent_from_the_operational_release
    Dir.mktmpdir("t286-dep-evidence") do |root|
      dep_home = build_fixture_dependency_home(File.realpath(root))

      # The dependency must be absent from the surface this runtime selected:
      # it exists only in the fixture-owned dependency home.
      release_gem_dirs = Gem.path.flat_map { |dir| Dir.glob(File.join(dir, "gems", "#{DEP_NAME}-*")) }
      assert_empty release_gem_dirs,
        "#{DEP_NAME} must be absent from the operational release surface (found: #{release_gem_dirs})"

      poison = {
        "HOME" => "/nonexistent/dep-probe-home",
        "GEM_HOME" => "/poison/ambient-gems",
        "GEM_PATH" => "/poison/ambient-gems",
        "BUNDLE_GEMFILE" => "/poison/Gemfile",
        "LAB_SOCKET" => "/tmp/lab-poison.sock",
        "ACE_RUNTIME_ENDPOINT" => "http://10.9.8.7:9999",
        "ANTHROPIC_API_KEY" => "poison-key"
      }
      runtime_gem_path = Gem.path.join(File::PATH_SEPARATOR)
      policy = Ace::TestRunner::Models::EnvironmentPolicy.from_config(
        "overrides" => {
          "GEM_HOME" => dep_home,
          "GEM_PATH" => [dep_home, runtime_gem_path].join(File::PATH_SEPARATOR)
        }
      )

      fixture = nil
      Ace::Support::Cli::Toolchain.stub(:installed?, true) do
        fixture = Ace::TestRunner::Molecules::FixtureEnvironment.new(
          policy: policy, parent_env: ENV.to_h.merge(poison)
        ).build
      end

      begin
        env = fixture.env

        # Explicit per-fixture overrides win over the restored runtime surface:
        assert_equal dep_home, env["GEM_HOME"],
          "project dependency home must win over the restored runtime gem home"
        assert_equal [dep_home, runtime_gem_path].join(File::PATH_SEPARATOR), env["GEM_PATH"],
          "project dependency home must lead the child gem path, selected runtime appended"

        # Ambient preservation stays rejected - only override values appear:
        refute env.key?("BUNDLE_GEMFILE"), "ambient bundler project selection leaked"
        refute_equal poison.fetch("GEM_HOME"), env["GEM_HOME"]
        refute_equal poison.fetch("GEM_PATH"), env["GEM_PATH"]
        refute env.key?("LAB_SOCKET")
        refute env.key?("ACE_RUNTIME_ENDPOINT")
        refute env.key?("ANTHROPIC_API_KEY")

        # Non-overridden parts of the corrected runtime surface survive:
        assert_equal "installed", env["ACE_TOOLCHAIN"]
        assert env["PATH"].start_with?(Gem.bindir), "runtime tools must still lead PATH"
        assert env["HOME"].start_with?(fixture.root), "HOME must stay fixture-owned"

        observed_path = File.join(root, "dep-observed.json")
        stdout, stderr, status = Open3.capture3(
          env, RbConfig.ruby, "-e", probe_script(observed_path),
          chdir: root, unsetenv_others: true
        )
        assert status.success?, "project-test child died before running tests:\n#{stdout}#{stderr}"

        observed = JSON.parse(File.read(observed_path))
        assert_equal DEP_MARK, observed.fetch("dep_mark"),
          "child did not execute against the fixture-only dependency"
        assert_equal DEP_VERSION, observed.fetch("dep_version")
        assert observed.fetch("dep_gem_path").start_with?(dep_home),
          "dependency resolved outside the fixture-owned dependency home: #{observed.fetch("dep_gem_path")}"
        assert_equal dep_home, observed.fetch("gem_home")
        assert_empty observed.fetch("poison_keys"),
          "ambient configuration leaked to the project-test child"
      ensure
        fixture&.cleanup
      end
    end
  end

  private

  # Ruby feature matching keeps the first-loaded definition live: on an
  # installed runtime in direct mode the booted published runner wins, so
  # load this checkout's fixture contract explicitly - the override
  # precedence under test is this tree's.
  # Ordering assumption: these loads re-open shared constants for the rest of
  # a direct-mode batch; ace-test executes each feat file as its own
  # subprocess child, keeping the loads scoped to this file.
  def load_checkout_runner_source
    root = File.expand_path("../..", __dir__)
    load File.join(root, "lib/ace/test_runner/models/environment_policy.rb")
    load File.join(root, "lib/ace/test_runner/atoms/environment_sanitizer.rb")
    load File.join(root, "lib/ace/test_runner/molecules/fixture_environment.rb")
  end

  # Build a real pure-Ruby gem in-process (no network, local-only install)
  # into a fixture-owned dependency home, in an isolated child process so the
  # running test's own gem state stays untouched.
  def build_fixture_dependency_home(root)
    gem_src = File.join(root, "gem-src")
    FileUtils.mkdir_p(File.join(gem_src, "lib", "t286"))
    File.write(File.join(gem_src, "lib", "t286", "fixture_only.rb"), <<~RUBY)
      module T286
        FIXTURE_ONLY_MARK = "#{DEP_MARK}"
      end
    RUBY
    spec_source = <<~SPEC
      Gem::Specification.new do |spec|
        spec.name = #{DEP_NAME.inspect}
        spec.version = #{DEP_VERSION.inspect}
        spec.authors = ["ace-review-fixture"]
        spec.summary = "Fixture-only dependency absent from every operational release"
        spec.files = ["lib/t286/fixture_only.rb"]
      end
    SPEC
    File.write(File.join(gem_src, "t286-fixture-only.gemspec"), spec_source)

    spec = Gem::Specification.load(File.join(gem_src, "t286-fixture-only.gemspec"))
    gem_file = Dir.chdir(gem_src) { Gem::Package.build(spec) }
    built_gem = File.join(root, gem_file)
    FileUtils.mv(File.join(gem_src, gem_file), built_gem)

    dep_home = File.join(root, "dep-home")
    install_env = {
      "PATH" => ENV["PATH"],
      "HOME" => root,
      "TMPDIR" => Dir.tmpdir
    }
    install_output, install_status = Open3.capture2e(
      install_env, Gem.ruby, "-S", "gem", "install", "--local", built_gem,
      "--install-dir", dep_home, chdir: root, unsetenv_others: true
    )
    assert install_status.success?,
      "local install into the fixture dependency home failed:\n#{install_output}"

    dep_home
  end

  # The child is the project-test process the runner would spawn: it
  # version-pins and requires the fixture-only dependency (absent from the
  # operational release), runs a minitest assertion against it, and reports
  # its resolution surface as JSON - no bundler, no ambient state.
  def probe_script(observed_path)
    <<~RUBY
      require "json"
      require "minitest/autorun"

      gem #{DEP_NAME.inspect}, #{DEP_VERSION.inspect}
      require "t286/fixture_only"
      spec = Gem::Specification.find_by_name(#{DEP_NAME.inspect}, #{DEP_VERSION.inspect})

      observed = {
        "dep_mark" => T286::FIXTURE_ONLY_MARK,
        "dep_version" => spec.version.to_s,
        "dep_gem_path" => spec.full_gem_path,
        "gem_home" => ENV["GEM_HOME"],
        "poison_keys" => ENV.keys.grep(/\\A(LAB_|ACE_RUNTIME|ANTHROPIC_|HTTP_PROXY|BUNDLE_GEMFILE)/).sort
      }
      File.write(#{observed_path.inspect}, JSON.generate(observed))

      class ProbeProjectDependencyTest < Minitest::Test
        def test_project_test_resolves_own_dependency_from_fixture_home
          assert_equal #{DEP_MARK.inspect}, T286::FIXTURE_ONLY_MARK
          refute_equal "/poison/ambient-gems", ENV["GEM_HOME"],
            "ambient GEM_HOME reached the project-test child"
        end
      end
    RUBY
  end
end
