# frozen_string_literal: true

require_relative "../test_helper"

class ModernizeSkillTest < Ace::Handbook::TestCase
  def test_a_fresh_project_can_install_the_packaged_skill_without_a_full_sync
    package = File.expand_path("../..", __dir__)
    spec = Dir.chdir(package) { Gem::Specification.load("ace-handbook.gemspec") }
    assert_includes spec.files, "handbook/skills/as-ace-modernize/SKILL.md"

    Dir.mktmpdir("ace-fresh-project") do |project|
      inventory = Ace::Handbook::Organisms::SkillInventory.new(project_root: project)
      refute_includes inventory.all.map(&:name), "as-ace-modernize"
      syncer = Ace::Handbook::Organisms::ProviderSyncer.new(project_root: project, config: {})
      syncer.sync(skill: "as-ace-modernize")

      skills = File.join(project, ".agents", "skills")
      assert_equal ["as-ace-modernize"], Dir.children(skills)
      projected = File.read(File.join(skills, "as-ace-modernize", "SKILL.md"))
      %w[list show mark finish status].each { |action| assert_includes projected, "ace-config modernize #{action}" }
      refute_includes projected, "wfi://"
    end
  end

  def test_a_narrow_registration_keeps_the_skill_on_later_full_sync
    Dir.mktmpdir("ace-registered-project") do |project|
      syncer = Ace::Handbook::Organisms::ProviderSyncer.new(project_root: project, config: {})
      syncer.sync(skill: "as-ace-modernize")
      sources = File.join(project, ".ace", "nav", "protocols", "skill-sources")
      FileUtils.mkdir_p(sources)
      File.write(File.join(sources, "modernize.yml"), <<~YAML)
        name: ace-handbook
        type: gem
        config:
          relative_path: handbook/skills/as-ace-modernize
          pattern: SKILL.md
      YAML

      result = syncer.sync(provider: "agents").first
      assert_equal 1, result.fetch(:projected_skills)
      assert_equal 0, result.fetch(:updated_files)
      assert_equal 0, result.fetch(:removed_entries)
      assert File.file?(File.join(project, ".agents", "skills", "as-ace-modernize", "SKILL.md"))
    end
  end
end
