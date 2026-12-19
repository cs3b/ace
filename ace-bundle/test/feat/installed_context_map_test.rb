# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/installed_task_consumer"

class InstalledContextMapTest < AceTestCase
  def test_installed_bundle_selects_before_evaluating_project_inputs
    Dir.mktmpdir("ace-context-consumer") do |root|
      @consumer = InstalledTaskConsumer.new(root)
      write(".ace/bundle/presets/project.md", <<~MD)
        ---
        bundle:
          sections:
            legacy:
              files: [legacy.md]
        ---
      MD
      write("legacy.md", "FULL_PROJECT_BODY")
      write("Gemfile", "")
      write("../.ace/bundle/context.yml", "bundle: {}")
      assert_includes render("--onboard"), "FULL_PROJECT_BODY"

      check_proposal
      write("project", "SHADOW_BODY")
      assert_includes render("--onboard"), "FULL_PROJECT_BODY"
      File.unlink(project_path("project"))
      check_rejected_inputs
      create_mapped_project
      check_rejected_inputs
      project = render("project")
      assert_includes project, "FULL_PROJECT_BODY"
      refute_includes project, "RULES_BODY"

      check_project_boundary
      check_menu_preview
      check_changed_paths
      refute_path_exists project_path("base-ran")
      refute_path_exists project_path("admin-ran")

      onboarding = render("--onboard")
      assert_includes onboarding, "RULES_BODY"
      assert_includes onboarding, "Menu website"
      assert_includes onboarding, "Admin console"
      assert_includes onboarding, "Shared library"
      assert_path_exists project_path("base-ran")
      refute_match(/FULL_PROJECT_BODY|MENU_BODY|UI_BODY|ADMIN_BODY|SHARED_BODY|LINK_BODY|UNRELATED_BODY/, onboarding)
      refute_path_exists project_path("admin-ran")

      menu = render("--module", "menu", "--view", "ui")
      %w[RULES_BODY MENU_BODY UI_BODY].each { |body| assert_equal 1, menu.scan(body).size, body }
      refute_match(/FULL_PROJECT_BODY|ADMIN_BODY|SHARED_BODY|LINK_BODY|UNRELATED_BODY/, menu)
      refute_path_exists project_path("admin-ran")
      refute_path_exists project_path("unrelated-ran")

      File.unlink(project_path("docs/menu.md"), project_path("base-ran"))
      output, status = @consumer.run("ace-bundle", "--module", "menu", "--output", "stdio")
      refute status.success?, output
      assert_includes output, "docs/menu.md"
      refute_includes output, "FULL_PROJECT_BODY"
      write(".ace/bundle/context.yml", "bundle: {}")
      output, status = @consumer.run("ace-bundle", "--onboard", "--output", "stdio")
      refute status.success?
      assert_includes output, "bundle.map"
      refute_includes output, "FULL_PROJECT_BODY"
      refute_path_exists project_path("base-ran")
    end
  end

  private

  def check_proposal
    map = project_path(".ace/bundle/context.yml")
    base = ".ace/bundle/presets/project-base.md"
    [false, true].each do |starter|
      if starter
        write(base, File.read(File.join(@consumer.installed_path("ace-bundle"), ".ace-defaults/bundle/presets/project-base.md")))
      end
      report = JSON.parse(success("--propose-map", "--format", "json"))
      assert_equal ["legacy.md"], report.dig("draft", "bundle", "sections", "core", "files")
      assert_includes report["gaps"].join, "placeholder" if starter
      refute_path_exists map
      assert_includes render("--onboard"), "FULL_PROJECT_BODY"
      # Only the disposable consumer simulates approval and writes the reviewed map.
      File.write(map, YAML.dump(report.fetch("draft")))
      assert_includes render("--onboard"), "FULL_PROJECT_BODY"
      File.unlink(map)
    end
    write(base, "---\nbundle:\n  sections:\n    bad:\n      commands: [touch base-ran]\n---\n")
    output = success("--propose-map")
    assert_includes output, "bad.commands[1]"
    refute_includes output, "touch base-ran"
    refute_path_exists project_path("base-ran")
    File.unlink(project_path(base))
  end

  def check_rejected_inputs
    [%w[--propose-map --mapping protected], %w[--propose-map project], %w[--propose-map --preview],
      %w[--propose-map --output .ace/bundle/context.yml], %w[--preview --list-presets], %w[--onboard task://abc], %w[--preview -p project],
      %w[--preview --mapping protected], %w[--preview --output cache]].each do |args|
      output, status = @consumer.run("ace-bundle", *args)
      refute status.success?, args.inspect
      refute_match(/_BODY|base-ran|admin-ran/, output)
    end
  end

  def check_menu_preview
    plan = preview("--module", "menu", "--view", "ui")
    assert_equal ["menu"], plan.fetch("selected").keys
    refute_empty plan.fetch("selected").fetch("menu")
    assert_equal %w[admin shared], plan.fetch("omitted").sort
    assert_equal %w[base menu-docs menu-ui], plan.fetch("sections").sort
    navigation = plan.fetch("navigation").to_h { |item| [item.fetch("id"), item] }
    assert_equal %w[admin menu shared], navigation.keys.sort
    assert_equal ["docs/link.md"], navigation.fetch("menu").fetch("links")
    assert_equal %w[RULES.md docs/menu.md docs/ui.md], plan.fetch("files").map { |file| file.fetch("path") }.sort
    assert_equal 1, plan.fetch("duplicates").size
    plan.fetch("files").each do |file|
      assert_equal File.size(project_path(file.fetch("path"))), file.fetch("bytes")
    end
    commands = plan.fetch("commands")
    assert_equal ["base"], commands.map { |command| command.fetch("section") }
    assert_nil commands.first.fetch("bytes")
  end

  def check_project_boundary
    FileUtils.mkdir_p(project_path(".git"))
    write("apps/menu/.ace/bundle/context.yml", "bundle: {}")
    output, status = @consumer.run("ace-bundle", "--preview", cwd: project_path("apps/menu"))
    assert status.success?, output
    assert_includes output, "Menu website"
    assert_empty preview("--changed", "docs/a,apps/admin/x").fetch("selected")
    [%w[--module menu,admin], ["--view", "ui", "--changed", ""]].each do |args|
      output, status = @consumer.run("ace-bundle", *args)
      refute status.success?, output
    end
  end

  def check_changed_paths
    local = preview("--changed", "packages/shared/util.ts")
    assert_equal ["shared"], local.fetch("selected").keys

    # Menu depends on the shared package. Admin consumes it only at publication time.
    paths = %w[packages/shared/util.ts packages/shared/api.ts]
    changed = preview("--changed", paths.first, "--changed", paths.last)
    assert_equal paths.sort, changed.fetch("paths").map { |item| item.fetch("path") }.sort
    changed.fetch("paths").each do |item|
      assert_equal "owned", item.fetch("status")
      assert_equal ["shared"], item.fetch("owners")
    end
    assert_equal %w[admin menu shared], changed.fetch("selected").keys.sort
    changed.fetch("selected").each_value { |reasons| refute_empty reasons }
  end

  def preview(*args)
    output = success(*args, "--preview", "--format", "json")
    refute_match(/_BODY|base-ran|admin-ran|unrelated-ran/, output)
    JSON.parse(output)
  end

  def render(*args)
    success(*args, "--output", "stdio")
  end

  def success(*args)
    output, status = @consumer.run("ace-bundle", *args)
    assert status.success?, "#{args.inspect}: #{output}"
    output
  end

  def project_path(path)
    File.join(@consumer.project, path)
  end

  def write(path, content)
    absolute = project_path(path)
    FileUtils.mkdir_p(File.dirname(absolute))
    File.write(absolute, content)
  end

  def create_mapped_project
    write(".ace/bundle/presets/unrelated.md", <<~MD)
      ---
      bundle:
        sections:
          unrelated:
            files: [missing.md]
            commands: ["touch unrelated-ran"]
      ---
      UNRELATED_BODY
    MD
    write("RULES.md", "RULES_BODY")
    %w[menu ui admin shared link].each { |name| write("docs/#{name}.md", "#{name.upcase}_BODY") }
    write("apps/menu/package.json", '{"name":"@site/menu","dependencies":{"@site/shared":"workspace:*"}}')
    write("packages/shared/package.json", '{"name":"@site/shared"}')
    write("packages/shared/api.ts", "export type Product = string")
    write("packages/shared/util.ts", "export const version = 1")
    write(".ace/bundle/context.yml", <<~YAML)
      bundle:
        map:
          required: [base]
          modules:
            menu:
              description: Menu website
              paths: ["apps/menu/**"]
              manifest: apps/menu/package.json
              required: [menu-docs]
              links: [docs/link.md]
              views:
                ui: [menu-ui]
            admin:
              description: Admin console
              paths: ["apps/admin/**"]
              required: [admin-docs]
              publication: [shared]
            shared:
              description: Shared library
              paths: ["packages/shared/**"]
              manifest: packages/shared/package.json
              required: [shared-docs]
              contracts: [packages/shared/api.ts]
        sections:
          base:
            files: [RULES.md]
            commands: ["touch base-ran"]
          menu-docs:
            files: [docs/menu.md, RULES.md]
          menu-ui:
            files: [docs/ui.md]
          admin-docs:
            files: [docs/admin.md]
            commands: ["touch admin-ran"]
          shared-docs:
            files: [docs/shared.md]
    YAML
  end
end
