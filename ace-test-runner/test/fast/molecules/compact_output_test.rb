# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/test_runner/formatters/compact_output"

class CompactOutputTest < Minitest::Test
  Output = Ace::TestRunner::Formatters::CompactOutput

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
