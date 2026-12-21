# frozen_string_literal: true

require "rbconfig"

# Selects the project-bundle (auto) branch of the code under test for every
# test in the including class, and names the checkout sources a child process
# needs to run that code.
module AutoToolchain
  # The monorepo checkout this test tree lives in (ace-coworker/test/support).
  CHECKOUT = File.expand_path("../../..", __dir__)

  class << self
    # $LOAD_PATH entries inside the checkout: the package under test and the
    # sibling sources test_helper.rb selects. A child process given them
    # (-I or RUBYLIB) resolves ace-* packages exactly like the in-process
    # tests; everything else keeps coming from the runner's gem home.
    def source_paths(load_path = $LOAD_PATH)
      load_path.select { |path| path.start_with?("#{CHECKOUT}/") }
    end

    # The environment every CLI child runs with. Children inherit this
    # process's environment — the toolchain AutoToolchain selected and, where
    # the runner provides one, its development bundle — plus this checkout's
    # package sources on RUBYLIB: an exe/ entry loads its own package with
    # require_relative and resolves every other ace-* package the way the
    # in-process tests do. The checkout Gemfile is never selected for them:
    # on the installed toolchain its development dependencies exist nowhere
    # in the inherited gem home, so bin/ binstubs (require "bundler/setup"
    # against the checkout lockfile) cannot start there.
    def child_environment
      {"RUBYLIB" => source_paths.join(File::PATH_SEPARATOR)}
    end

    # The package CLI as a child process: this checkout's exe/ entry run by
    # the test interpreter (see child_environment).
    def cli(name, package: name)
      [RbConfig.ruby, File.join(CHECKOUT, package, "exe", name)].freeze
    end

    # A project-root wrapper for a sibling CLI the production probes prefer
    # over PATH (ace-assign, ace-hitl, ace-nav, ...): the probes select it
    # from the fixture project, and it runs this checkout's exe/ entry from
    # source like every other child, never a stale installed gem or a
    # development binstub.
    def write_project_binstub(bin_dir, name, package: name)
      require "fileutils"
      FileUtils.mkdir_p(bin_dir)
      wrapper = File.join(bin_dir, name)
      File.write(wrapper, <<~SH)
        #!/bin/sh
        exec #{cli(name, package: package).map { |part| "\"#{part}\"" }.join(" ")} "$@"
      SH
      FileUtils.chmod(0o755, wrapper)
    end
  end

  # The production code selects its toolchain branch from the ambient
  # environment: the probes and reporters read Ace::Support::Cli::Toolchain
  # for the ace-assign, ace-hitl and ace-nav executables, the commission
  # orchestrator records the running toolchain in the configs it writes, and
  # the config loader guards a config recorded as installed. The installed
  # test runner (ACE_TOOLCHAIN=installed) restores ACE_TOOLCHAIN=installed as
  # the selected runtime surface of its hermetic children, so a test written
  # for the project-bundle branch would silently exercise the installed
  # branch instead: the installed closure guard refuses the checkout source
  # the package tests load, and the fixture runners model the project
  # binstubs, not installed launchers.
  #
  # Tests of the auto branch include this module and run with
  # ACE_TOOLCHAIN=auto whatever runner executes them. The installed branch
  # keeps its own explicit tests: stubbed Toolchain seams or an explicit
  # ENV["ACE_TOOLCHAIN"] = "installed", which this pin leaves untouched.
  #
  # Lifecycle hooks (not setup/teardown): a test class that forgets `super`
  # in its own setup must not skip the selection.
  def before_setup
    super
    @pinned_ace_toolchain = ENV["ACE_TOOLCHAIN"]
    ENV["ACE_TOOLCHAIN"] = "auto"
  end

  def after_teardown
    if @pinned_ace_toolchain
      ENV["ACE_TOOLCHAIN"] = @pinned_ace_toolchain
    else
      ENV.delete("ACE_TOOLCHAIN")
    end
    super
  end
end
