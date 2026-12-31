# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "yaml"
require "timeout"

class ExecutionVerdictCliTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  CLI = File.join(ROOT, "bin", "ace-test")

  def with_package(files)
    Dir.mktmpdir("execution-verdict") do |root|
      files.each do |name, content|
        path = File.join(root, "test", name)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
      end
      File.write(File.join(root, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
      configure_fixture_bundle(root)
      FileUtils.mkdir_p(File.join(root, ".ace", "test"))
      config = {"version" => 1, "patterns" => {"first" => "test/first/*_test.rb", "failure" => "test/failure/*_test.rb", "last" => "test/last/*_test.rb"},
        "targets" => {"all" => ["first", "failure", "last"], "fast" => ["first", "failure", "last"]},
        "execution" => {"mode" => "by-target", "target_fail_fast" => false, "target_isolation" => false}}
      File.write(File.join(root, ".ace", "test", "runner.yml"), YAML.dump(config))
      yield root
    end
  end

  def passing(marker = nil, text = "")
    <<~RUBY
      require "minitest/autorun"
      #{"File.write(#{marker.inspect}, 'ran')" if marker}
      puts #{text.inspect}
      class Passing#{marker ? 'Marker' : 'First'} < Minitest::Test
        def test_pass; assert true; end
      end
    RUBY
  end

  def green_failure(direct: false)
    "puts '3 tests, 4 assertions, 0 failures, 0 errors, 0 skips (0.01s)'\n" +
      (direct ? "raise 'controlled execution failure'\n" : "STDOUT.flush\nwarn 'controlled execution failure'\nexit 9\n")
  end

  def run_cli(root, *args)
    stdout, stderr, status = Open3.capture3({"BUNDLE_GEMFILE" => File.join(ROOT, "Gemfile")},
      RbConfig.ruby, CLI, root, *args, "--no-color", "--report-dir", File.join(root, "reports"), chdir: ROOT)
    summaries = Dir.glob(File.join(root, "reports", "**", "summary.json"))
    assert_equal 1, summaries.length, stdout + stderr
    summary = JSON.parse(File.read(summaries.first))
    report_root = File.dirname(summaries.first)
    report = JSON.parse(File.read(File.join(report_root, "report.json")))
    assert_equal summary["success"], report.dig("result", "success")
    assert_includes File.read(File.join(report_root, "report.md")), summary["success"] ? "✅ Success" : "❌ Failed"
    [stdout + stderr, status, summary, report]
  end

  def assert_failed(root, *args)
    output, status, summary, report = run_cli(root, *args)
    assert_equal 2, status.exitstatus, output
    assert_equal 2, summary["exit_code"]
    assert_equal false, summary["success"], output
    assert_equal 0, summary["errors"], output
    assert_empty report.dig("result", "failures"), output
    assert_match(/INCOMPLETE|execution/i, output)
    summary
  end

  def test_target_modes_preserve_partial_counts_and_fail_fast_boundary
    %w[--direct --subprocess].each do |mode|
      [false, true].each do |fast|
        with_package("first/first_test.rb" => passing,
          "failure/failure_test.rb" => green_failure(direct: mode == "--direct"),
          "last/last_test.rb" => passing("marker")) do |root|
          summary = assert_failed(root, "all", mode, fast ? "--fail-fast" : "--no-fail-fast")
          assert_operator summary["passed"], :>=, 1
          assert_equal !fast, File.exist?(File.join(root, "marker"))
        end
      end
    end
  end

  def test_subprocess_per_file_and_batch_precedence
    [[%w[--subprocess --per-file --no-fail-fast], true],
      [%w[--subprocess --per-file --fail-fast], false],
      [%w[--subprocess --run-in-single-batch --no-fail-fast], false],
      [%w[--subprocess --run-in-single-batch --fail-fast], false]].each do |flags, marker|
      with_package("failure/a_test.rb" => green_failure, "failure/b_test.rb" => passing("marker")) do |root|
        summary = assert_failed(root, File.join(root, "test/failure/a_test.rb"), File.join(root, "test/failure/b_test.rb"), *flags)
        assert_equal marker, File.exist?(File.join(root, "marker"))
        assert_equal marker ? 1 : 0, summary["passed"]
      end
    end
  end

  def test_per_file_preserves_headerless_counts_in_both_orders_and_entrypoints
    [false, true].each do |failure_first|
      [false, true].each do |by_target|
        bodies = failure_first ? [green_failure, passing] : [passing, green_failure]
        with_package("failure/a_test.rb" => bodies[0], "failure/b_test.rb" => bodies[1]) do |root|
          selection = by_target ? ["all"] : [File.join(root, "test/failure/a_test.rb"), File.join(root, "test/failure/b_test.rb")]
          summary = assert_failed(root, *selection, "--subprocess", "--per-file", "--no-fail-fast")
          assert_equal 1, summary["passed"]
          report = JSON.parse(File.read(Dir.glob(File.join(root, "reports", "**", "report.json")).fetch(0)))
          assert_equal 1, report.dig("result", "assertions")
        end
      end
    end
  end

  def test_failure_before_stdout_has_no_fabricated_test_case
    with_package("failure/exit_test.rb" => "warn 'controlled early exit'\nexit 9\n") do |root|
      summary = assert_failed(root, File.join(root, "test/failure/exit_test.rb"), "--subprocess")
      assert_equal 0, summary["total"]
    end
  end

  def test_skips_require_platform_specific_permission_but_cannot_replace_execution
    body = <<~RUBY
      require "minitest/autorun"
      class SkipProbe < Minitest::Test
        def test_skipped
          skip "fixture runtime unavailable"
        end
      end
    RUBY
    with_package("failure/skip_test.rb" => body, "first/pass_test.rb" => passing) do |root|
      _, status, _, report = run_cli(root, "all", "--run-in-single-batch")
      assert_equal 2, status.exitstatus
      skipped = report.dig("result", "cases").find { |entry| entry["status"] == "skipped" }
      assert_equal "fixture runtime unavailable", skipped["reason"]
      assert_equal "test_skipped", skipped["name"]
    end
    [false, true].each do |include_passing|
      files = {"failure/skip_test.rb" => body}
      files["first/pass_test.rb"] = passing if include_passing
      with_package(files) do |root|
        config = File.join(root, ".ace/test/runner.yml")
        document = YAML.safe_load_file(config)
        document["allowed_skips"] = {RUBY_PLATFORM => ["SkipProbe#test_skipped"]}
        File.write(config, YAML.dump(document))
        _, status, summary = run_cli(root, "all", "--per-file")
        assert_equal include_passing ? 0 : 2, status.exitstatus
        assert_equal 1, summary["skipped"]
      end
    end
  end

  def test_confirmed_fail_fast_records_pending_files_and_exits_one
    failure = <<~RUBY
      require "minitest/autorun"
      class AssertionProbe < Minitest::Test
        def test_expected_failure
          assert_equal 1, 2
        end
      end
    RUBY
    %w[--direct --subprocess].product([[], ["--per-file"], ["--run-in-single-batch"]]).each do |mode, flags|
      with_package("failure/probe_test.rb" => failure, "last/last_test.rb" => passing("marker")) do |root|
        output, status, _, report = run_cli(root, "all", mode, "--fail-fast", *flags)
        assert_equal 1, status.exitstatus, output
        assert_equal ["test/last/last_test.rb"], report.dig("result", "pending_files")
        assert_equal 1, report.dig("result", "failed")
        refute File.exist?(File.join(root, "marker"))
      end
    end
  end

  def test_failed_cleanup_makes_a_confirmed_assertion_incomplete
    body = <<~RUBY
      require "minitest/autorun"
      Ace::TestRunner::Molecules::FixtureEnvironment.prepend(Module.new do
        def cleanup
          super
          raise Errno::EACCES, "controlled cleanup failure"
        end
      end)
      class CleanupProbe < Minitest::Test
        def test_fails
          flunk "confirmed failure"
        end
      end
    RUBY
    with_package("failure/cleanup_test.rb" => body, "last/last_test.rb" => passing("marker")) do |root|
      output, status, summary, report = run_cli(root, "all", "--direct", "--fail-fast")
      assert_equal 2, status.exitstatus, output
      assert_equal 1, summary["failed"]
      assert_equal ["test/last/last_test.rb"], report.dig("result", "pending_files")
      assert_match(/controlled cleanup failure/, report.dig("result", "execution_error"))
      refute File.exist?(File.join(root, "marker"))
    end
  end

  def test_observed_case_cannot_override_later_subprocess_failure
    body = passing + "\nMinitest.after_run { exit 9 }\n"
    with_package("first/pass_test.rb" => body) do |root|
      output, status, summary, report = run_cli(root, "all", "--subprocess")
      assert_equal 2, status.exitstatus, output
      assert_equal 1, summary["passed"]
      assert_equal "test_pass", report.dig("result", "cases", 0, "name")
    end
  end

  def test_timeout_after_passing_target_preserves_real_counts
    %w[--direct --subprocess].each do |mode|
      [false, true].each do |fast|
        slow = "require 'minitest/autorun'\nclass SlowProbe < Minitest::Test; def test_slow; sleep 1.5; assert true; end; end\n"
        with_package("first/first_test.rb" => passing,
          "failure/slow_test.rb" => slow,
          "last/last_test.rb" => passing("marker")) do |root|
          output, status, summary = run_cli(root, "all", mode, "--timeout", "1", fast ? "--fail-fast" : "--no-fail-fast")
          refute status.success?, output
          assert_equal false, summary["success"]
          assert_equal 0, summary["errors"]
          assert_match(/timed out/, output)
          assert_operator summary["passed"], :>=, 1
          assert_equal !fast, File.exist?(File.join(root, "marker"))
        end
      end
    end
  end

  def test_case_diagnostics_are_redacted_before_publishing_the_digest
    body = passing.sub("assert true", 'flunk "token=controlled-fixture"')
    with_package("failure/secret_test.rb" => body) do |root|
      output, status, _, report = run_cli(root, "all", "--subprocess")
      assert_equal 1, status.exitstatus, output
      assert_includes report.dig("result", "cases", 0, "message"), "token=[redacted]"
      refute_includes report.fetch("result").to_json, "controlled-fixture"
    end
  end

  def test_child_signal_is_failure_without_completed_errors
    with_package("failure/signal_test.rb" => "Process.kill('TERM', Process.pid)\n") do |root|
      summary = assert_failed(root, "all", "--subprocess")
      assert_equal 0, summary["total"]
    end
  end

  def test_successful_timeout_text_and_assertion_failure
    with_package("first/first_test.rb" => passing(nil, "timeout is merely text")) do |root|
      output, status, summary = run_cli(root, "all", "--subprocess")
      assert status.success?, output
      assert_equal true, summary["success"]
    end
    with_package("first/first_test.rb" => passing.sub("assert true", "assert false")) do |root|
      output, status, summary = run_cli(root, "all", "--subprocess")
      refute status.success?, output
      assert_equal false, summary["success"]
      assert_equal 1, summary["failed"]
    end
  end

  def test_suite_consumer_observes_failed_package_verdict
    with_package("failure/failure_test.rb" => green_failure) do |root|
      runner_path = File.join(root, ".ace/test/runner.yml")
      runner_config = YAML.safe_load(File.read(runner_path))
      runner_config["execution"]["target_isolation"] = true
      File.write(runner_path, YAML.dump(runner_config))
      config = {"test_suite" => {"max_parallel" => 1,
        "packages" => [{"name" => "ace-verdict", "path" => root, "priority" => 1}],
        "test_options" => {"target" => "all", "format" => "progress", "save_reports" => true, "report_dir" => File.join(root, "reports")}}}
      File.write(File.join(root, ".ace/test/suite.yml"), YAML.dump(config))
      stdout, stderr, status = Open3.capture3({"BUNDLE_GEMFILE" => File.join(ROOT, "Gemfile")},
        RbConfig.ruby, File.join(ROOT, "bin/ace-test-suite"), chdir: root)
      refute status.success?, stdout + stderr
      summaries = Dir.glob(File.join(root, "reports", "**", "summary.json"))
      refute_empty summaries, stdout + stderr
      assert summaries.any? { |path| JSON.parse(File.read(path))["success"] == false }, stdout + stderr
    end
  end

  def test_operator_interrupt_exits_130_without_new_success_artifact
    %w[--direct --subprocess].each do |mode|
      with_package("first/ok_test.rb" => passing, "last/later_test.rb" => passing("marker"),
        "failure/slow_test.rb" => <<~RUBY) do |root|
        require "minitest/autorun"
        class InterruptProbe < Minitest::Test
          def test_sleep
            File.write("ready", "ready")
            sleep 2
          end
        end
      RUBY
        reports = File.join(root, "reports")
        stale = File.join(reports, "prior", "summary.json")
        FileUtils.mkdir_p(File.dirname(stale))
        File.write(stale, '{"success":true}')
        original = File.binread(stale)
        Open3.popen3({"BUNDLE_GEMFILE" => File.join(ROOT, "Gemfile")}, RbConfig.ruby, CLI, root,
          "all", mode, "--report-dir", reports, chdir: ROOT) do |input, stdout, stderr, wait|
          input.close
          Timeout.timeout(10) { sleep 0.01 until File.exist?(File.join(root, "ready")) || !wait.alive? }
          assert wait.alive?, "probe exited before controlled operator interrupt"
          Process.kill("INT", wait.pid)
          status = Timeout.timeout(5) { wait.value }
          output = stdout.read + stderr.read
          assert_equal 130, status.exitstatus, output
          assert_match(/interrupted/i, output)
        end
        summaries = Dir.glob(File.join(reports, "**", "summary.json")).reject { |path| path == stale }
        assert_equal 1, summaries.size
        interrupted = JSON.parse(File.read(summaries.first))
        assert_equal 130, interrupted.fetch("exit_code")
        assert_equal false, interrupted.fetch("success")
        assert_equal 1, interrupted.fetch("passed")
        details = JSON.parse(File.read(File.join(File.dirname(summaries.first), "report.json"))).fetch("result")
        assert_equal %w[slow_test.rb later_test.rb], details.fetch("pending_files").map { |file| File.basename(file) }
        assert_equal ["test_pass"], details.fetch("cases").map { |entry| entry.fetch("name") }
        refute File.exist?(File.join(root, "marker"))
        assert_equal original, File.binread(stale)
      end
    end
  end
end
