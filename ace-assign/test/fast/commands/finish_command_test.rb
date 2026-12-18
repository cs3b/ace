# frozen_string_literal: true

require_relative "../../test_helper"

class FinishCommandTest < AceAssignTestCase
  def test_finish_completes_step
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      report_path = create_report(cache_dir, "Step done!")

      Ace::Assign.config["cache_dir"] = cache_dir

      # Start an assignment first
      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      result = nil
      output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          result = command.call(message: report_path)
        end
      end
      assert_nil result  # Verify success returns nil
      assert_includes output.first, "Step 010 (init) completed"
      assert_includes output.first, "No active step selected."
      assert_includes output.first, "Next pending step: 020 - build"
      refute_includes output.first, "Instructions:"

      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_explicit_step_completes_targeted_step
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      report_path = create_report(cache_dir, "Step done!")

      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(step: "010", message: report_path)
        end
      end

      assert_includes output.first, "Step 010 (init) completed"
      assert_includes output.first, "No active step selected."
      assert_includes output.first, "Next pending step: 020 - build"

      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_nonexistent_path_uses_inline_message
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)

      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step
      executor.start_step

      output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: "nonexistent.md")
        end
      end
      assert_includes output.first, "Step 010 (init) completed"

      assignment_cache = Dir.glob(File.join(cache_dir, "*/reports/010-init.r.md")).first
      report_saved = File.read(assignment_cache)
      assert_includes report_saved, "nonexistent.md"

      Ace::Assign.reset_config!
    end
  end

  def test_finish_reports_marked_batch_parent_as_next_pending_step
    with_temp_cache do |cache_dir|
      steps = [
        {"number" => "000", "name" => "onboard", "instructions" => "Load context"},
        {"number" => "010", "name" => "batch-tasks", "instructions" => "Batch container instructions", "batch_parent" => true, "parallel" => false, "fork_retry_limit" => 1},
        {"number" => "010.01", "name" => "work-on-148", "parent" => "010", "context" => "fork", "instructions" => "Task context:\nWork on task 148"},
        {"number" => "020", "name" => "finalize", "instructions" => "Finalize"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      report_path = create_report(cache_dir, "Step done!")

      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: report_path)
        end
      end

      assert_includes output.first, "Step 000 (onboard) completed"
      assert_includes output.first, "No active step selected."
      assert_includes output.first, "Next pending step: 010 - batch-tasks"

      Ace::Assign.reset_config!
    end
  end

  def test_finish_without_assignment
    with_temp_cache do |cache_dir|
      report_path = create_report(cache_dir)

      Ace::Assign.config["cache_dir"] = cache_dir

      error = assert_raises(Ace::Support::Cli::Error) do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: report_path)
        end
      end

      assert_equal 2, error.exit_code
      assert_includes error.message, "No active assignment"

      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_assignment_flag
    with_temp_cache do |cache_dir|
      report_path = create_report(cache_dir, "Step done!")

      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)

      config1 = create_test_config(cache_dir, name: "first-task")
      result1 = executor.start(config1)

      config2 = create_test_config(cache_dir, name: "second-task")
      result2 = executor.start(config2)
      target_id = result2[:assignment].id
      executor.start_step

      output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(
            message: report_path,
            assignment: target_id
          )
        end
      end

      assert_includes output.first, "Step 010 (init) completed"
      assert_includes output.first, "No active step selected."
      assert_includes output.first, "Next pending step: 020 - build"

      # Verify the targeted assignment advanced
      scanner = Ace::Assign::Molecules::QueueScanner.new
      target_state = scanner.scan(result2[:assignment].steps_dir, assignment: result2[:assignment])
      assert_nil target_state.current
      assert_equal "020", target_state.next_workable.number

      # Verify the first assignment was not affected (still paused on 010)
      first_state = scanner.scan(result1[:assignment].steps_dir, assignment: result1[:assignment])
      assert_nil first_state.current
      assert_equal "010", first_state.next_workable.number

      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_assignment_scope_completes_scoped_step
    with_temp_cache do |cache_dir|
      report_path = create_report(cache_dir, "Scoped progress")
      steps = [
        {"name" => "precheck", "instructions" => "Run precheck"},
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        },
        {"name" => "postcheck", "instructions" => "Run postcheck"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      start = executor.start(config_path)
      target_id = start[:assignment].id
      executor.start_step(step_number: "010")
      executor.advance(report_path)
      step_path = File.join(start[:assignment].steps_dir, "020-work-on-task.st.md")
      Ace::Assign::Molecules::StepWriter.new.mark_active(step_path)
      executor.start_step(fork_root: "020")

      output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(
            message: report_path,
            assignment: "#{target_id}@020"
          )
        end
      end

      assert_includes output.first, "Step 020.01 (onboard) completed"
      assert_includes output.first, "Active steps remaining: 020 work-on-task"

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(start[:assignment].steps_dir, assignment: start[:assignment])

      assert_equal :done, state.find_by_number("010").status
      assert_equal :done, state.find_by_number("020.01").status
      assert_equal :active, state.find_by_number("020").status
      assert_equal :pending, state.find_by_number("020.02").status

      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_stdin_input
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      cmd = Ace::Assign::CLI::Commands::Finish.new
      stdin = StringIO.new("stdin report")
      stdin.define_singleton_method(:tty?) { false }
      original_stdin = $stdin
      $stdin = stdin

      output = capture_io do
        with_fast_command_executor(cmd, cache_base: cache_dir) do
          cmd.call
        end
      end

      assert_includes output.first, "Step 010 (init) completed"
    ensure
      $stdin = original_stdin
      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_missing_report_input
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      cmd = Ace::Assign::CLI::Commands::Finish.new
      stdin = StringIO.new("")
      stdin.define_singleton_method(:tty?) { true }
      original_stdin = $stdin
      $stdin = stdin

      error = assert_raises(Ace::Support::Cli::Error) do
        with_fast_command_executor(cmd, cache_base: cache_dir) do
          cmd.call
        end
      end

      assert_equal 1, error.exit_code
      assert_includes error.message, "Missing report input"
    ensure
      $stdin = original_stdin
      Ace::Assign.reset_config!
    end
  end

  def test_finish_message_takes_precedence_over_stdin
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      report_path = create_report(cache_dir, "file report content")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      cmd = Ace::Assign::CLI::Commands::Finish.new
      stdin = StringIO.new("stdin report content")
      stdin.define_singleton_method(:tty?) { false }
      original_stdin = $stdin
      $stdin = stdin

      output = capture_io do
        with_fast_command_executor(cmd, cache_base: cache_dir) do
          cmd.call(message: report_path)
        end
      end

      assert_includes output.first, "Step 010 (init) completed"

      # Verify file content was used (report file path recorded, not stdin)
      assignment_cache = Dir.glob(File.join(cache_dir, "*/reports/010-init.r.md")).first
      report_saved = File.read(assignment_cache)
      assert_includes report_saved, "file report content"
      refute_includes report_saved, "stdin report content"
    ensure
      $stdin = original_stdin
      Ace::Assign.reset_config!
    end
  end

  def test_lifecycle_finish_auto_advances_and_start_fails_until_free
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      report_path = create_report(cache_dir, "Step done!")
      Ace::Assign.config["cache_dir"] = cache_dir

      # Create assignment via executor, then explicitly start 010
      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.start_step

      # Finish 010 via CLI — leaves 020 pending until explicitly started
      finish_output = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: report_path)
        end
      end
      assert_includes finish_output.first, "Step 010 (init) completed"
      assert_includes finish_output.first, "No active step selected."
      assert_includes finish_output.first, "Next pending step: 020 - build"

      start_output = capture_io do
        Ace::Assign::CLI::Commands::Start.new.call
      end
      assert_includes start_output.first, "Step 020 (build) started"

      # Finish 020 via CLI — leaves 030 pending until explicitly started
      finish_output2 = capture_io do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: report_path)
        end
      end
      assert_includes finish_output2.first, "Step 020 (build) completed"
      assert_includes finish_output2.first, "No active step selected."
      assert_includes finish_output2.first, "Next pending step: 030 - test"
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_finish_exact_step_with_multiple_active_steps_in_selected_assignment
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      selected = executor.start(create_test_config(cache_dir, name: "selected"))[:assignment]
      other = executor.start(create_test_config(cache_dir, name: "other"))[:assignment]
      capture_io do
        Ace::Assign::CLI::Commands::Start.new.call(step: "010", assignment: selected.id)
        Ace::Assign::CLI::Commands::Start.new.call(step: "020", assignment: selected.id)
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          error = assert_raises(Ace::Assign::StepErrors::InvalidState) do
            command.call(step: "020", assignment: "#{selected.id}@010", message: "Wrong scope")
          end
          assert_includes error.message, "outside scoped subtree"
          command.call(step: "020", assignment: selected.id, message: "Verified fix")
        end
      end
      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(selected.steps_dir, assignment: selected)
      assert_equal :active, state.find_by_number("010").status
      assert_equal :done, state.find_by_number("020").status
      other_state = scanner.scan(other.steps_dir, assignment: other)
      assert_equal :pending, other_state.find_by_number("020").status
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_finish_rejects_pending_parent_after_child_injection
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      report_path = create_report(cache_dir, "Parent completion attempt")
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)
      executor.add("child-step", "Child work", after: "010", as_child: true)

      error = assert_raises(Ace::Assign::StepErrors::InvalidState) do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(step: "010", message: report_path)
        end
      end

      assert_equal "Cannot finish step 010: status is pending, expected active.", error.message
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_empty_message_rejected
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: "")
        end
      end

      assert_equal 1, error.exit_code
      assert_equal "Missing report input: provide --message <string|file> or pipe stdin.", error.message
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_finish_with_whitespace_message_rejected
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        command = Ace::Assign::CLI::Commands::Finish.new
        with_fast_command_executor(command, cache_base: cache_dir) do
          command.call(message: "   ")
        end
      end

      assert_equal 1, error.exit_code
      assert_equal "Missing report input: provide --message <string|file> or pipe stdin.", error.message
    ensure
      Ace::Assign.reset_config!
    end
  end

  def test_restart_twice_around_each_child_and_parent_write
    [1, 2, 3, 4].product([:before, :after]).each do |index, timing|
      with_temp_cache do |cache|
        executor = build_fast_executor(cache_base: cache)
        assignment = executor.start(create_test_config(cache, steps: [
          {"number" => "010", "name" => "parent", "instructions" => "Parent"},
          {"number" => "010.01", "name" => "child", "instructions" => "Effect", "parent" => "010"},
          {"number" => "020", "name" => "other", "instructions" => "Separate effect"}
        ]))[:assignment]
        executor.start_step(step_number: "010.01")
        other = executor.start_step(step_number: "020")[:started]
        original = File.read(other.file_path)
        crash_finish(executor, index, timing)
        if (index == 1 && timing == :after) || (index == 2 && timing == :before)
          assert_equal ["010.01"], executor.status[:state].recovery_steps.map(&:number)
          assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.fail("do not replay") }
          assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.finish_step(report_content: "Verified") }
        end
        reports = Dir.glob(File.join(assignment.reports_dir, "*.r.md")).to_h { |path| [path, File.read(path)] }
        2.times do
          finish_again(cache, assignment.id)
          state = build_fast_executor(cache_base: cache).status[:state]
          assert_equal assignment.id, state.assignment.id
          assert_equal %w[010 010.01], state.done.map(&:number)
          assert_equal "Verified", state.done.last.report
          assert_equal original, File.read(other.file_path)
          reports.each { |path, bytes| assert_equal bytes, File.read(path) }
          assert_equal 2, Dir.glob(File.join(assignment.reports_dir, "*.r.md")).size
        end
      end
    end
  end

  def test_orphan_cannot_change_report_replay_effect_or_take_over_live_worker
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignment = executor.start(create_test_config(cache))[:assignment]
      step = executor.start_step[:started]
      executor.step_writer.record_fork_pid_info(step.file_path, launch_pid: Process.pid, tracked_pids: [])
      crash_finish(executor, 1, :after, number: "010")
      error = assert_raises(Ace::Assign::StepErrors::InvalidState) { finish_again(cache, assignment.id, number: "010") }
      assert_includes error.message, "Worker"
      assert_equal :active, executor.status[:state].current.status
      assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.start_step(step_number: "020") }
      File.open(step.file_path, "a") { |file| file.puts "Changed attempt" }
      assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.status }
    end
  end

  def test_only_verified_linked_attempts_resolve_failure_and_complete_parent
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignment = executor.start(create_test_config(cache, steps: [
        {"number" => "010", "name" => "parent", "instructions" => "Parent"},
        {"number" => "010.01", "name" => "child", "instructions" => "Effect", "parent" => "010"},
        {"number" => "020", "name" => "child", "instructions" => "Effect"}
      ]))[:assignment]
      executor.start_step(step_number: "010.01")
      failed = executor.fail("first failure")[:failed]
      original = File.read(failed.file_path)
      executor.start_step(step_number: "020")
      assert_equal ["010.01"], executor.finish_step(report_content: "Unrelated")[:state].unresolved_failures.map(&:number)
      executor.retry_step("010.01")
      assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.retry_step("010.01") }
      executor.start_step(step_number: "010.02")
      executor.fail("second failure")
      executor.retry_step("010.02")
      executor.start_step(step_number: "010.03")
      crash_finish(executor, 1, :after, number: "010.03")
      assert_raises(Ace::Assign::StepErrors::InvalidState) do
        finish_again(cache, assignment.id, number: "010.03", message: "Other result")
      end
      2.times { finish_again(cache, assignment.id, number: "010.03") }
      state = executor.status[:state]
      assert state.complete?
      assert_equal %w[010.01 010.02], state.failed.map(&:number)
      assert_empty state.unresolved_failures
      assert_equal original, File.read(failed.file_path)
      executor.step_renumberer.renumber(assignment.steps_dir, ["010"])
      renamed = executor.status[:state]
      assert_equal "011.02", renamed.find_by_number("011.03").retry_of
      assert_empty renamed.unresolved_failures
    end
  end

  def test_validation_failure_is_a_cli_error_and_replay_accepts_an_unpadded_explicit_number
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignment = executor.start(create_test_config(cache))[:assignment]
      executor.start_step
      error = assert_raises(Ace::Assign::StepErrors::InvalidState) do
        finish_again(cache, assignment.id, number: "010", message: "\xff".b)
      end
      assert_includes error.message, "invalid UTF-8"
      refute_includes error.message, "Interrupted finish"
      error = assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.finish_step(report_content: "  ") }
      assert_includes error.message, "cannot be empty"
      refute_includes error.message, "Interrupted finish"
      assert_empty Dir.children(assignment.reports_dir)
      crash_finish(executor, 1, :after, number: "010")
      2.times { finish_again(cache, assignment.id, number: "10") }
      assert_equal "Verified", executor.status[:state].done.first.report
    end
  end

  private

  def crash_finish(executor, index, timing, number: "010.01")
    writer = executor.step_writer
    original = writer.method(:atomic_write)
    writes = 0
    interrupt = lambda do |path, content|
      writes += 1
      raise IOError, "interrupted" if writes == index && timing == :before
      original.call(path, content)
      raise IOError, "interrupted" if writes == index && timing == :after
    end
    writer.stub(:atomic_write, interrupt) do
      assert_raises(IOError) { executor.finish_step(report_content: "Verified", step_number: number) }
    end
  end

  def finish_again(cache, id, number: "010.01", message: "Verified")
    command = Ace::Assign::CLI::Commands::Finish.new
    with_fast_command_executor(command, cache_base: cache) do
      command.call(step: number, assignment: id, message: message, quiet: true)
    end
  end
end
