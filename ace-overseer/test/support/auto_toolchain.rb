# frozen_string_literal: true

# Selects the project-bundle (auto) branch of the code under test for every
# test in the including class, and names the checkout sources a child process
# needs to run that code.
module AutoToolchain
  # The monorepo checkout this test tree lives in (ace-overseer/test/support).
  CHECKOUT = File.expand_path("../../..", __dir__)

  class << self
    # $LOAD_PATH entries inside the checkout: the package under test and the
    # sibling sources test_helper.rb selects. A child process given them
    # (-I or RUBYLIB) resolves ace-* packages exactly like the in-process
    # tests; everything else keeps coming from the runner's gem home.
    def source_paths(load_path = $LOAD_PATH)
      load_path.select { |path| path.start_with?("#{CHECKOUT}/") }
    end
  end

  # The production code selects its toolchain branch from the ambient
  # environment: Ace::Support::Cli::Toolchain reads ENV["ACE_TOOLCHAIN"] and
  # the StartOrchestrator reads its env: argument (ENV by default). The
  # installed test runner (ACE_TOOLCHAIN=installed) restores
  # ACE_TOOLCHAIN=installed as the selected runtime surface of its hermetic
  # children, so a test written for the project-bundle branch would silently
  # exercise the installed branch instead: the installed closure guard
  # refuses the checkout source the package tests load, and the herdr fakes
  # model the project shell, not an installed agent.
  #
  # Tests of the auto branch include this module and run with
  # ACE_TOOLCHAIN=auto whatever runner executes them. The installed branch
  # keeps its own explicit tests: stubbed Toolchain seams or an explicit
  # env: {"ACE_TOOLCHAIN" => "installed"} argument, which this pin leaves
  # untouched.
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
