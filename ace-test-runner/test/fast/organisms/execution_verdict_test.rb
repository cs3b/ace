# frozen_string_literal: true
require_relative '../../test_helper'

class ExecutionVerdictTest < Minitest::Test
  def parsed
    {summary: {runs: 3, passed: 3, failures: 0, errors: 0, skips: 0, assertions: 4},
      failures: [], deprecations: [], duration: 0.1, test_times: []}
  end

  def cases
    3.times.map { {status: "passed", assertions: 1} }
  end

  def aggregate(outcomes, fail_fast: false)
    parser = Object.new
    value = parsed
    parser.define_singleton_method(:parse_output) { |_| value }
    executor = Object.new
    observations = cases
    executor.define_singleton_method(:execute_with_progress) do |files, _options|
      success = outcomes.fetch(files.first)
      {stdout: 'green partial summary', stderr: 'diagnostic', success: success, duration: 0.1,
        exit_code: success ? 0 : 2, cases: observations}
    end
    runner = Ace::TestRunner::Organisms::SequentialTargetExecutor.new(test_executor: executor, result_parser: parser)
    runner.execute_targets(outcomes.keys.map { |key| {name: key, files: [key]} }, fail_fast: fail_fast)
  end

  def test_later_success_cannot_hide_unsuccessful_execution
    result = aggregate({first: false, second: true})
    refute result[:success]
    assert_equal 6, result.dig(:parsed_result, :summary, :passed)
    assert_nil result[:stopped_at_target]
  end

  def test_fail_fast_retains_execution_failure
    result = aggregate({first: false, second: true}, fail_fast: true)
    refute result[:success]
    assert_equal :first, result[:stopped_at_target]
    assert_equal 3, result.dig(:parsed_result, :summary, :passed)
  end

  def test_orchestrator_preserves_execution_failure_without_inventing_tests
    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.allocate
    result = orchestrator.send(:build_result, parsed, {exit_code: 2, cases: cases, stdout: '', stderr: 'execution timed out', duration: 1}, Time.now)
    refute result.success?
    assert result.has_failures?
    assert_equal 3, result.total_tests
    assert_equal 0, result.errors
    assert_equal false, result.to_h[:execution_success]
    assert_match(/execution/i, result.summary_line)
    assert_match(/execution timed out/, result.execution_error)
  end

  def test_successful_timeout_text_is_not_failure
    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.allocate
    result = orchestrator.send(:build_result, parsed, {exit_code: 0, cases: cases, stdout: 'timeout', stderr: 'timeout', duration: 1}, Time.now)
    assert result.success?
    assert_nil result.execution_error
    assert aggregate({first: true, second: true})[:success]
  end
  def test_subprocess_fail_fast_takes_precedence_over_single_batch
    executor = Ace::TestRunner::Molecules::TestExecutor.new(launch_env: {})
    executor.define_singleton_method(:execute_per_file_with_progress) { |*_args| :per_file }
    executor.define_singleton_method(:execute_tests) { |*_args| :batch }
    files = [__FILE__]
    assert_equal :per_file, executor.execute_with_progress(files, fail_fast: true, run_in_single_batch: true)
    assert_equal :per_file, executor.execute_with_progress(files, per_file: true, fail_fast: false)
    assert_equal :batch, executor.execute_with_progress(files, fail_fast: false, run_in_single_batch: true)
  end

  def test_execution_status_precedence
    [{}, {failed: 1}, {execution_success: false, failed: 1},
      {execution_success: false, interrupted: true, failed: 1}].zip([0, 1, 2, 130]).each do |attrs, code|
      result = Ace::TestRunner::Models::TestResult.new(attrs)
      assert_equal code, result.exit_code
      assert_equal code.zero?, result.success?
      assert_equal !code.zero?, result.has_failures?
      assert_equal code <= 1, result.execution_error.nil?
    end
  end

  def test_verdict_checks_signals_skips_and_incomplete_observations
    verdict = Ace::TestRunner::Molecules::MinitestVerdict
    observation = {complete: true, cases: cases}
    status = Struct.new(:exitstatus, :termsig)
    result = verdict.apply({status: status.new(nil, Signal.list.fetch("TERM"))}, observation, {}, files: ["a.rb"])
    assert_equal 2, result[:exit_code]
    assert_includes result[:stderr], "SIGTERM"
    assert_raises(Interrupt) { verdict.apply({status: status.new(nil, Signal.list.fetch("INT"))}, observation, {}, files: []) }
    assert_match(/No completed/, verdict.incomplete_reason({complete: false}, status.new(0), 0, {}))
    observation[:cases] << {status: "skipped", class_name: "Linux", name: "test_poll"}
    assert_match(/Unexpected skipped/, verdict.incomplete_reason(observation, status.new(0), 0, {}))
    assert_nil verdict.incomplete_reason(observation, status.new(0), 0, allowed_skips: {"*" => ["Linux#test_poll"]})
  end

  def test_deadline_reaps_the_child_before_it_finishes
    runner = Ace::TestRunner::Molecules::TestExecutor.new(launch_env: {}, timeout: 0.2)
    result = runner.execute_command([RbConfig.ruby, "-e", "sleep 5"])
    assert result[:timed_out]
    assert_operator result[:duration], :<, 3
  end

  def test_publication_interrupt_does_not_retry_existing_cards
    runner = Ace::TestRunner::Organisms::TestOrchestrator.allocate
    runner.instance_variable_set(:@components_initialized, true)
    runner.instance_variable_set(:@resume_context, {})
    runner.instance_variable_set(:@running_files, ["a.rb"])
    runner.define_singleton_method(:run_with_package_context) { publish_result(["a.rb"]) }
    runner.define_singleton_method(:redact_case_diagnostics) { raise Interrupt }
    runner.define_singleton_method(:record_interruption) { raise "re-entered publication" }
    assert_raises(Interrupt) { runner.run }
  end

  def test_interruption_preserves_earlier_per_file_results
    worker = Object.new
    worker.define_singleton_method(:execute_single_file) do |file, _|
      raise Interrupt unless file == __FILE__

      {cases: [{status: "passed", assertions: 1}], success: true, exit_code: 0, duration: 0.1}
    end
    later = File.expand_path("../../test_helper.rb", __dir__)
    result = Ace::TestRunner::Molecules::TestExecutor.execute_per_file([__FILE__, later], {}, runner: worker)
    assert_equal 130, result[:exit_code]
    assert_equal [later], result[:pending_files]
    assert_equal 1, result[:cases].size
  end
end
