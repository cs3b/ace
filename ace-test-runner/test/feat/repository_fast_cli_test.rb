# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "yaml"

class RepositoryFastCliTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  RUNNER = File.join(ROOT, "bin/ace-test")

  def with_repository
    Dir.mktmpdir("ace-repository-fast-") do |root|
      FileUtils.mkdir_p(File.join(root, ".git"))
      FileUtils.mkdir_p(File.join(root, ".ace/test"))
      packages = %w[editor cart renderer].map do |name|
        path = File.join(root, name)
        FileUtils.mkdir_p(File.join(path, "test/feat"))
        File.write(File.join(path, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
        configure_fixture_bundle(path)
        fixture(path, "feat", "heavy", root)
        unless name == "renderer"
          fixture(path, "fast", "primary", root)
          fixture(path, "fast", "contract", root)
        end
        {"name" => name, "path" => name}
      end
      packages.last.merge!("fast" => false, "fast_skip_reason" => "renderer fixture required")
      suite = {"test_suite" => {"max_parallel" => 1, "packages" => packages}}
      File.write(File.join(root, ".ace/test/suite.yml"), YAML.dump(suite))
      FileUtils.mkdir_p(File.join(root, "editor/.ace/test"))
      File.write(File.join(root, "editor/.ace/test/runner.yml"), YAML.dump({
        "modules" => {"editing" => ["test/fast/primary_test.rb", "test/fast/contract_test.rb"]}
      }))
      yield root
    end
  end

  def fixture(path, target, label, root)
    FileUtils.mkdir_p(File.join(path, "test", target))
    key = "#{File.basename(path)}/#{label}"
    File.write(File.join(path, "test", target, "#{label}_test.rb"), <<~RUBY)
      require "minitest/autorun"
      class #{File.basename(path).capitalize}#{label.capitalize}Test < Minitest::Test
        parallelize_me!

        def test_selection
          File.open(#{File.join(root, 'lock').inspect}, "w") do |lock|
            assert lock.flock(File::LOCK_EX | File::LOCK_NB), "test workers overlapped"
            File.open(#{File.join(root, 'executed').inspect}, "a") { |file| file.puts #{key.inspect} }
            sleep(0.03)
          end
        end
      end
    RUBY
  end

  def cli(root, *args, from: root)
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, RUNNER, *args, chdir: from)
    [status.exitstatus, stdout + stderr]
  end

  def markers(root)
    path = File.join(root, "executed")
    File.file?(path) ? File.readlines(path, chomp: true).sort : []
  end

  def test_global_fast_from_root_and_nested_package
    with_repository do |root|
      expected = %w[cart/contract cart/primary editor/contract editor/primary]
      [[root, []], [File.join(root, "editor/test"), ["fast", "--parallel"]]].each do |cwd, args|
        code, output = cli(root, *args, from: cwd)
        assert_equal 0, code, output
        assert_equal expected, markers(root)
        assert_includes output, "workers 1/1"
        assert_equal 1, output.lines.size
        File.unlink(File.join(root, "executed"))
      end
    end
  end

  def test_plan_and_list_are_read_only_and_module_preserves_contracts
    with_repository do |root|
      code, output = cli(root, "fast", "--module", "editing", "--plan")
      assert_equal 0, code, output
      assert_empty markers(root)
      plan_path = Dir.glob(File.join(root, ".ace-local/test/reports/plans/*/selection.json")).fetch(0)
      plan = JSON.parse(File.read(plan_path))
      assert_equal false, plan["executed"]
      assert_equal ["editor"], plan.fetch("packages").map { |entry| entry.fetch("package") }
      assert_equal %w[test/fast/contract_test.rb test/fast/primary_test.rb], plan.fetch("packages").first.fetch("files").sort
      assert_equal "renderer fixture required", plan.fetch("excluded").first.fetch("reason")

      code, output = cli(root, "--list")
      assert_equal 0, code, output
      assert_empty markers(root)
      code, output = cli(root, "fast", "--module", "editing")
      assert_equal 0, code, output
      assert_equal %w[editor/contract editor/primary], markers(root)
    end
  end

  def test_ambiguous_package_name_has_explicit_selectors
    with_repository do |root|
      path = File.join(root, ".ace/test/suite.yml")
      suite = YAML.safe_load_file(path)
      suite.fetch("test_suite").fetch("packages").first["name"] = "fast"
      File.write(path, YAML.dump(suite))
      code, output = cli(root, "fast")
      assert_equal 2, code, output
      assert_includes output, "Use --target fast or --package fast"
      assert_empty markers(root)
      code, output = cli(root, "--package", "fast")
      assert_equal 0, code, output
      assert_equal %w[editor/contract editor/primary], markers(root)
    end
  end

  def test_explicit_ruby_module_with_a_javascript_sibling
    with_repository do |root|
      FileUtils.mkdir_p(File.join(root, "client"))
      File.write(File.join(root, "client/package.json"), JSON.generate(name: "client", scripts: {test: "node --test"}))
      modules = {"editing" => ["test/feat/heavy_test.rb"]}
      File.write(File.join(root, "editor/.ace/test/runner.yml"), YAML.dump("modules" => modules))
      code, output = cli(root, "feat", "--module", "editing")
      assert_equal 0, code, output
      assert_equal ["editor/heavy"], markers(root)
      code, output = cli(root, "feat", "--module", "missing")
      assert_equal 2, code, output
      assert_equal ["editor/heavy"], markers(root)
    end
  end

  def test_quiet_json_and_disabled_saving_do_not_create_plan_or_inventory_files
    with_repository do |root|
      %w[--list --plan].each do |flag|
        code, output = cli(root, flag, "--no-save-reports")
        assert_equal 0, code, output
        assert_includes output, "saving disabled"
        refute_includes output, "Details:"
        code, output = cli(root, flag, "--no-save-reports", "-q", "--format", "json")
        assert_equal 0, code, output
        plan = JSON.parse(output)
        assert_equal false, plan.fetch("executed")
        assert_equal false, plan.fetch("saved")
        refute plan.key?("report")
        assert_operator plan.fetch("packages").size, :>, 0
      end
      refute File.exist?(File.join(root, ".ace-local/test/reports"))
      assert_empty markers(root)
      code, output = cli(root, "--plan", "--format", "json")
      assert_equal 0, code, output
      data = JSON.parse(output)
      assert data.fetch("saved")
      assert_equal data.fetch("packages"), JSON.parse(File.read(data.fetch("report"))).fetch("packages")
    end
  end

  def test_blank_selector_is_rejected_before_dispatch
    with_repository do |root|
      code, output = cli(root, "--target", " ")
      assert_equal 2, code, output
      assert_includes output, "--target"
      assert_empty markers(root)
    end
  end

  def test_maintenance_commands_do_not_fall_through_to_fast
    with_repository do |root|
      %w[--cleanup-reports --check-rake-status].each do |command|
        code, output = cli(root, command)
        assert_equal 0, code, output
        assert_empty markers(root)
        refute_includes output, "PASS fast"
      end
    end
  end

  def test_missing_option_argument_is_a_usage_error_and_never_a_failed_test
    with_repository do |root|
      code, output = cli(root, "--format")
      assert_equal 2, code, output
      assert_includes output, "format"
      assert_empty markers(root)
      refute File.exist?(File.join(root, ".ace-local/test/reports"))
    end
  end

  def test_invalid_deadline_never_starts_workers
    with_repository do |root|
      %w[0 4invalid].each do |timeout|
        code, output = cli(root, "--timeout", timeout)
        assert_equal 2, code, output
        assert_includes output, "positive --timeout"
        assert_empty markers(root)
      end
    end
  end

  def test_explicit_timeout_limits_the_suite_package_worker
    with_repository do |root|
      File.write(File.join(root, "editor/test/fast/primary_test.rb"), "sleep 10\n")
      code, output = cli(root, "--timeout", "1")
      assert_equal 2, code, output
      file = Dir.glob(File.join(root, ".ace-local/test/reports/suite/*/summary.json")).fetch(0)
      results = JSON.parse(File.read(file)).fetch("results")
      assert results.any? { |result| result["error"].to_s.match?(/Timed out after 1/) }, results.inspect
    end
  end

  def test_package_file_selection_and_heavy_opt_in
    with_repository do |root|
      code, output = cli(root, "renderer")
      assert_equal 2, code, output
      assert_includes output, "renderer fixture required"
      code, output = cli(root, "--package", "editor", "test/feat/heavy_test.rb")
      assert_equal 2, code, output
      assert_empty markers(root)
      code, output = cli(root, "--target", "feat", "editor/test/feat/heavy_test.rb")
      assert_equal 0, code, output
      assert_equal ["editor/heavy"], markers(root)
    end
  end
end
