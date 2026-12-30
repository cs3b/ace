# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "yaml"

class AffectedSelectionCliTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  RUNNER = File.join(ROOT, "bin/ace-test")

  def with_repository
    Dir.mktmpdir("ace-affected-selection-") do |root|
      File.write(File.join(root, ".gitignore"), "/executed\n.ace-local/\n.bundle/\nGemfile.lock\n")
      FileUtils.mkdir_p(File.join(root, ".ace/test"))
      packages = %w[core app ui other].map do |name|
        directory = File.join(root, name)
        FileUtils.mkdir_p(File.join(directory, "test/fast"))
        FileUtils.mkdir_p(File.join(directory, "test/feat"))
        FileUtils.mkdir_p(File.join(directory, "lib"))
        File.write(File.join(directory, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
        configure_fixture_bundle(directory)
        File.write(File.join(directory, "lib/value.rb"), "VALUE = #{name.inspect}\n")
        dependency = {"app" => "core", "ui" => "app"}[name]
        File.write(File.join(directory, "#{name}.gemspec"), gemspec(dependency))
        fixture(root, name, "fast", name)
        fixture(root, name, "feat", "#{name}_heavy")
        {"name" => name, "path" => name}
      end
      File.write(File.join(root, ".ace/test/suite.yml"), YAML.dump(
        {"test_suite" => {"max_parallel" => 1, "packages" => packages}}))
      git(root, "init", "--quiet")
      git(root, "add", ".")
      git(root, "-c", "user.name=ACE Fixture", "-c", "user.email=ace-fixture@example.invalid",
        "commit", "--no-gpg-sign", "--quiet", "-m", "baseline")
      base = git(root, "rev-parse", "HEAD").strip
      git(root, "update-ref", "refs/remotes/origin/main", base)
      yield root, base
    end
  end

  def gemspec(dependency)
    detail = dependency ? "spec.add_dependency #{dependency.inspect}" : ""
    "Gem::Specification.new do |spec|\n  #{detail}\nend\n"
  end

  def fixture(root, package, target, label)
    File.write(File.join(root, package, "test", target, "#{label}_test.rb"), <<~RUBY)
      require "minitest/autorun"
      class #{label.split("_").map(&:capitalize).join}AffectedProbe < Minitest::Test
        def test_marker
          File.open(#{File.join(root, 'executed').inspect}, "a") { |file| file.puts #{label.inspect} }
          assert true
        end
      end
    RUBY
  end

  def git(root, *args)
    stdout, stderr, status = Open3.capture3("git", "-C", root, *args)
    assert status.success?, stderr
    stdout
  end

  def cli(root, *args)
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, RUNNER, *args, chdir: root)
    [stdout + stderr, status.exitstatus]
  end

  def saved_plan(root)
    files = Dir.glob(File.join(root, ".ace-local/test/reports/plans/*/selection.json"))
    assert_equal 1, files.size
    JSON.parse(File.read(files.first))
  end

  def test_empty_affected_fast_plan_keeps_deferred_work_and_refuses_execution
    with_repository do |root, _base|
      File.delete(File.join(root, "other/test/fast/other_test.rb"))
      output, code = cli(root, "--affected", "--plan")
      assert_equal 0, code, output
      entry = saved_plan(root).fetch("packages").fetch(0)
      assert_equal "other", entry.fetch("package")
      assert_empty entry.fetch("files")
      assert_equal "no Fast files", entry.fetch("execution")
      assert_includes entry.fetch("deferred").map { |group| group.fetch("target") }, "feat"
      output, code = cli(root, "--affected")
      assert_equal 2, code, output
      refute File.exist?(File.join(root, "executed"))
    end
  end

  def test_impacts_direct_and_transitive_consumers_on_both_sides_of_the_diff
    with_repository do |root, base|
      git(root, "mv", "core/lib/value.rb", "core/lib/moved.rb")
      File.write(File.join(root, "app/app.gemspec"), gemspec(nil))
      fixture(root, "core", "fast", "new_core")

      output, code = cli(root, "--affected", "--plan")
      assert_equal 0, code, output
      refute File.exist?(File.join(root, "executed"))
      plan = saved_plan(root)
      assert_equal false, plan["executed"]
      assert_equal base, plan.fetch("base")
      assert_equal %w[app core ui], plan.fetch("packages").map { |entry| entry.fetch("package") }.sort
      app = plan.fetch("packages").find { |entry| entry["package"] == "app" }
      assert_includes app.fetch("reasons"), "depends on core"
      assert_includes plan.fetch("changes"),
        {"status" => "R100", "old_path" => "core/lib/value.rb", "path" => "core/lib/moved.rb"}
      assert_includes plan.fetch("changes"), {"status" => "?", "path" => "core/test/fast/new_core_test.rb"}
      assert_includes plan.fetch("deferred").select { |target| target.fetch("package") == "core" }.map { |target| target.fetch("target") }, "feat"

      output, code = cli(root, "--affected", "--base", base)
      assert_equal 0, code, output
      assert_equal %w[app core new_core ui], File.readlines(File.join(root, "executed"), chomp: true).sort
      summary = Dir.glob(File.join(root, ".ace-local/test/reports/suite/*/summary.json")).fetch(0)
      assert_equal base, JSON.parse(File.read(summary)).dig("lineage", "base")
    end
  end

  def test_empty_missing_base_and_unknown_ownership_are_distinct
    with_repository do |root, base|
      output, code = cli(root, "--affected", "--plan")
      assert_equal 0, code, output
      assert_empty saved_plan(root).fetch("packages")
      output, code = cli(root, "--affected")
      assert_equal 2, code, output
      assert_includes output, "No runnable affected Fast checks"

      git(root, "update-ref", "-d", "refs/remotes/origin/main")
      output, code = cli(root, "--affected", "--plan")
      assert_equal 2, code, output
      assert_includes output, "Supply --base"

      File.write(File.join(root, "unowned.rb"), "# no owner")
      output, code = cli(root, "--affected", "--base", base)
      assert_equal 2, code, output
      assert_includes output, "unowned.rb"
      refute File.exist?(File.join(root, "executed"))
    end
  end

  def test_missing_base_javascript_root_returns_a_scoped_error
    with_repository do |root|
      path = File.join(root, ".ace/test/runner.yml")
      File.write(path, YAML.dump({"javascript" => {"packages" => {"broken" => {}}}}))
      git(root, "add", ".ace/test/runner.yml")
      git(root, "-c", "user.name=ACE Fixture", "-c", "user.email=ace-fixture@example.invalid",
        "commit", "--no-gpg-sign", "--quiet", "-m", "malformed base")
      File.unlink(path)
      output, code = cli(root, "--affected", "--base", git(root, "rev-parse", "HEAD").strip, "--plan")
      assert_equal 2, code, output
      assert_includes output, "Cannot identify packages in the base suite configuration"
      refute File.exist?(File.join(root, "executed"))
    end
  end

  def test_dynamic_dependencies_require_an_explicit_wider_check
    with_repository do |root, base|
      spec = File.join(root, "ui/ui.gemspec")
      File.write(spec, "Gem::Specification.new { |gem| gem.add_dependency ENV.fetch('ICE_FIXTURE_DEP') }")
      output, code = cli(root, "--affected", "--base", base)
      assert_equal 2, code, output
      assert_includes output, "dynamic dependency"
      refute File.exist?(File.join(root, "executed"))
    end
  end

  def test_index_edit_can_matter_even_when_the_working_tree_restores_the_base
    with_repository do |root, base|
      path = File.join(root, "other/lib/value.rb")
      existing = File.read(path)
      File.write(path, "# staged edit\n")
      git(root, "add", "other/lib/value.rb")
      File.write(path, existing)

      output, code = cli(root, "--affected", "--plan", "--base", base)
      assert_equal 0, code, output
      assert_equal ["other"], saved_plan(root).fetch("packages").map { |entry| entry.fetch("package") }
      refute File.exist?(File.join(root, "executed"))
    end
  end
end
