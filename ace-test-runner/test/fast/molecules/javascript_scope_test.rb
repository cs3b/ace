# frozen_string_literal: true

require_relative "../../test_helper"
require "tmpdir"
require "yaml"
require "ace/test_runner/molecules/javascript_scope"
require "ace/test_runner/molecules/repository_scope"

class JavaScriptScopeTest < Minitest::Test
  def test_package_targets_and_module_intersect_without_loading_the_engine
    with_workspace do |root|
      repository = Ace::TestRunner::Molecules::RepositoryScope.new(File.join(root, "packages/editor/tests"))
      package = repository.javascript.find(repository.resolver.resolve("@demo/editor"))
      scope = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, target: "frontend")
      plan = scope.describe(list: false)
      assert_equal 2, plan.fetch(:expected_cases)
      assert_equal %w[ui], plan.fetch(:groups).map { |group| group.fetch(:project) }
      assert_equal false, plan.fetch(:executed)
      assert_equal ["ui.test.ts", "contract.test.ts"].sort, plan.fetch(:files).map { |file| File.basename(file) }.sort

      scoped = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, target: "frontend", module: "editor")
      assert_equal ["contract.test.ts"], scoped.select!.first.fetch(:files).map { |file| File.basename(file) }
      refute File.exist?(File.join(root, "tests-started"))
    end
  end

  def test_designated_javascript_file_cannot_expand_fast_or_cross_packages
    with_workspace do |root|
      repository = Ace::TestRunner::Molecules::RepositoryScope.new(root)
      package = repository.javascript.find(repository.resolver.resolve("@demo/editor"))
      cases = {"tests/ui.test.ts" => /outside.+fast/, "../peer/tests/unit.test.ts" => /outside ownership/}
      cases.each do |file, message|
        scope = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, files: [file])
        assert_match message, assert_raises(Ace::TestRunner::Error) { scope.select! }.message
      end
    end
  end

  def test_workspace_config_keeps_package_ownership_and_native_environment
    with_workspace do |temporary|
      root = File.realpath(temporary)
      path = File.join(root, ".ace/test-runner/config.yml")
      data = YAML.safe_load_file(path, aliases: true)
      entry = data.fetch("javascript").fetch("packages").fetch("@demo/editor")
      group = entry.fetch("targets").fetch("frontend").first
      group.delete("config")
      group["workspace_config"] = "vitest.config.mjs"
      group["file_environments"] = {"tests/ui.test.ts" => "jsdom"}
      File.write(File.join(root, "vitest.config.mjs"), "throw new Error('Tests started during planning');")
      File.write(path, YAML.dump(data))

      repository = Ace::TestRunner::Molecules::RepositoryScope.new(root)
      package = repository.javascript.find(repository.resolver.resolve("@demo/editor"))
      scope = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, target: "frontend")
      selected = scope.select!.first
      assert_equal root, selected.fetch(:engine_root)
      assert_equal File.join(root, "vitest.config.mjs"), selected.fetch(:config)
      assert_equal({File.join(root, "packages/editor/tests/ui.test.ts") => "jsdom"}, selected.fetch(:file_environments))
      assert selected.fetch(:files).all? { |file| file.start_with?(File.join(root, "packages/editor") + "/") }
    end
  end

  def test_manifest_detection_requires_an_explicit_fast_policy
    with_workspace do |root|
      File.unlink(File.join(root, ".ace/test-runner/config.yml"))
      repository = Ace::TestRunner::Molecules::RepositoryScope.new(root)
      package = repository.javascript.find(repository.resolver.resolve("@demo/editor"))
      scope = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, {})
      assert scope.describe(list: true).fetch(:configuration_required)
      assert_match(/Missing Fast policy for @demo\/editor \(vitest\)/,
        assert_raises(Ace::TestRunner::Error) { scope.select! }.message)
    end
  end

  def test_duplicate_manifest_names_fail_before_dispatch
    with_workspace do |root|
      File.write(File.join(root, "packages/peer/package.json"), '{"name":"@demo/editor","devDependencies":{"vitest":"4"}}')
      assert_match(/Conflicting JavaScript package name: @demo\/editor/,
        assert_raises(Ace::TestRunner::Error) { Ace::TestRunner::Molecules::RepositoryScope.new(root) }.message)
    end
  end

  def test_a_file_cannot_have_both_vitest_and_node_owners
    with_workspace do |root|
      config = File.join(root, ".ace/test-runner/config.yml")
      data = YAML.safe_load_file(config, aliases: true)
      targets = data.fetch("javascript").fetch("packages").fetch("@demo/editor").fetch("targets")
      targets.fetch("fast") << {"engine" => "node", "files" => ["tests/unit.test.ts"]}
      File.write(config, YAML.dump(data))

      repository = Ace::TestRunner::Molecules::RepositoryScope.new(root)
      package = repository.javascript.find(repository.resolver.resolve("@demo/editor"))
      scope = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, {})
      assert_match(/Conflicting JavaScript engines for.*unit\.test\.ts/,
        assert_raises(Ace::TestRunner::Error) { scope.select! }.message)
    end
  end

  def test_a_browser_module_narrows_project_before_resolving_a_line
    with_workspace do |root|
      config = File.join(root, ".ace/test-runner/config.yml")
      data = YAML.safe_load_file(config, aliases: true)
      editor = data.fetch("javascript").fetch("packages").fetch("@demo/editor")
      editor.fetch("targets")["e2e"] = %w[chromium webkit].map do |browser|
        {"engine" => "playwright", "project" => browser, "browser" => browser, "config" => "vitest.config.mjs",
         "files" => ["tests/ui.test.ts"], "case_selection" => true}
      end
      editor.fetch("modules")["checkout-webkit"] = {"projects" => ["webkit"]}
      File.write(config, YAML.dump(data))

      repository = Ace::TestRunner::Molecules::RepositoryScope.new(root)
      package = repository.javascript.find(repository.resolver.resolve("@demo/editor"))
      options = {target: "e2e", files: ["tests/ui.test.ts:1"]}
      scope = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, options)
      assert_match(/Line selector belongs to 2 projects/,
        assert_raises(Ace::TestRunner::Error) { scope.select! }.message)

      chosen = Ace::TestRunner::Molecules::JavaScriptScope.new(repository, package, options.merge(module: "checkout-webkit"))
      assert_equal ["webkit"], chosen.select!.map { |group| group.fetch(:browser) }
    end
  end

  private

  def with_workspace
    Dir.mktmpdir("ace-vite-scope-") do |root|
      File.write(File.join(root, "package.json"), '{"name":"workspace","workspaces":["packages/*"]}')
      %w[editor peer].each do |name|
        package = File.join(root, "packages", name)
        FileUtils.mkdir_p(File.join(package, "tests"))
        File.write(File.join(package, "package.json"), JSON.generate(name: "@demo/#{name}", devDependencies: {vitest: "4"}))
        %w[unit ui contract].each { |test| File.write(File.join(package, "tests", "#{test}.test.ts"), "") }
        File.write(File.join(package, "vitest.config.mjs"), "throw new Error('Tests started during planning');")
      end
      base = {"engine" => "vitest", "environment" => "node", "config" => "vitest.config.mjs"}
      editor = {"root" => "packages/editor", "targets" => {
        "fast" => [base.merge("project" => "unit", "files" => ["tests/unit.test.ts"])],
        "frontend" => [base.merge("project" => "ui", "files" => %w[tests/ui.test.ts tests/contract.test.ts], "expected_cases" => 2)]
      }, "modules" => {"editor" => ["tests/contract.test.ts"]}}
      FileUtils.mkdir_p(File.join(root, ".ace/test-runner"))
      File.write(File.join(root, ".ace/test-runner/config.yml"),
        YAML.dump("version" => 1, "javascript" => {"packages" => {"@demo/editor" => editor}}))
      yield root
    end
  end
end
