# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/bundle/molecules/context_selector"
require "tmpdir"

class ContextSelectorTest < AceTestCase
  Selector = Ace::Bundle::Molecules::ContextSelector
  Invalid = Ace::Bundle::PresetLoadError

  def setup
    @root = Dir.mktmpdir("context-map")
    @modules = {
      "menu" => {
        "description" => "Menu", "paths" => ["apps/menu/**", "styles/*.css"],
        "links" => ["docs/menu.md"], "required" => ["baseline", "menu"],
        "views" => {"ui" => ["styles"], "tests" => ["code", "checks"]}, "runtime" => ["shared"]
      },
      "web" => {
        "description" => "Site", "paths" => ["apps/www/**", "styles/**"],
        "views" => {"ui" => ["styles", "pages"]}, "publication" => ["shared"]
      },
      "shared" => {
        "description" => "Common", "paths" => ["lib/**"], "contracts" => ["lib/api/**"],
        "required" => ["common"]
      }
    }
    @map = {"required" => ["intro", "baseline"], "modules" => @modules}
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_default_is_base_and_navigation_without_opening_manifests_or_links
    @modules["menu"]["manifest"] = "missing/package.json"
    result = selector.select
    assert_equal %w[intro baseline], result[:sections]
    assert_equal @modules.keys, result[:omitted]
    assert_empty result[:selected]
    assert_empty result[:paths]
    assert_empty result[:duplicates]
    assert_equal @modules.keys, result[:navigation].map { |mod| mod[:id] }
    assert_equal({id: "menu", description: "Menu", paths: ["apps/menu/**", "styles/*.css"],
                  links: ["docs/menu.md"], contracts: [], views: %w[ui tests]}, result[:navigation].first)
    assert_equal ["lib/api/**"], result[:navigation].last[:contracts]
  end

  def test_combines_explicit_modules_and_all_owners_with_stable_reasons_and_sections
    result = selector.select(modules: %w[shared menu menu],
      paths: ["./apps/menu//ui/button.ts", "styles/site.css", "styles/site.css", "unknown"], view: "ui")
    assert_equal [
      {path: "apps/menu/ui/button.ts", owners: ["menu"], status: "owned"},
      {path: "styles/site.css", owners: %w[menu web], status: "ambiguous"},
      {path: "unknown", owners: [], status: "unowned"}
    ], result[:paths]
    assert_equal ["explicit", "path: apps/menu/ui/button.ts", "path: styles/site.css"], result[:selected]["menu"]
    assert_equal ["path: styles/site.css"], result[:selected]["web"]
    assert_equal ["explicit"], result[:selected]["shared"]
    assert_equal %w[intro baseline menu styles pages common], result[:sections]
    assert_equal %w[baseline styles], result[:duplicates]
    assert_empty result[:omitted]
  end

  def test_view_alone_and_explicit_targets_have_different_scopes
    instance = selector
    ui = instance.select(view: "ui")
    assert_equal({"menu" => ["view: ui"], "web" => ["view: ui"]}, ui[:selected])
    assert_equal ["shared"], ui[:omitted]
    assert_equal %w[intro baseline menu code checks], instance.select(view: "tests")[:sections]
    assert_equal %w[intro baseline menu], instance.select(modules: ["menu"])[:sections]
    assert_equal %w[intro baseline common], instance.select(modules: ["shared"], view: "ui")[:sections]
    assert_equal %w[intro baseline], instance.select(paths: ["README.md"], view: "ui")[:sections]
    assert_equal %w[intro baseline], instance.select[:sections]
  end

  def test_path_globs_match_nested_and_hidden_files_without_crossing_boundaries
    paths = ["styles/sub/a.css", "styles/.dark.css", "apps\\menu\\sub\\file", "apps/menus/other"]
    assert_equal [["web"], %w[menu web], ["menu"], []], selector.select(paths: paths)[:paths].map { |p| p[:owners] }
  end

  def test_only_owned_contract_changes_add_immediate_runtime_and_publication_consumers
    @modules["other"] = {"description" => "Indirect", "paths" => ["other/**"], "runtime" => ["menu"]}
    @modules["shared"]["contracts"] << "other/**"
    instance = selector
    assert_equal ["other"], instance.select(paths: ["other/a"])[:selected].keys
    assert_equal ["shared"], instance.select(paths: ["lib/normal.rb"])[:selected].keys
    assert_equal ["shared"], instance.select(modules: ["shared"])[:selected].keys
    result = instance.select(paths: ["lib/api/v1/item", "lib/api/v2/item"])
    assert_equal ["runtime: shared"], result[:selected]["menu"]
    assert_equal ["publication: shared"], result[:selected]["web"]
    assert_equal ["other"], result[:omitted]
  end

  def test_workspace_package_name_matches_direct_dependencies_without_running_scripts
    manifest("shared", "name" => "@demo/core", "scripts" => {"postinstall" => "touch #{@root}/ran"})
    manifest("menu", "name" => "menu-app", "dependencies" => {"@demo/core" => "workspace:*"})
    manifest("web", "peerDependencies" => {"@demo/core" => "^1.0"})
    @modules["web"].delete("publication")
    @modules["other"] = {"description" => "Indirect", "paths" => ["other/**"]}
    manifest("other", "devDependencies" => {"menu-app" => "*"})
    instance = selector
    result = instance.select(paths: ["lib/api/events.ts"])
    assert_equal ["runtime: shared", "dependency: @demo/core"], result[:selected]["menu"]
    assert_equal ["dependency: @demo/core"], result[:selected]["web"]
    assert_equal ["other"], result[:omitted]
    refute File.exist?(File.join(@root, "ran"))
    File.unlink(File.join(@root, "web/package.json"))
    assert_equal ["shared"], instance.select(paths: ["lib/private.ts"])[:selected].keys
    error = assert_raises(Invalid) { instance.select(paths: ["lib/api/events.ts"]) }
    assert_includes error.message, "web/package.json"
  end

  def test_rejects_malformed_or_oversized_manifest_before_selection
    path = manifest("shared", "name" => "core")
    ["{", "[]", '{"dependencies":[]}', '{"name":false}', " " * Selector::MANIFEST_LIMIT + "{}"].each do |body|
      File.write(path, body)
      error = assert_raises(Invalid) { selector.select(paths: ["lib/api/v1"]) }
      assert_includes error.message, "shared/package.json"
    end
  end

  def test_rejects_traversal_and_manifest_symlinks_outside_the_root
    ["../escape", "/absolute", "a/../b", "C:\\outside", ".", "x\0y"].each do |path|
      assert_raises(Invalid) { selector.select(paths: [path]) }
    end
    ["../package.json", "other.json", "/tmp/package.json"].each do |path|
      @modules["shared"]["manifest"] = path
      assert_raises(Invalid) { selector }
    end
    Dir.mktmpdir do |outside|
      File.write(File.join(outside, "package.json"), '{"name":"outside"}')
      File.symlink(outside, File.join(@root, "alias"))
      @modules["shared"]["manifest"] = "alias/package.json"
      assert_raises(Invalid) { selector.select(paths: ["lib/api/v1"]) }
    end
  end

  def test_rejects_unknown_references_and_invalid_shapes_including_unselected_modules
    [nil, [], {}, @map.merge("required" => []), @map.merge("modules" => []), @map.merge("typo" => [])].each do |map|
      assert_raises(Invalid) { Selector.new(map, root: @root).select }
    end
    [{modules: ["absent"]}, {modules: "menu"}, {paths: [nil]}, {view: "missing"}].each do |options|
      assert_raises(Invalid) { selector.select(**options) }
    end
    bad_values = {"paths" => [], "required" => [" "], "views" => {"ui" => "body"}, "description" => 3,
                  "runtime" => ["absent"], "publication" => nil, "links" => ["../file"], "unknown" => true}
    bad_values.each do |key, value|
      @modules["broken"] = @modules["menu"].merge(key => value)
      assert_raises(Invalid, key) { selector.select(modules: ["menu"]) }
    end
  end

  private

  def selector
    Selector.new(@map, root: @root)
  end

  def manifest(id, data)
    @modules[id]["manifest"] = "#{id}/package.json"
    FileUtils.mkdir_p(File.join(@root, id))
    path = File.join(@root, id, "package.json")
    File.write(path, JSON.generate(data))
    path
  end
end
