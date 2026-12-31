# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "yaml"

class FailedSelectionCliTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  RUNNER = File.join(ROOT, "bin/ace-test")

  def with_package
    Dir.mktmpdir("ace-failed-selection-") do |root|
      FileUtils.mkdir_p(File.join(root, "test/fast"))
      FileUtils.mkdir_p(File.join(root, "test/feat"))
      File.write(File.join(root, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
      configure_fixture_bundle(root)
      fixture(root, "fast", "alpha")
      fixture(root, "fast", "beta")
      fixture(root, "feat", "heavy")
      yield root
    end
  end

  def fixture(root, target, label)
    File.write(File.join(root, "test", target, "#{label}_test.rb"), <<~RUBY)
      require "minitest/autorun"
      class #{label.capitalize}FailureProbe < Minitest::Test
        def test_save
          File.open("executed", "a") { |file| file.puts("#{label}:save") }
          assert File.file?("fix-#{label}")
        end

        def test_save_more
          File.open("executed", "a") { |file| file.puts("#{label}:save_more") }
          assert true
        end
      end
    RUBY
  end

  def run_cli(root, *args)
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, RUNNER, *args, chdir: root)
    [stdout + stderr, status.exitstatus]
  end

  def only_source_index(root)
    paths = Dir.glob(File.join(root, ".ace-local/test/reports/*/*/issues.json"))
    path = paths.reject { |file| File.dirname(file).end_with?("/latest") }.fetch(0)
    JSON.parse(File.read(path))
  end

  def markers(root)
    path = File.join(root, "executed")
    File.file?(path) ? File.readlines(path, chomp: true).sort : []
  end

  def test_fresh_reruns_of_one_issue_and_all_failures_use_current_methods
    with_package do |root|
      output, code = run_cli(root, "--seed", "321")
      assert_equal 1, code, output
      index = only_source_index(root)
      source = index.fetch("execution_id")
      item = index.fetch("issues").find { |issue| issue.dig("cases", 0, "class_name") == "AlphaFailureProbe" }
      File.write(File.join(root, "fix-alpha"), "")
      File.write(File.join(root, "fix-beta"), "")
      alpha = File.join(root, "test/fast/alpha_test.rb")
      File.write(alpha, "# method declarations moved\n" + File.read(alpha))

      File.unlink(File.join(root, "executed"))
      output, code = run_cli(root, "--failed", source[0, 8], "--issue", item.fetch("id"))
      assert_equal 0, code, output
      assert_equal ["alpha:save"], markers(root)

      File.unlink(File.join(root, "executed"))
      output, code = run_cli(root, "--failed", source)
      assert_equal 0, code, output
      assert_equal %w[alpha:save beta:save], markers(root)
      results = Dir.glob(File.join(root, ".ace-local/test/reports/*/*/report.json"))
        .reject { |file| File.dirname(file).end_with?("/latest") }
        .map { |file| JSON.parse(File.read(file)) }
        .select { |record| record.dig("metadata", "lineage", "run") == source }
      assert_equal 2, results.size
      assert_equal [321], results.flat_map { |record| record.dig("result", "cases") }.map { |row| row.fetch("seed") }.uniq
    end
  end

  def test_invalid_current_source_is_not_reported_as_a_missing_declaration
    with_package do |root|
      output, code = run_cli(root)
      assert_equal 1, code, output
      source = only_source_index(root).fetch("execution_id")
      path = Dir.glob(File.join(root, "test/fast/*alpha*")).fetch(0)
      File.write(path, "def broken(\n")
      File.unlink(File.join(root, "executed"))
      output, code = run_cli(root, "--failed", source)
      assert_equal 2, code, output
      assert_includes output, "Ruby syntax"
      assert_empty markers(root)
    end
  end

  def test_moved_identity_refuses_the_whole_selection_before_any_file_loads
    with_package do |root|
      output, code = run_cli(root)
      assert_equal 1, code, output
      source = only_source_index(root).fetch("execution_id")
      File.unlink(File.join(root, "executed"))
      alpha = File.join(root, "test/fast/alpha_test.rb")
      File.write(alpha, File.read(alpha).sub("def test_save\n", "def test_renamed\n"))

      output, code = run_cli(root, "--failed", source)
      assert_equal 2, code, output
      assert_match(/one current declaration/, output)
      assert_empty markers(root)
    end
  end

  def test_duplicate_suite_entries_remain_separate_on_rerun
    with_package do |root|
      FileUtils.mkdir_p(File.join(root, ".ace/test"))
      FileUtils.mkdir_p(File.join(root, ".git"))
      package = {"path" => ".", "name" => "same"}
      File.write(File.join(root, ".ace/test/suite.yml"), YAML.dump(
        {"test_suite" => {"packages" => [package, package]}}))
      output, code = run_cli(root)
      assert_equal 1, code, output
      summary_file = Dir.glob(File.join(root, ".ace-local/test/reports/suite/*/summary.json")).fetch(0)
      summary = JSON.parse(File.read(summary_file))
      source = summary.fetch("execution_id")
      assert_equal 2, summary.fetch("results").map { |entry| entry.fetch("entry_id") }.uniq.size

      File.write(File.join(root, "fix-alpha"), "")
      File.write(File.join(root, "fix-beta"), "")
      File.unlink(File.join(root, "executed"))
      output, code = run_cli(root, "--failed", source, "--issue", "F01")
      assert_equal 0, code, output
      assert_equal ["alpha:save"], markers(root)

      File.unlink(File.join(root, "executed"))
      output, code = run_cli(root, "--failed", source)
      assert_equal 0, code, output
      assert_equal %w[alpha:save alpha:save beta:save beta:save], markers(root)
      attempts = Dir.glob(File.join(root, ".ace-local/test/reports/suite/*/summary.json"))
        .map { |file| JSON.parse(File.read(file)) }.select { |result| result.dig("lineage", "run") == source }
      assert_equal 2, attempts.size
      assert_equal ["same"], attempts.flat_map { |attempt| attempt.fetch("results").map { |entry| entry["package"] } }.uniq
      output, code = run_cli(root, "--failed", attempts.first.fetch("execution_id"), "--issue", "F01")
      assert_equal 2, code, output
      assert_includes output, "has no issues"
    end
  end

  def test_ambiguous_prefix_and_foreign_checkout_refuse_before_running
    with_package do |root|
      output, code = run_cli(root)
      assert_equal 1, code, output
      source = only_source_index(root).fetch("execution_id")
      File.unlink(File.join(root, "executed"))
      report_root = File.join(root, ".ace-local/test/reports")
      collision = File.join(report_root, "conflict", source[0, 4] + "0000-0000-0000-0000-000000000000")
      FileUtils.mkdir_p(collision)
      File.write(File.join(collision, "summary.json"), "{}")
      output, code = run_cli(root, "--failed", source[0, 4])
      assert_equal 2, code, output
      assert_includes output, "ambiguous"
      assert_empty markers(root)

      with_package do |other|
        destination = File.join(other, ".ace-local/test")
        FileUtils.mkdir_p(destination)
        FileUtils.cp_r(report_root, destination)
        output, code = run_cli(other, "--failed", source)
        assert_equal 2, code, output
        assert_includes output, "another checkout"
        assert_empty markers(other)
      end
    end
  end

  def test_modified_case_evidence_and_issue_index_fail_closed
    with_package do |root|
      output, code = run_cli(root)
      assert_equal 1, code, output
      source = only_source_index(root).fetch("execution_id")
      File.unlink(File.join(root, "executed"))
      original_dir = Dir.glob(File.join(root, ".ace-local/test/reports/*", source)).fetch(0)

      issues_path = File.join(original_dir, "issues.json")
      original = File.read(issues_path)
      index = JSON.parse(original)
      index.fetch("issues").first["cases"] = index.fetch("issues").last.fetch("cases")
      File.write(issues_path, JSON.generate(index))
      output, code = run_cli(root, "--failed", source, "--issue", "F01")
      assert_equal 2, code, output
      assert_includes output, "Issue index changed"
      assert_empty markers(root)
      File.write(issues_path, original)

      case_path = File.join(original_dir, "report.json")
      document = JSON.parse(File.read(case_path))
      document.dig("result", "cases").find { |row| row["status"] == "failed" }["name"] = "test_save_more"
      File.write(case_path, JSON.generate(document))
      output, code = run_cli(root, "--failed", source)
      assert_equal 2, code, output
      assert_includes output, "Mismatched execution summary/report"
      assert_empty markers(root)
    end
  end

  def test_default_failed_command_never_escalates_to_feat
    with_package do |root|
      output, code = run_cli(root, "feat")
      assert_equal 1, code, output
      source = only_source_index(root).fetch("execution_id")
      File.unlink(File.join(root, "executed"))
      output, code = run_cli(root, "--failed", source)
      assert_equal 2, code, output
      assert_includes output, "feat"
      assert_empty markers(root)

      File.write(File.join(root, "fix-heavy"), "")
      output, code = run_cli(root, "feat", "--failed", source)
      assert_equal 0, code, output
      assert_equal ["heavy:save"], markers(root)
    end
  end
end
