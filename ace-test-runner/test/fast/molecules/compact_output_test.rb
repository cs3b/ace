# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/test_runner/formatters/compact_output"
require "ace/test_runner/formatters/compact_formatter"

class CompactOutputTest < Minitest::Test
  Output = Ace::TestRunner::Formatters::CompactOutput

  def test_script_only_operation_reports_its_outcome_without_a_test_fraction
    formatter = Ace::TestRunner::Formatters::CompactFormatter.new(target: "assets", execution_id: "run-id")
    formatter.report_path = File.join(Dir.pwd, "reports", "run-id")
    %w[passed failed unavailable].each do |status|
      result = Ace::TestRunner::Models::TestResult.new(
        operations: [{name: "assets", status: status}], execution_success: status != "unavailable"
      )
      text = formatter.format_stdout(result)
      verdict = {"passed" => "PASS", "failed" => "FAIL", "unavailable" => "INCOMPLETE"}.fetch(status)
      assert_includes text, "#{verdict} assets 1 operation"
      assert_includes text, "1 failed" if status == "failed"
      refute_match(/0\/0|1 operations/, text)
      assert_includes text, "reports/run-id/summary.json"
      assert_equal 0, result.total_tests
    end
  end

  def test_script_with_native_cases_keeps_both_counts
    formatter = Ace::TestRunner::Formatters::CompactFormatter.new(target: "checks", execution_id: "run-id")
    result = Ace::TestRunner::Models::TestResult.new(
      passed: 3, skipped: 1, operations: [{status: "passed"}, {status: "failed"}]
    )
    text = formatter.format_stdout(result)
    assert_includes text, "FAIL checks 3/4 passed, 0 failed, 1 skipped, 2 operations (1 failed)"
  end

  def test_reports_multibyte_failures_within_one_kilobyte
    path = ".ace-local/test/reports/run-failure/summary.json"
    lines = 40.times.map { |index| "F#{index}: " + "żółć" * 800 }
    summary = Output.message("FAIL fast", report: path, issues: lines)

    assert summary.valid_encoding?
    assert_operator summary.bytesize, :<=, 1024
    assert_operator summary.lines.size, :<=, 5
    assert_equal "Details: #{path}\n", summary.lines.last
    assert_includes summary, "F0"
  end

  def test_success_is_one_line_and_keeps_a_usable_pointer
    path = ".ace-local/test/reports/two  spaces/summary.json"
    summary = Output.message("PASS fast\n", report: ["/" + "x" * 1200, path], success: true)

    assert_equal "PASS fast | Details: #{path}\n", summary
  end

  def test_strips_terminal_sequences_and_redacts_values
    message = "\e[31mTOKEN=example\e[0m\npassword='two words'\u0000"
    summary = Output.message("FAIL fast", issues: [message])

    assert_equal "FAIL fast\nTOKEN=[redacted] password=[redacted]\n", summary
  end
end
