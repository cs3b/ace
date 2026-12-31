# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "yaml"

class CompactReportingCliTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  RUNNER = File.join(ROOT, "bin/ace-test")
  SUITE = File.join(ROOT, "bin/ace-test-suite")

  def with_package(source)
    Dir.mktmpdir("compact-reporting") do |root|
      FileUtils.mkdir_p(File.join(root, "test/fast"))
      File.write(File.join(root, "test/fast/fixture_test.rb"), source)
      File.write(File.join(root, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
      configure_fixture_bundle(root)
      yield root
    end
  end

  def run_cli(root, *args, runner: RUNNER)
    argv = runner == RUNNER ? ["--package", root, *args] : args
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, runner, *argv, chdir: root)
    [stdout + stderr, status.exitstatus]
  end

  def assert_compact(output, lines)
    assert_operator output.bytesize, :<=, 1024, output
    assert_operator output.lines.size, :<=, lines, output
    refute_match(/\e\[|fake-secret|noisy transcript/, output)
  end

  def report(root, name = "summary.json")
    paths = Dir.glob(File.join(root, ".ace-local/test/reports/*/*", name))
    concrete = paths.reject { |path| File.dirname(path).end_with?("/latest") }
    assert_equal 1, concrete.size, paths.inspect
    concrete.fetch(0)
  end

  def test_default_and_quiet_capture_real_io_and_keep_one_success_line
    [[], ["--quiet", "--verbose"]].each do |args|
      source = <<~RUBY
        require "minitest/autorun"
        class ProbeSuccess < Minitest::Test
          def test_output
            STDOUT.puts "noisy transcript" * 100
            STDERR.puts "noisy transcript" * 100
            assert true
          end
        end
      RUBY
      with_package(source) do |root|
        output, code = run_cli(root, *args, "--direct")
        assert_equal 0, code, output
        assert_compact(output, 1)
        assert_match(/PASS fast.*Details: .*summary\.json/, output)
        assert File.file?(report(root))
      end
    end
  end

  def test_all_one_hundred_issues_survive_one_visible_issue
    definitions = Array.new(100) do |index|
      "def test_fail_#{index}; flunk \"token=fake-secret " + ("ąę" * 200) + "\"; end"
    end
    source = "require 'minitest/autorun'\nclass ProbeFailures < Minitest::Test\n#{definitions.join("\n")}\nend\n"
    with_package(source) do |root|
      output, code = run_cli(root, "--max-display", "1")
      assert_equal 1, code, output
      assert_compact(output, 5)
      assert_includes output, "F01"
      refute_includes output, "F02"
      index_file = report(root, "issues.json")
      entries = JSON.parse(File.read(index_file)).fetch("issues")
      assert_equal 100, entries.size
      assert_equal 100, entries.map { |entry| entry.fetch("id") }.uniq.size
      entries.each do |entry|
        card = File.read(File.join(File.dirname(index_file), entry.fetch("path")))
        refute_includes card, "fake-secret"
        assert_includes card, "[Private report](../report.json)"
      end
    end
  end

  def test_shared_setup_blocks_forty_known_cases_without_manufacturing_failures
    methods = Array.new(40) { |index| "  def test_case_#{index}; flunk; end" }
    source = "raise 'setup unavailable'\nclass ProbeSetup < Minitest::Test\n#{methods.join("\n")}\nend\n"
    with_package(source) do |root|
      output, code = run_cli(root, "--subprocess")
      assert_equal 2, code, output
      assert_compact(output, 5)
      issues = JSON.parse(File.read(report(root, "issues.json"))).fetch("issues")
      assert_equal 1, issues.size
      assert_equal 40, issues.first.fetch("blocked_count")
      assert_equal 40, issues.first.fetch("cases").size
      summary = JSON.parse(File.read(report(root)))
      assert_equal 0, summary.fetch("failed")
      assert_equal 0, summary.fetch("total")
    end
  end

  def test_timeouts_are_distinct_and_preflight_refusal_stays_bounded
    source = "require 'minitest/autorun'\nclass FirstTimeout < Minitest::Test\n def test_slow; sleep 2; end\nend\n"
    with_package(source) do |root|
      unknown = "unmapped-" + ("żółć" * 800)
      output, code = run_cli(root, unknown)
      assert_equal 2, code, output
      assert_compact(output, 5)
      assert_empty Dir.glob(File.join(root, ".ace-local/test/reports/**/*"))

      File.write(File.join(root, "test/fast/other_test.rb"), source.sub("FirstTimeout", "SecondTimeout"))
      output, code = run_cli(root, "--direct", "--per-file", "--timeout", "1")
      assert_equal 2, code, output
      assert_compact(output, 5)
      issues = JSON.parse(File.read(report(root, "issues.json"))).fetch("issues")
      assert_equal ["timeout", "timeout"], issues.map { |issue| issue.fetch("kind") }
      assert_equal [1, 1], issues.map { |issue| issue.fetch("blocked_count") }
      assert_equal 2, issues.map { |issue| issue.fetch("files") }.uniq.size
    end
  end

  def test_explicit_report_modes_and_saving_failure
    source = "require 'minitest/autorun'\nclass ProbeModes < Minitest::Test\n def test_fail; flunk; end\nend\n"
    with_package(source) do |root|
      output, code = run_cli(root, "--no-save-reports")
      assert_equal 1, code, output
      assert_compact(output, 5)
      assert_includes output, "no saved report"
      refute_includes output, "Details:"
      assert_empty Dir.glob(File.join(root, ".ace-local/test/reports/**/*"))

      %w[progress json].each do |format|
        output, code = run_cli(root, "--format", format, "--no-save-reports")
        assert_equal 1, code, output
        assert_includes output, (format == "json") ? '"exit_code": 1' : "Running tests"
      end
      destination = File.join(root, "file-not-directory")
      File.write(destination, "occupied")
      output, code = run_cli(root, "--report-dir", destination)
      assert_equal 2, code, output
      assert_compact(output, 5)
      refute_includes output, "PASS"
    end
  end

  def test_suite_budget_and_child_issue_links
    source = "require 'minitest/autorun'\nclass ProbeSuite < Minitest::Test\n def test_fail; flunk 'noisy transcript'; end\nend\n"
    with_package(source) do |root|
      config = File.join(root, "suite.yml")
      package = {"path" => root, "name" => "probe"}
      File.write(config, YAML.dump({"test_suite" => {"packages" => [package, package]}}))
      output, code = run_cli(root, "--config", config, "--target", "fast", runner: SUITE)
      assert_equal 1, code, output
      assert_compact(output, 5)
      suite_index = Dir.glob(File.join(root, ".ace-local/test/reports/suite/*/issues.json")).fetch(0)
      issues = JSON.parse(File.read(suite_index)).fetch("issues")
      assert_equal 2, issues.size
      assert_equal 2, issues.map { |issue| issue.fetch("entry_id") }.uniq.size
      assert issues.all? { |issue| File.file?(File.join(File.dirname(suite_index), issue.fetch("path"))) }
    end
  end
end
