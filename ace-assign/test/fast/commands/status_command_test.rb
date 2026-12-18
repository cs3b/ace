# frozen_string_literal: true

require_relative "../../test_helper"
require "json"

class StatusCommandTest < AceAssignTestCase
  def run_status_command(cache_base:, **kwargs)
    command = Ace::Assign::CLI::Commands::Status.new
    with_fast_command_executor(command, cache_base: cache_base) do
      command.call(**kwargs)
    end
  end

  def capture_status_command(cache_base:, **kwargs)
    capture_io do
      run_status_command(cache_base: cache_base, **kwargs)
    end
  end

  def complete_all_steps(executor, report_path, count)
    count.times do
      executor.start_step
      executor.advance(report_path)
    end
  end

  def test_status_without_assignment
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      error = assert_raises(Ace::Support::Cli::Error) do
        run_status_command(cache_base: cache_dir)
      end

      assert_equal 2, error.exit_code
      assert_includes error.message, "No active assignment"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_compact_is_default_and_under_ten_lines
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "onboard", "instructions" => "Load context"},
        {"name" => "plan", "instructions" => "Plan work"},
        {"name" => "work", "instructions" => "Do work"},
        {"name" => "verify", "instructions" => "Verify output"},
        {"name" => "release", "instructions" => "Release"},
        {"name" => "retro", "instructions" => "Retrospective"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)

      output = capture_status_command(cache_base: cache_dir).first
      lines = output.lines.map(&:chomp)

      assert_operator lines.length, :<=, 10
      assert_includes lines.first, "Assignment:"
      assert_includes lines.first, "Status:"
      assert_includes lines.first, "Status: paused"
      assert_includes lines.first, "Next: 010 onboard"
      assert_equal "Last done: none", lines[1]
      assert_equal "Pending steps:", lines[2]
      assert_includes output, "010 next onboard"
      assert_includes lines.last, "Steps:"
      assert_includes lines.last, "Pending: 6"
      refute_includes output, "Instructions:"
      refute_includes output, "QUEUE - Assignment:"
      refute_includes output, "Preview:"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_modes_never_claim_completion_for_terminal_failed_aggregate
    # Review fix (8yf.t.3ew, 8yf8qb7c): the display modes gate completion
    # claims on the truthful aggregate state — a terminal failed
    # aggregate must not show 'Next: complete' or 'Assignment completed!'
    # next to its own 'Status: failed'.
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "analyze", "instructions" => "Analyze requirements"},
        {"name" => "implement", "instructions" => "Implement change"},
        {"name" => "verify", "instructions" => "Verify output"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      report = create_report(cache_dir, "done")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(report)
      executor.start_step
      executor.fail(create_report(cache_dir, "blocked: needs decision"))
      executor.start_step
      executor.advance(report)

      progress_output = capture_status_command(cache_base: cache_dir,
        assignment: result[:assignment].id, mode: "progress").first
      full_output = capture_status_command(cache_base: cache_dir,
        assignment: result[:assignment].id, mode: "full").first

      assert_includes progress_output, "State: failed"
      refute_includes progress_output, "Next: complete"
      refute_includes full_output, "Assignment completed!"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_progress_mode_prints_single_line
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)

      output = capture_status_command(cache_base: cache_dir, mode: "progress").first
      assert_equal 1, output.lines.count
      assert_includes output, "State: paused"
      assert_includes output, "Progress: 0/3 done"
      assert_includes output, "Next: 010 init"
      refute_includes output, "Preview:"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_uses_marked_batch_parent_as_next_step_globally
    with_temp_cache do |cache_dir|
      steps = [
        {"number" => "000", "name" => "onboard", "instructions" => "Load context"},
        {"number" => "010", "name" => "batch-tasks", "instructions" => "Batch container instructions", "batch_parent" => true, "parallel" => false, "fork_retry_limit" => 1},
        {"number" => "010.01", "name" => "work-on-148", "parent" => "010", "context" => "fork", "instructions" => "Task context:\nWork on task 148"},
        {"number" => "020", "name" => "finalize", "instructions" => "Finalize"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      report = create_report(cache_dir, "done")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(report)

      output = capture_status_command(cache_base: cache_dir, assignment: result[:assignment].id).first

      assert_includes output, "Next: 010 batch-tasks"
      refute_includes output, "Next: 010.01 work-on-148"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_uses_pending_fork_root_as_next_step_globally
    with_temp_cache do |cache_dir|
      steps = [
        {"number" => "010", "name" => "precheck", "instructions" => "Precheck"},
        {"number" => "020", "name" => "review-cycle", "instructions" => "Review cycle", "context" => "fork"},
        {"number" => "020.01", "name" => "review-pr", "parent" => "020", "instructions" => "Review PR"},
        {"number" => "030", "name" => "postcheck", "instructions" => "Postcheck"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      report = create_report(cache_dir, "done")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(report)

      output = capture_status_command(cache_base: cache_dir, assignment: result[:assignment].id).first

      assert_includes output, "Next: 020 review-cycle"
      refute_includes output, "Next: 020.01 review-pr"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_uses_default_target_env_when_assignment_flag_missing
    with_temp_cache do |cache_dir|
      steps = [
        {"number" => "010", "name" => "precheck", "instructions" => "Precheck"},
        {"number" => "020", "name" => "review-cycle", "instructions" => "Review cycle", "context" => "fork"},
        {"number" => "020.01", "name" => "review-pr", "parent" => "020", "instructions" => "Review PR"},
        {"number" => "020.02", "name" => "release", "parent" => "020", "instructions" => "Release"},
        {"number" => "030", "name" => "postcheck", "instructions" => "Postcheck"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      previous = ENV["ACE_ASSIGN_DEFAULT_TARGET"]
      ENV["ACE_ASSIGN_DEFAULT_TARGET"] = "#{result[:assignment].id}@020"

      output = capture_status_command(cache_base: cache_dir).first

      assert_includes output, "Next: 020.01 review-pr"
      refute_includes output, "Next: 010 precheck"
      refute_includes output, "030 next postcheck"
    ensure
      if previous.nil?
        ENV.delete("ACE_ASSIGN_DEFAULT_TARGET")
      else
        ENV["ACE_ASSIGN_DEFAULT_TARGET"] = previous
      end
      Ace::Assign.reset_config!
    end
  end

  def test_status_compact_completed_assignment_reads_cleanly
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      report = create_report(cache_dir, "done")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      complete_all_steps(executor, report, 3)

      output = capture_status_command(cache_base: cache_dir, assignment: result[:assignment].id).first
      lines = output.lines.map(&:chomp)

      assert_includes lines[0], "Assignment: #{result[:assignment].id}"
      assert_includes lines[0], "Status: completed"
      assert_equal "Last done: 030 test", lines[1]
      assert_includes lines[2], "Steps:"
      assert_includes lines[2], "3/3 done"
      refute_includes output, "Pending: none"
      refute_includes output, "current: none"
      refute_includes output, "Preview:"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_compact_failed_terminal_aggregate_reports_failed_history_with_pending_linked_retry
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "analyze", "instructions" => "Analyze requirements"},
        {"name" => "implement", "instructions" => "Implement change"},
        {"name" => "verify", "instructions" => "Verify output"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      report = create_report(cache_dir, "done")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(report)
      executor.start_step

      failed_report = create_report(cache_dir, "HITL: stalled implementation requires fix")
      executor.fail(failed_report)
      output = capture_io do
        Ace::Assign::CLI::Commands::RetryCmd.new.call(step_ref: "020")
      end

      status_output = capture_status_command(cache_base: cache_dir, assignment: result[:assignment].id).first

      assert_includes output.first, "retry of 020"
      # Regression (8yf.t.3ew): a terminal aggregate with failures is
      # reported as failed, and the owner's pending linked retry is the
      # next work the preview shows; the failure stays counted.
      assert_includes status_output, "Status: failed"
      assert_includes status_output, "Pending steps:"
      assert_includes status_output, "Pending: 2"
      assert_includes status_output, "Failed: 1"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_reports_recovered_success_after_done_linked_retry
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "analyze", "instructions" => "Analyze requirements"},
        {"name" => "implement", "instructions" => "Implement change"},
        {"name" => "verify", "instructions" => "Verify output"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      report = create_report(cache_dir, "done")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(report)
      executor.start_step

      failed_report = create_report(cache_dir, "HITL: stalled implementation requires fix")
      executor.fail(failed_report)
      capture_io do
        Ace::Assign::CLI::Commands::RetryCmd.new.call(step_ref: "020")
      end
      executor.start_step
      executor.advance(report)
      executor.start_step
      executor.advance(report)

      status_output = capture_status_command(cache_base: cache_dir, assignment: result[:assignment].id).first
      payload = JSON.parse(capture_status_command(cache_base: cache_dir,
        format: "json", assignment: result[:assignment].id).first)

      # Regression (8yf.t.3ew review fix, recovered-success exit): the
      # retry of the failed step succeeded and every step is terminal, so
      # the aggregate truthfully reports completed again — the managed
      # recovery has a normal-lifecycle exit. The failed history stays
      # visible in the counts, never fabricated away.
      assert_includes status_output, "Status: completed"
      assert_includes status_output, "Failed: 1"
      assert_equal "completed", payload.dig("assignment", "state")
      refute payload.dig("assignment", "recovery"), "a recovered aggregate is not recovery-eligible"
      failed_row = payload["steps"].find { |s| s["number"] == "020" }
      assert_equal "failed", failed_row["status"], "failed history is preserved"
      retry_row = payload["steps"].find { |s| s["added_by"] == "retry_of:020" }
      assert_equal "done", retry_row["status"]
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_full_mode_prints_tree_without_instructions
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "fork" => {"provider" => "codex:gpt-fit"},
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      output = capture_status_command(cache_base: cache_dir, mode: "full", assignment: "#{result[:assignment].id}@010").first

      assert_includes output, "QUEUE - Assignment:"
      assert_includes output, "Next Step: 010.01 - onboard"
      assert_includes output, "Fork Provider: codex:gpt-fit"
      refute_includes output, "Instructions:"
      refute_includes output, "Fork subtree detected"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_full_mode_shows_hitl_guidance
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "decision-point", "instructions" => "Need human judgment"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      step_path = File.join(cache_dir, result[:assignment].id, "steps", "010-decision-point.st.md")
      Ace::Assign::Molecules::StepWriter.new.update_frontmatter(
        step_path,
        {"stall_reason" => "HITL: htl123 .ace-local/hitl/next/htl123-need-decision.md"}
      )
      executor.start_step

      output = capture_status_command(cache_base: cache_dir, mode: "full", assignment: result[:assignment].id).first

      assert_includes output, "HITL Guidance:"
      assert_includes output, "ace-hitl show htl123"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_json_reports_active_steps_and_next_step
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      output = capture_status_command(cache_base: cache_dir, format: "json")
      payload = JSON.parse(output.first)

      assert_equal result[:assignment].id, payload.dig("assignment", "id")
      assert_equal "paused", payload.dig("assignment", "state")
      refute payload.dig("assignment", "recovery"), "only a failed assignment with a pending linked retry is recovery-eligible"
      assert_equal "0/3 done", payload["progress"]
      assert_equal [], payload["active_steps"]
      assert_equal "010", payload.dig("next_step", "number")
      assert_equal "init", payload.dig("next_step", "name")
      refute payload.key?("attempt"), "local status must not project attempt authority"
      refute payload.key?("base_head"), "local status must not project journal head evidence"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_json_marks_failed_assignment_with_linked_retry_recovery_eligible
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(create_report(cache_dir, "done"))
      executor.start_step
      executor.fail(create_report(cache_dir, "blocked: needs decision"))
      executor.start_step
      executor.advance(create_report(cache_dir, "done"))

      before_retry = JSON.parse(capture_status_command(cache_base: cache_dir,
        format: "json", assignment: result[:assignment].id).first)
      refute before_retry.dig("assignment", "recovery"), "failed without a linked retry is not recovery-eligible"

      Ace::Assign::CLI::Commands::RetryCmd.new.call(step_ref: "020", assignment: result[:assignment].id)

      payload = JSON.parse(capture_status_command(cache_base: cache_dir,
        format: "json", assignment: result[:assignment].id).first)
      assert_equal "failed", payload.dig("assignment", "state")
      assert payload.dig("assignment", "recovery"), "pending linked retry of the failed step enables managed recovery"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_json_marks_failed_assignment_with_downstream_pending_work_recovery_eligible
    # Review finding 8yfyb7an: pin the fg3/8yfgs61 shape at the command
    # level where the commissioned defect was observed live — a failed step
    # with a pending linked retry plus a legitimate downstream pending step
    # (e.g. a publish-approval gate) reports recovery:true.
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir, steps: [
        {"name" => "init", "instructions" => "Initialize project"},
        {"name" => "build", "instructions" => "Build the project"},
        {"name" => "publish-approval", "instructions" => "Publish approval gate"}
      ])
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(create_report(cache_dir, "done"))
      executor.start_step
      executor.fail(create_report(cache_dir, "blocked: needs decision"))

      before_retry = JSON.parse(capture_status_command(cache_base: cache_dir,
        format: "json", assignment: result[:assignment].id).first)
      refute before_retry.dig("assignment", "recovery"),
        "failed without a linked retry is not recovery-eligible even with downstream pending work"

      Ace::Assign::CLI::Commands::RetryCmd.new.call(step_ref: "020", assignment: result[:assignment].id)

      payload = JSON.parse(capture_status_command(cache_base: cache_dir,
        format: "json", assignment: result[:assignment].id).first)
      assert_equal "failed", payload.dig("assignment", "state")
      assert payload.dig("assignment", "recovery"),
        "pending linked retry with downstream gated work (publish-approval) stays recovery-eligible"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_json_with_nil_numbered_pending_step_stays_clean_and_eligible
    # Review finding 8yfzdwqm (z4n REJECT on PR91 head b64b8bb3): an
    # operator-created unnumbered scratch step file (StepFileParser ->
    # number: nil) crashed `status --format json` with NoMethodError inside
    # recovery_eligible?. The scan keeps the stray; the status JSON path must
    # stay clean, keep listing it, and the commissioned shape must stay
    # recovery-eligible.
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir, steps: [
        {"name" => "init", "instructions" => "Initialize project"},
        {"name" => "build", "instructions" => "Build the project"},
        {"name" => "publish-approval", "instructions" => "Publish approval gate"}
      ])
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      executor.start_step
      executor.advance(create_report(cache_dir, "done"))
      executor.start_step
      executor.fail(create_report(cache_dir, "blocked: needs decision"))
      Ace::Assign::CLI::Commands::RetryCmd.new.call(step_ref: "020", assignment: result[:assignment].id)

      steps_dir = Ace::Assign::Molecules::AssignmentManager.new(cache_base: cache_dir)
        .load(result[:assignment].id).steps_dir
      File.write(File.join(steps_dir, "scratch.st.md"), <<~STEP)
        ---
        name: scratch
        status: pending
        ---

        Operator-created stray step file without a numbered filename prefix.
      STEP

      payload = JSON.parse(capture_status_command(cache_base: cache_dir,
        format: "json", assignment: result[:assignment].id).first)
      assert_equal "failed", payload.dig("assignment", "state")
      assert payload.dig("assignment", "recovery"),
        "a nil-numbered stray step must not defeat recovery eligibility"
      stray = payload["steps"].find { |s| s["name"] == "scratch" }
      assert stray, "the nil-numbered step stays listed in the status steps"
      assert_equal "pending", stray["status"]
      refute stray.key?("number"), "unnumbered steps carry no number key in JSON"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_status_json_with_scope_uses_scope_root_fork_provider_for_next_step
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "fork" => {"provider" => "codex:gpt-fit"},
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      output = capture_status_command(cache_base: cache_dir, format: "json", assignment: "#{result[:assignment].id}@010")
      payload = JSON.parse(output.first)

      assert_equal [], payload["active_steps"]
      assert_equal "010.01", payload.dig("next_step", "number")
      assert_equal "codex:gpt-fit", payload.dig("next_step", "fork_provider")
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_terminal_failure_is_unresolved_until_a_matching_retry_succeeds
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignment = executor.start(create_test_config(cache, steps: [{"name" => "create", "instructions" => "Create"}]))[:assignment]
      executor.start_step
      executor.fail("timeout")
      options = {cache_base: cache, format: "json", assignment: assignment.id}
      failed = JSON.parse(capture_status_command(**options).first)
      assert_equal "failed", failed.dig("assignment", "state")
      assert_equal ["010"], failed["unresolved_failures"]

      executor.retry_step("010")
      executor.start_step
      executor.finish_step(report_content: "Verified")
      resolved = JSON.parse(capture_status_command(**options).first)
      assert_equal "completed", resolved.dig("assignment", "state")
      assert_equal "retry_of:010", resolved["steps"].last["added_by"]
      assert_equal "010", resolved["steps"].last["retry_of"]
      assert_empty resolved["unresolved_failures"]
      assert_equal %w[failed done], resolved["steps"].map { |step| step["status"] }
    end
  end
end
