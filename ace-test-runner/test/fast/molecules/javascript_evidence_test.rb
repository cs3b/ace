# frozen_string_literal: true

require_relative "../../test_helper"
require "tmpdir"
require "ace/test_runner/molecules/failure_cards"
require "ace/test_runner/molecules/javascript_scope"
require "ace/test_runner/molecules/repository_scope"
require "ace/test_runner/organisms/test_dispatch"

class JavaScriptEvidenceTest < Minitest::Test
  def test_null_dependency_maps_do_not_hide_node_packages_or_accept_invalid_maps
    Dir.mktmpdir do |dir|
      root = File.realpath(dir)
      manifest = File.join(root, "package.json")
      data = {name: "probe", dependencies: nil, devDependencies: nil, scripts: {test: "node --test"}}
      File.write(manifest, JSON.generate(data))
      inventory = Ace::TestRunner::Molecules::JavaScriptInventory.new(root)
      assert_equal ["node"], inventory.packages.fetch(0).fetch("detected_engines")
      File.write(manifest, JSON.generate(data.merge(scripts: nil, dependencies: [])))
      error = assert_raises(Ace::TestRunner::Error) { Ace::TestRunner::Molecules::JavaScriptInventory.new(root) }
      assert_includes error.message, "dependencies"
    end
  end

  def test_node_is_pinned_to_the_fixture_path
    Dir.mktmpdir do |dir|
      scope = Ace::TestRunner::Molecules::JavaScriptScope.new(nil, {"path" => dir, "name" => "probe"}, {})
      node = File.join(dir, "node")
      File.write(node, "")
      assert_raises(Ace::TestRunner::Error) { scope.node_executable({"PATH" => dir}, dir) }
      File.chmod(0o700, node)
      assert_equal node, scope.node_executable({"PATH" => dir}, dir)
      assert_raises(Ace::TestRunner::Error) { scope.node_executable({}, dir) }
    end
  end

  def test_protected_checkpoint_storage_obeys_suite_then_runner_then_fallback
    root = File.realpath(Dir.pwd)
    dispatch = Ace::TestRunner::Organisms::TestDispatch.new(Struct.new(:root).new(root), {})
    config = {defaults: {report_dir: "runner"}}
    suite = {"test_options" => {"report_dir" => "suite"}}
    assert_equal File.join(root, "suite"), dispatch.send(:protected_report_root, suite, config)
    assert_equal File.join(root, "runner"), dispatch.send(:protected_report_root, {}, config)
    assert_equal File.join(root, ".ace-local/test/reports"), dispatch.send(:protected_report_root, {}, {})
    assert_raises(Ace::TestRunner::Error) { dispatch.send(:protected_report_root, {}, {defaults: {report_dir: []}}) }
  end

  def test_card_links_encode_unicode_and_ignore_traversal_and_markdown
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "issues"))
      evidence = Struct.new(:package, :identity).new("probe", "run")
      cards = Ace::TestRunner::Molecules::FailureCards.new(dir, evidence,
        target: "e2e", environment: Ace::TestRunner::Models::EnvironmentPolicy.new)
      paths = ["artifacts/zrzut ą.png", "artifacts/../outside", "artifacts/fake](link)", "artifacts/%2e%2e"]
      cards.send(:write_card, {id: "F01", path: "issues/F01.md", title: "probe", kind: "case",
        diagnostic: "", cases: [], attachments: paths.map { |path| {path: path, name: "trace"} }})
      card = File.read(File.join(dir, "issues/F01.md"))
      assert_includes card, "../artifacts/zrzut%20%C4%85.png"
      assert_equal 1, card.scan("[trace]").size
    end
  end
end
