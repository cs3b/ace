# frozen_string_literal: true

require_relative "../../test_helper"
require "minitest/mock"
require "tmpdir"
require "ace/test_runner/molecules/input_snapshot"
require "ace/test_runner/molecules/suite_issue_index"

class RecoveryEvidenceTest < Minitest::Test
  def test_source_toolchain_without_a_runner_gem_activation
    specs = Gem.loaded_specs.except("ace-test-runner")
    snapshot = Ace::TestRunner::Molecules::InputSnapshot.new(Dir.pwd, [])
    Gem.stub(:loaded_specs, specs) do
      files = snapshot.send(:toolchain).last.to_h
      assert_match(/\A[a-f0-9]{64}\z/, files.fetch("/exe/ace-test"))
      assert_equal Digest::SHA256.file(File.expand_path("../../../lib/ace/test_runner/molecules/input_snapshot.rb", __dir__)).hexdigest,
        files.fetch("/lib/ace/test_runner/molecules/input_snapshot.rb")
    end
  end

  def test_interrupted_finalization_can_republish_notices_and_index
    Dir.mktmpdir do |directory|
      package = {package: "core", entry_id: "one", success: false, error: "lost worker"}
      summary = {results: [package], execution_id: "test", target: "fast"}
      index = Ace::TestRunner::Molecules::SuiteIssueIndex.new(directory)
      index.save(summary)
      package[:error] = "interrupted"
      index.save(summary.merge(phase: "interrupted"))
      issue = JSON.parse(File.read(File.join(directory, "issues.json"))).fetch("issues").fetch(0)
      assert_equal "interrupted", issue.fetch("title")
      assert_includes File.read(File.join(directory, issue.fetch("path"))), "interrupted"
      assert_empty Dir.glob(File.join(directory, "**/.issue-*"))
    end
  end
end
