# frozen_string_literal: true

# Selects the project-bundle (auto) branch of the code under test for every
# test in the including class.
#
# The lab molecules and organisms select their toolchain branch from the
# ambient environment: the extension provisioner converges root-owned,
# root-controlled projections and refuses user-controlled ancestors under
# ACE_TOOLCHAIN=installed, the readiness verifier re-derives the same
# root-control checks and resolves ace-nav through the installed launcher,
# and the install/prepare organisms compose both. The installed test runner
# (ACE_TOOLCHAIN=installed) restores ACE_TOOLCHAIN=installed as the selected
# runtime surface of its hermetic children, so a test written for the
# project-bundle branch would silently exercise the installed branch instead
# and fail on the fixture's user-owned temporary directories, or on the
# installed closure guard refusing the checkout source the package tests
# load.
#
# Tests of the auto branch include this module and run with
# ACE_TOOLCHAIN=auto whatever runner executes them. The installed branch
# keeps its own explicit tests: an explicit ENV["ACE_TOOLCHAIN"] =
# "installed" set inside the test (restored in its ensure), or stubbed
# Toolchain seams, which this pin leaves untouched.
#
# Lifecycle hooks (not setup/teardown): a test class that forgets `super`
# in its own setup must not skip the selection.
module AutoToolchain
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
