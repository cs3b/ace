# frozen_string_literal: true

require_relative "../../test_helper"
require "tmpdir"

class ContextBundleTest < AceTestCase
  Loader = Ace::Bundle::Organisms::ContextBundle
  Invalid = Ace::Bundle::PresetLoadError
  Executor = Ace::Core::Atoms::CommandExecutor

  def setup
    @root = File.realpath(Dir.mktmpdir("mapped-project"))
    @config = File.join(@root, Loader::MAP)
    FileUtils.mkdir_p(File.dirname(@config))
    File.write(File.join(@root, "rules.md"), "Résultat\n")
    File.symlink("rules.md", File.join(@root, "same.md"))
    @sections = {
      "base" => {"files" => %w[rules.md same.md], "commands" => ["show-state", "show-state"]},
      "other" => {"files" => ["absent.md"], "commands" => ["never-run"]}
    }
    @map = {"required" => ["base"], "modules" => {
      "other" => {"paths" => ["src/**"], "description" => "Optional", "links" => ["missing-link.md"],
                  "views" => {"ui" => ["other"]}}
    }}
    configure
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_required_files_share_map_dedup_validation_and_preview
    File.write(File.join(@root, "extra.md"), "secret body")
    data = loader.load(required_files: %w[same.md extra.md], preview: true)
    assert_equal %w[rules.md extra.md], data.files.map { |file| file[:path] }
    refute_includes data.content, "secret body"
    assert_raises(Invalid) { loader.load(required_files: ["../escape"], preview: true) }
    assert_raises(Invalid) { loader.load(required_files: "extra.md", preview: true) }
    assert_raises(Invalid) { loader.load(required_files: ["missing"], preview: true) }
  end

  def test_preview_reads_only_metadata_even_for_selected_files
    reader = Ace::Core::Atoms::FileReader
    reader.stub(:read, ->(*) { flunk "read source" }) do
      Executor.stub(:execute, ->(*) { flunk "ran command" }) do
        data = loader.load(preview: true, format: "json")
        refute_match(/Résultat|show-state|never-run|absent\.md/, data.content)
        plan = JSON.parse(data.content)
        assert_equal 2, plan["duplicates"].size
        assert_equal "Résultat\n".bytesize, plan["source_bytes"]
        assert_nil plan.fetch("commands").first.fetch("bytes")
        assert_equal ["missing-link.md"], plan["navigation"].first["unavailable_links"]
        assert_equal ["ui"], plan["navigation"].first["views"]
      end
    end
  end

  def test_expansion_requires_permission_and_deduplicates_before_execution
    assert_raises(Invalid) { loader.load }
    calls = []
    run = lambda do |command, **kwargs|
      calls << [command, kwargs]
      {success: true, stdout: "Łódź".b}
    end
    Executor.stub(:execute, run) do
      data = loader(allow_commands: true, timeout: 7).load(format: "json")
      plan = JSON.parse(data.content)
      assert_equal [["show-state", {cwd: @root, timeout: 7}]], calls
      assert_equal "Łódź".bytesize, plan["command_bytes"]
      assert_equal data.content.bytesize, data.metadata[:bytes]
      assert_equal ["Résultat\n"], plan["files"].map { |file| file["content"] }
    end
  end

  def test_invalid_or_missing_selected_files_abort_before_any_command
    File.symlink(File.expand_path(__FILE__), File.join(@root, "outside.md"))
    File.binwrite(File.join(@root, "binary.md"), "a\0b")
    File.binwrite(File.join(@root, "invalid.md"), "\xff")
    Executor.stub(:execute, ->(*) { flunk "ran command" }) do
      %w[absent.md ../escape outside.md binary.md invalid.md task://foo /etc/hosts].each do |path|
        @sections["other"]["files"] = [path]
        configure
        error = assert_raises(Invalid) { loader(allow_commands: true).load(view: "ui") }
        assert_includes error.message, path
      end
      assert_raises(Invalid) { loader(max_size: 1).load(preview: true) }
    end
  end

  def test_invalid_config_cannot_widen_selection_or_drop_requirements
    [nil, "bundle: {}\nbundle: {}", "---\n---\n", "bundle: !ruby/object:Object {}", "bundle: ["].each do |input|
      File.write(@config, input.to_s)
      assert loader.configured?
      assert_raises(Invalid) { loader.load(preview: true) }
    end
    @sections["other"] = {"unrecognized" => ["oops"]}
    configure
    assert_raises(Invalid) { loader.load(preview: true) }
    @sections.delete("other")
    configure
    assert_includes assert_raises(Invalid) { loader.load(preview: true) }.message, "other"
    File.unlink(@config)
    refute loader.configured?
    File.symlink("missing", @config)
    assert loader.configured?
    assert_raises(Invalid) { loader.load(preview: true) }
  end

  def test_merge_keys_cannot_replace_required_sections_or_sources
    ["bundle: {map: {required: [base], modules: {}, <<: {required: [other]}}, sections: {}}",
      "bundle: {sections: {base: {files: [rules.md], <<: {files: [other.md]}}}}"].each do |yaml|
      File.write(@config, yaml)
      assert_includes assert_raises(Invalid) { loader.load(preview: true) }.message, "merge keys"
    end
  end

  def test_home_settings_do_not_activate_a_project_map
    Dir.stub(:home, @root) { refute loader.configured? }
  end

  def test_unsuccessful_or_incomplete_command_output_is_never_delivered
    [{success: false, exit_code: 3}, {success: false, error: "timeout"},
      {success: true, stdout: "partial", warning: "truncated"}, {success: true, stdout: "\xff".b}].each do |result|
      Executor.stub(:execute, result) do
        error = assert_raises(Invalid) { loader(allow_commands: true).load }
        assert_includes error.message, "command 1 in base"
      end
    end
  end

  private

  def configure
    File.write(@config, YAML.dump({"bundle" => {"map" => @map, "sections" => @sections}}))
  end

  def loader(**options)
    Loader.new(root: @root, **options)
  end
end
