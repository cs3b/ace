# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/bundle/organisms/context_proposal"

class ContextProposalTest < AceTestCase
  Invalid = Ace::Bundle::PresetLoadError
  Map = Ace::Bundle::Organisms::ContextBundle
  Project = ".ace/bundle/presets/project.md"

  def setup
    @root = File.realpath(Dir.mktmpdir("proposal"))
    @proposal = Ace::Bundle::Organisms::ContextProposal.new(root: @root)
    write(Project, "---\nbundle:\n  sections:\n    rules:\n      files: [rules.md]\n---\n")
    write("rules.md", "PROJECT_ONLY")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_static_inventory_explains_what_is_and_is_not_carried_forward
    write(Project, <<~MD)
      ---
      bundle:
        sections:
          rules:
            files: [rules.md, "docs/*.md", "task://secret", outside.md, "missing.md"]
            content: INLINE_SECRET
            presets: [danger]
            commands: ["touch EXECUTED", "echo SECRET"]
      ---
      BODY_SECRET
    MD
    File.symlink("/etc/hosts", File.join(@root, "outside.md"))
    write("AGENTS.md", "GUIDANCE_SECRET")
    write("docs/tools.md", "TOOLS_SECRET")
    write("package.json", '{"workspaces":{"packages":["apps/*","../*","**"]}}')
    write("lib-a/lib-a.gemspec", "raise :never_load")
    write("apps/README.md", "not a workspace")
    write("apps/.DS_Store", "")
    write("apps/a/package.json", "{}")
    write("apps/a/README.md", "MODULE_SECRET")
    Ace::Core::Atoms::CommandExecutor.stub(:execute, ->(*) { flunk "command" }) do
      report = proposal
      assert_equal %w[AGENTS.md rules.md], report.dig("draft", "bundle", "sections", "core", "files")
      assert_equal "#{Project}#sections.rules.files[1]", report["rules"].last["from"]
      assert_equal "core.files", report["rules"].last["to"]
      modules = report.dig("draft", "bundle", "map", "modules")
      assert_equal ["lib-a/lib-a.gemspec"], modules.dig("workspace:lib-a", "links")
      assert_equal ["docs/tools.md"], modules.dig("documentation", "links")
      assert_equal %w[apps/a/package.json apps/a/README.md], modules.dig("workspace:apps/a", "links")
      gaps = report["gaps"].join("\n")
      %w[files[2] files[3] files[4] files[5] content presets commands[1] commands[2] body workspace].each do |key|
        assert_includes gaps, key
      end
      refute_match(/SECRET|EXECUTED|PROJECT_ONLY/, @proposal.render + report.to_json)
      assert_includes @proposal.render, "draft:"
      refute_predicate Map.new(root: @root), :configured?
      write(Map::MAP, YAML.dump(report.fetch("draft")))
      plan = Map.new(root: @root).load(paths: %w[apps/a/src/index.ts lib-a/lib/version.rb docs/tools.md],
        preview: true).metadata.fetch(:context)
      assert_equal %w[workspace:apps/a workspace:lib-a documentation], plan[:paths].map { |item| item[:owners].fetch(0) }
      assert_equal %w[AGENTS.md rules.md], plan[:files].map { |entry| entry[:path] }
    end
  end

  def test_missing_and_placeholder_base_do_not_discard_project_rules
    [nil, "TODO: edit me"].each do |placeholder|
      write(Project.sub("project.", "project-base."), "---\nbundle:\n  sections:\n    intro:\n      content: '#{placeholder}'\n---\n") if placeholder
      report = proposal
      assert_match(/placeholder/, report["gaps"].join) if placeholder
      write(Map::MAP, YAML.dump(report.fetch("draft")))
      assert_includes Map.new(root: @root).load.content, "PROJECT_ONLY"
      assert_match(/already active/, assert_raises(Invalid) { proposal }.message)
      File.unlink(File.join(@root, "rules.md"))
      assert_match(/rules.md/, assert_raises(Invalid) { proposal }.message)
      assert_raises(Invalid) { Map.new(root: @root).load }
      File.unlink(File.join(@root, Map::MAP))
      write("rules.md", "PROJECT_ONLY")
    end
  end

  def test_unsupported_legacy_metadata_is_a_gap_without_enabling_yaml_aliases
    write("AGENTS.md", "Always required")
    write(Project.sub("project.", "project-base."), File.read(File.join(@root, Project)))
    ["date: 2026-12-19", "base: &base {}\nother: *base"].each do |header|
      write(Project, "---\n#{header}\nbundle: {}\n---\n")
      report = proposal
      assert_includes report["gaps"].join, "#{Project}: review unsupported frontmatter"
      assert_equal %w[AGENTS.md rules.md], report.dig("draft", "bundle", "sections", "core", "files")
      assert_includes @proposal.render, "draft:"
    end
  end

  def test_invalid_configuration_is_not_absence
    write(Map::MAP, "bundle: {}")
    assert_match(/bundle.map/, assert_raises(Invalid) { proposal }.message)
    File.unlink(File.join(@root, Map::MAP))
    write(Project, "---\nbundle: {}\nbundle: {}\n---\n")
    assert_match(/Duplicate/, assert_raises(Invalid) { proposal }.message)
    File.unlink(File.join(@root, Project))
    File.symlink("/etc/hosts", File.join(@root, Project))
    assert_raises(Invalid) { proposal }
  end

  private

  def proposal
    JSON.parse(@proposal.render(format: "json"))
  end

  def write(path, content)
    file = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, content)
  end
end
