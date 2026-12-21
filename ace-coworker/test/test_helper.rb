# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

%w[
  ace-assign
  ace-git-worktree
  ace-hitl
  ace-nav
  ace-task
  ace-support-config
  ace-support-core
  ace-support-fs
  ace-support-items
  ace-support-nav
  ace-support-test-helpers
].each do |gem_name|
  gem_path = File.expand_path("../../#{gem_name}/lib", __dir__)
  $LOAD_PATH.unshift(gem_path) if Dir.exist?(gem_path)
end

require "ace/coworker"
require "ace/coworker/cli"

require "minitest/autorun"
require "ace/test_support"
require_relative "support/auto_toolchain"

# Every test in this package exercises the project-bundle (auto) branch:
# in-process CLI runs and probes load this checkout's package and sibling
# sources, which the installed runner's closure guard refuses. The base
# class selects that branch for the whole tree; the installed branch keeps
# its explicit tests (see AutoToolchain).
class AceCoworkerTestCase < AceTestCase
  include AutoToolchain

  def setup
    super
    Ace::Coworker.reset_config!
  end
end
