# frozen_string_literal: true

require_relative "../../test_helper"

class ForkRunCommandTest < AceAssignTestCase
  include Ace::TestSupport::ConfigHelpers

  def run_fork_run_command(cache_base:, launcher: nil, **kwargs)
    command = Ace::Assign::CLI::Commands::ForkRun.new(launcher: launcher)
    with_fast_command_executor(command, cache_base: cache_base) do
      command.call(**kwargs)
    end
  end

  def capture_fork_run_command(cache_base:, launcher: nil, **kwargs)
    capture_io do
      run_fork_run_command(cache_base: cache_base, launcher: launcher, **kwargs)
    end
  end

  def with_env(vars)
    original = {}
    vars.each_key do |key|
      original[key] = ENV[key]
    end
    vars.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  class CompletingLauncher
    def initialize(cache_base:)
      @cache_base = cache_base
    end

    def launch(assignment_id:, fork_root:, provider: nil, cli_args: nil, timeout: nil, cache_dir: nil, **_kwargs)
      manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
      assignment = manager.load(assignment_id)

      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: @cache_base)
      executor.assignment_manager.define_singleton_method(:find_active) { assignment }

      report_path = File.join(@cache_base, "fork-launch-report.md")
      File.write(report_path, "Completed by test launcher")

      loop do
        state = executor.status[:state]
        break if state.subtree_complete?(fork_root) || state.subtree_failed?(fork_root)
        current = state.current_in_subtree(fork_root)
        if current.nil? || (current.number == fork_root && state.children_of(fork_root).any?)
          executor.start_step(fork_root: fork_root)
          next
        end

        executor.advance(report_path, fork_root: fork_root)
      end
    end
  end

  class NoopLauncher
    def launch(**_kwargs)
    end
  end

  class SpyLauncher
    attr_reader :calls

    def initialize
      @calls = []
    end

    def launch(**kwargs)
      @calls << kwargs
    end
  end

  class CallbackLauncher
    attr_reader :calls

    def initialize(pane: "%8")
      @pane = pane
      @calls = []
    end

    def callback_pane(runtime: nil)
      @pane
    end

    def launch(**kwargs)
      @calls << kwargs
      {runtime: "tmux", pane_target: "%42", callback_mode: true, callback_pane: @pane}
    end
  end

  class DirectSubtreeCompletingLauncher
    def initialize(cache_base:)
      @cache_base = cache_base
    end

    def launch(assignment_id:, fork_root:, **_kwargs)
      manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
      scanner = Ace::Assign::Molecules::QueueScanner.new
      writer = Ace::Assign::Molecules::StepWriter.new

      assignment = manager.load(assignment_id)
      state = scanner.scan(assignment.steps_dir, assignment: assignment)
      state.subtree_steps(fork_root).each do |step|
        next if step.status == :done

        writer.mark_done(step.file_path, report_content: "Completed by subtree launcher", reports_dir: assignment.reports_dir)
      end
    end
  end

  def test_fork_run_with_explicit_root_launches_and_completes_subtree
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task work-on-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: CompletingLauncher.new(cache_base: cache_dir),
        root: "010",
        assignment: result[:assignment].id
      )

      assert_includes output.first, "Starting fork subtree execution: 010 - work-on-task"
      assert_includes output.first, "Fork subtree 010 completed successfully."

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_auto_detects_nearest_fork_ancestor
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      Ace::Assign::Molecules::StepWriter.new.mark_active(
        result[:state].find_by_number("010").file_path
      )
      executor.start_step(fork_root: "010")

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: CompletingLauncher.new(cache_base: cache_dir),
        assignment: result[:assignment].id
      )

      assert_includes output.first, "Starting fork subtree execution: 010 - work-on-task"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_rejects_non_fork_root
    with_temp_cache do |cache_dir|
      config_path = create_test_config(cache_dir)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(cache_base: cache_dir, root: "010", assignment: result[:assignment].id)
      end

      assert_includes error.message, "not fork-enabled"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_errors_when_subtree_not_completed_by_launcher
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: result[:assignment].id,
          quiet: true
        )
      end

      assert_includes error.message, "did not complete"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_callback_mode_returns_after_launch_without_waiting_for_completion
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      launcher = CallbackLauncher.new(pane: "%8")

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: launcher,
        root: "010",
        assignment: result[:assignment].id,
        launch_mode: "tmux",
        callback: true
      )

      assert_includes output.first, "Callback pane: %8"
      assert_includes output.first, "Fork subtree 010 launched in callback mode."
      assert_equal "%8", launcher.calls.last[:callback_pane]

      state = executor.status[:state]
      refute state.subtree_complete?("010")

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_callback_requires_terminal_launch_mode
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "work-on-task", "instructions" => "Implement task", "context" => "fork"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: CallbackLauncher.new,
          root: "010",
          assignment: result[:assignment].id,
          launch_mode: "headless",
          callback: true
        )
      end

      assert_includes error.message, "--callback requires a terminal launch mode"
      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_callback_requires_origin_pane
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "work-on-task", "instructions" => "Implement task", "context" => "fork"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: CallbackLauncher.new(pane: "  "),
          root: "010",
          assignment: result[:assignment].id,
          launch_mode: "tmux",
          callback: true
        )
      end

      assert_includes error.message, "resolvable origin pane"
      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_marks_root_active_before_launch_and_keeps_child_pending
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      # Verify first child of fork subtree starts as pending
      state_before = executor.status[:state]
      first_child = state_before.find_by_number("020.01")
      assert_equal :pending, first_child.status, "First fork child should be pending before fork_run"

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) { |cache_base:| @cache_base = cache_base }
        define_method(:launch) do |assignment_id:, fork_root:, **_kwargs|
          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          scanner = Ace::Assign::Molecules::QueueScanner.new
          writer = Ace::Assign::Molecules::StepWriter.new

          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          launch_snapshot[:root] = state.find_by_number("020")&.status
          launch_snapshot[:child] = state.find_by_number("020.01")&.status

          # Complete all steps so fork_run doesn't error
          state.subtree_steps(fork_root).each do |step|
            next if step.status == :done
            writer.mark_done(step.file_path, report_content: "Done", reports_dir: assignment.reports_dir)
          end
        end
      end

      capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir),
        root: "020",
        assignment: result[:assignment].id
      )

      assert_equal :active, launch_snapshot[:root]
      assert_equal :pending, launch_snapshot[:child]

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_marks_leaf_root_active_before_launch
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {"name" => "leaf-fork", "instructions" => "Run leaf in fork", "context" => "fork"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, **_kwargs|
          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          scanner = Ace::Assign::Molecules::QueueScanner.new
          writer = Ace::Assign::Molecules::StepWriter.new

          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          leaf = state.find_by_number(fork_root)
          @snapshot[:leaf_status] = leaf&.status

          writer.mark_done(leaf.file_path, report_content: "Done", reports_dir: assignment.reports_dir) if leaf
        end
      end

      capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        assignment: "#{result[:assignment].id}@020"
      )

      assert_equal :active, launch_snapshot[:leaf_status]

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_reuses_existing_active_step_in_subtree
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      assignment = result[:assignment]
      scanner = Ace::Assign::Molecules::QueueScanner.new
      writer = Ace::Assign::Molecules::StepWriter.new
      state_before = scanner.scan(assignment.steps_dir, assignment: assignment)
      writer.mark_active(state_before.find_by_number("020.01").file_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, **_kwargs|
          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          scanner = Ace::Assign::Molecules::QueueScanner.new
          writer = Ace::Assign::Molecules::StepWriter.new

          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          @snapshot[:child_a] = state.find_by_number("020.01")&.status
          @snapshot[:child_b] = state.find_by_number("020.02")&.status

          state.subtree_steps(fork_root).each do |step|
            next if step.status == :done

            writer.mark_done(step.file_path, report_content: "Done", reports_dir: assignment.reports_dir)
          end
        end
      end

      capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        root: "020",
        assignment: assignment.id
      )

      assert_equal :active, launch_snapshot[:child_a]
      assert_equal :pending, launch_snapshot[:child_b]

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_fails_when_multiple_active_branches_exist_in_subtree
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      assignment = result[:assignment]
      scanner = Ace::Assign::Molecules::QueueScanner.new
      writer = Ace::Assign::Molecules::StepWriter.new
      state_before = scanner.scan(assignment.steps_dir, assignment: assignment)
      writer.mark_active(state_before.find_by_number("020.01").file_path)
      writer.mark_active(state_before.find_by_number("020.02").file_path)

      error = assert_raises(Ace::Assign::StepErrors::InvalidState) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "020",
          assignment: assignment.id,
          quiet: true
        )
      end

      assert_includes error.message, "multiple active branches"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_accepts_assignment_scope_without_root_and_without_current_in_scope
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "work-on-task",
          "instructions" => "Implement task 235.01",
          "context" => "fork"
        },
        {"name" => "post-step", "instructions" => "Run post-step"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: DirectSubtreeCompletingLauncher.new(cache_base: cache_dir),
        assignment: "#{result[:assignment].id}@020"
      )

      assert_includes output.first, "Starting fork subtree execution: 020 - work-on-task"
      assert_includes output.first, "Fork subtree 020 completed successfully."

      state = executor.status[:state]
      assert state.find_by_number("020").complete?, "Scoped subtree step should be done"
      refute state.find_by_number("010").complete?, "Outside step 010 should stay incomplete"
      refute state.find_by_number("030").complete?, "Outside step 030 should stay incomplete"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_rejects_same_scoped_refork_before_launch_or_activation
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {"name" => "leaf-fork", "instructions" => "Run leaf in fork", "context" => "fork"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      launcher = SpyLauncher.new

      with_env(
        "ACE_ASSIGN_CURRENT_ASSIGNMENT_ID" => result[:assignment].id,
        "ACE_ASSIGN_CURRENT_FORK_ROOT" => "020"
      ) do
        error = assert_raises(Ace::Support::Cli::Error) do
          run_fork_run_command(
            cache_base: cache_dir,
            launcher: launcher,
            assignment: "#{result[:assignment].id}@020",
            quiet: true
          )
        end

        assert_includes error.message, "already running inside that scoped subtree"
      end

      state = executor.status[:state]
      assert_equal :pending, state.find_by_number("020").status
      assert_equal [], launcher.calls

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_allows_different_root_in_same_assignment_scope
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {"name" => "first-fork", "instructions" => "Run first fork", "context" => "fork"},
        {"name" => "second-fork", "instructions" => "Run second fork", "context" => "fork"}
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      with_env(
        "ACE_ASSIGN_CURRENT_ASSIGNMENT_ID" => result[:assignment].id,
        "ACE_ASSIGN_CURRENT_FORK_ROOT" => "020"
      ) do
        output = capture_fork_run_command(
          cache_base: cache_dir,
          launcher: DirectSubtreeCompletingLauncher.new(cache_base: cache_dir),
          assignment: "#{result[:assignment].id}@030"
        )

        assert_includes output.first, "Starting fork subtree execution: 030 - second-fork"
        assert_includes output.first, "Fork subtree 030 completed successfully."
      end

      state = executor.status[:state]
      assert state.find_by_number("030").complete?
      refute state.find_by_number("020").complete?

      Ace::Assign.reset_config!
    end
  end

  def test_stall_error_includes_last_message_when_file_exists
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      assignment = result[:assignment]
      sessions_dir = File.join(assignment.cache_dir, "sessions")
      FileUtils.mkdir_p(sessions_dir)
      File.write(File.join(sessions_dir, "010-last-message.md"), "I need your direction before I continue.")

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: assignment.id,
          quiet: true
        )
      end

      assert_includes error.message, "did not complete"
      assert_includes error.message, "Agent's last message:"
      assert_includes error.message, "I need your direction before I continue."

      Ace::Assign.reset_config!
    end
  end

  def test_stall_error_includes_session_id_when_metadata_file_exists
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      assignment = result[:assignment]
      sessions_dir = File.join(assignment.cache_dir, "sessions")
      FileUtils.mkdir_p(sessions_dir)
      File.write(File.join(sessions_dir, "010-session.yml"), {"session_id" => "sess-xyz789", "provider" => "claude"}.to_yaml)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: assignment.id,
          quiet: true
        )
      end

      assert_includes error.message, "Session: sess-xyz789"

      Ace::Assign.reset_config!
    end
  end

  def test_stall_error_omits_session_id_when_no_metadata_file
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: result[:assignment].id,
          quiet: true
        )
      end

      assert_includes error.message, "did not complete"
      refute_includes error.message, "Session:"

      Ace::Assign.reset_config!
    end
  end

  def test_stall_error_omits_last_message_section_when_file_absent
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: result[:assignment].id,
          quiet: true
        )
      end

      assert_includes error.message, "did not complete"
      refute_includes error.message, "Agent's last message:"

      Ace::Assign.reset_config!
    end
  end

  def test_stall_writes_stall_reason_to_active_step_frontmatter
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      assignment = result[:assignment]
      sessions_dir = File.join(assignment.cache_dir, "sessions")
      FileUtils.mkdir_p(sessions_dir)
      File.write(File.join(sessions_dir, "010-last-message.md"), "Unexpected state change encountered.")

      assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: assignment.id,
          quiet: true
        )
      end

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(assignment.steps_dir, assignment: assignment)
      active = state.current
      assert_equal "Unexpected state change encountered.", active.stall_reason

      Ace::Assign.reset_config!
    end
  end

  def test_stall_truncates_long_last_message_in_error
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      assignment = result[:assignment]
      sessions_dir = File.join(assignment.cache_dir, "sessions")
      FileUtils.mkdir_p(sessions_dir)
      long_message = "x" * 2500
      File.write(File.join(sessions_dir, "010-last-message.md"), long_message)

      error = assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: assignment.id,
          quiet: true
        )
      end

      assert_includes error.message, "... (truncated)"
      last_msg_section = error.message.split("Agent's last message:\n").last
      assert_equal Ace::Assign::CLI::Commands::ForkRun::STALL_REASON_MAX + "... (truncated)".length,
        last_msg_section.length

      Ace::Assign.reset_config!
    end
  end

  def test_stall_reason_cleared_after_successful_rerun
    with_temp_cache do |cache_dir|
      steps = [
        {
          "name" => "work-on-task",
          "instructions" => "Implement task",
          "context" => "fork",
          "sub_steps" => %w[onboard plan-task]
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)
      assignment = result[:assignment]

      # First run: stall with a last-message to set stall_reason
      sessions_dir = File.join(assignment.cache_dir, "sessions")
      FileUtils.mkdir_p(sessions_dir)
      File.write(File.join(sessions_dir, "010-last-message.md"), "Something went wrong.")

      assert_raises(Ace::Support::Cli::Error) do
        run_fork_run_command(
          cache_base: cache_dir,
          launcher: NoopLauncher.new,
          root: "010",
          assignment: assignment.id,
          quiet: true
        )
      end

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(assignment.steps_dir, assignment: assignment)
      assert state.current.stall_reason, "expected stall_reason to be set after stall"

      # Second run: complete successfully and verify stall_reason is cleared
      capture_fork_run_command(
        cache_base: cache_dir,
        launcher: CompletingLauncher.new(cache_base: cache_dir),
        root: "010",
        assignment: assignment.id,
        quiet: true
      )

      state2 = scanner.scan(assignment.steps_dir, assignment: assignment)
      state2.subtree_steps("010").each do |step|
        assert_nil step.stall_reason,
          "expected stall_reason to be nil on step #{step.number} after successful rerun"
      end

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_uses_step_fork_provider_when_cli_provider_absent
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "research",
          "instructions" => "Run research",
          "context" => "fork",
          "fork" => {"provider" => "claude:sonnet@yolo"}
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, provider:, **_kwargs|
          @snapshot[:provider] = provider

          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          writer = Ace::Assign::Molecules::StepWriter.new
          scanner = Ace::Assign::Molecules::QueueScanner.new
          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          root = state.find_by_number(fork_root)
          writer.mark_done(root.file_path, report_content: "done", reports_dir: assignment.reports_dir)
        end
      end

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        assignment: "#{result[:assignment].id}@020"
      )

      assert_equal "claude:sonnet@yolo", launch_snapshot[:provider]
      assert_includes output.first, "Provider: claude:sonnet@yolo"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_cli_provider_overrides_step_fork_provider
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "research",
          "instructions" => "Run research",
          "context" => "fork",
          "fork" => {"provider" => "claude:sonnet@yolo"}
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, provider:, **_kwargs|
          @snapshot[:provider] = provider

          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          writer = Ace::Assign::Molecules::StepWriter.new
          scanner = Ace::Assign::Molecules::QueueScanner.new
          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          root = state.find_by_number(fork_root)
          writer.mark_done(root.file_path, report_content: "done", reports_dir: assignment.reports_dir)
        end
      end

      capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        assignment: "#{result[:assignment].id}@020",
        provider: "codex:gpt-5"
      )

      assert_equal "codex:gpt-5", launch_snapshot[:provider]

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_uses_step_fork_mode_when_cli_launch_mode_absent
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "research",
          "instructions" => "Run research",
          "context" => "fork",
          "fork" => {"mode" => "tmux"}
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      Ace::Assign.config["execution"] ||= {}
      Ace::Assign.config["execution"]["launch_mode"] = "headless"
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, launch_mode:, **_kwargs|
          @snapshot[:launch_mode] = launch_mode

          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          writer = Ace::Assign::Molecules::StepWriter.new
          scanner = Ace::Assign::Molecules::QueueScanner.new
          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          root = state.find_by_number(fork_root)
          writer.mark_done(root.file_path, report_content: "done", reports_dir: assignment.reports_dir)
        end
      end

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        assignment: "#{result[:assignment].id}@020"
      )

      assert_equal "tmux", launch_snapshot[:launch_mode]
      assert_includes output.first, "Launch mode: tmux"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_uses_config_launch_mode_when_step_and_cli_are_absent
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "research",
          "instructions" => "Run research",
          "context" => "fork"
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      Ace::Assign.config["execution"] ||= {}
      Ace::Assign.config["execution"]["launch_mode"] = "tmux"
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, launch_mode:, **_kwargs|
          @snapshot[:launch_mode] = launch_mode

          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          writer = Ace::Assign::Molecules::StepWriter.new
          scanner = Ace::Assign::Molecules::QueueScanner.new
          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          root = state.find_by_number(fork_root)
          writer.mark_done(root.file_path, report_content: "done", reports_dir: assignment.reports_dir)
        end
      end

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        assignment: "#{result[:assignment].id}@020"
      )

      assert_equal "tmux", launch_snapshot[:launch_mode]
      assert_includes output.first, "Launch mode: tmux"

      Ace::Assign.reset_config!
    end
  end

  def test_fork_run_cli_launch_mode_overrides_step_fork_mode
    with_temp_cache do |cache_dir|
      steps = [
        {"name" => "pre-step", "instructions" => "Run pre-step"},
        {
          "name" => "research",
          "instructions" => "Run research",
          "context" => "fork",
          "fork" => {"mode" => "tmux"}
        }
      ]
      config_path = create_test_config(cache_dir, steps: steps)

      Ace::Assign.config["cache_dir"] = cache_dir
      Ace::Assign.config["execution"] ||= {}
      Ace::Assign.config["execution"]["launch_mode"] = "tmux"
      executor = build_fast_executor(cache_base: cache_dir)
      result = executor.start(config_path)

      launch_snapshot = {}
      spy_launcher = Class.new do
        define_method(:initialize) do |cache_base:, snapshot:|
          @cache_base = cache_base
          @snapshot = snapshot
        end

        define_method(:launch) do |assignment_id:, fork_root:, launch_mode:, **_kwargs|
          @snapshot[:launch_mode] = launch_mode

          manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: @cache_base)
          writer = Ace::Assign::Molecules::StepWriter.new
          scanner = Ace::Assign::Molecules::QueueScanner.new
          assignment = manager.load(assignment_id)
          state = scanner.scan(assignment.steps_dir, assignment: assignment)
          root = state.find_by_number(fork_root)
          writer.mark_done(root.file_path, report_content: "done", reports_dir: assignment.reports_dir)
        end
      end

      output = capture_fork_run_command(
        cache_base: cache_dir,
        launcher: spy_launcher.new(cache_base: cache_dir, snapshot: launch_snapshot),
        assignment: "#{result[:assignment].id}@020",
        launch_mode: "headless"
      )

      assert_equal "headless", launch_snapshot[:launch_mode]
      assert_includes output.first, "Launch mode: headless"

      Ace::Assign.reset_config!
    end
  end

  def test_terminal_failure_does_not_skip_to_success_or_launch_another_worker
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      steps = [{"name" => "worker", "context" => "fork", "instructions" => "Do work"}]
      assignment = executor.start(create_test_config(cache, steps: steps))[:assignment]
      executor.start_step(step_number: "010")
      executor.fail("timeout")
      launcher = SpyLauncher.new
      error = assert_raises(Ace::Assign::Error) do
        run_fork_run_command(cache_base: cache, root: "010", launcher: launcher, assignment: assignment.id)
      end
      assert_includes error.message, "010(worker)"
      assert_empty launcher.calls
    end
  end

  def test_successful_linked_retry_is_accepted_after_launch_and_on_restart
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      steps = [{"name" => "worker", "context" => "fork", "instructions" => "Do work",
                "sub_steps" => %w[onboard plan-task]}]
      assignment = executor.start(create_test_config(cache, steps: steps))[:assignment]
      order = []
      launcher = Object.new
      launcher.define_singleton_method(:launch) do |**_args|
        executor.start_step(step_number: "010.01", fork_root: "010")
        executor.fail("first attempt", fork_root: "010")
        executor.retry_step("010.01", fork_root: "010")
        2.times do
          order << executor.start_step(fork_root: "010")[:started].number
          executor.finish_step(report_content: "Verified", fork_root: "010")
        end
      end
      options = {cache_base: cache, root: "010", launcher: launcher, assignment: assignment.id}
      assert_includes capture_fork_run_command(**options).first, "completed successfully"
      assert_includes capture_fork_run_command(**options).first, "already complete"
      assert_equal %w[010.03 010.02], order
    end
  end
  # --- Project model policy (Captain 8zhsjs/8zilvs; 8zi.t.m4v) -----------------

  # A fresh document every time: the command under test mutates the mock
  # configuration (Ace::Assign.config["cache_dir"]).
  def model_policy_config
    {"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"},
      "fallback" => {"enabled" => false}}}
  end

  # Under inline planning a planner subtree is the forbidden external planner:
  # fork-run refuses before the subtree is marked active and before any
  # session is launched.
  def test_fork_run_refuses_a_planner_subtree_under_inline_planning_before_any_launch
    with_test_config(model_policy_config) do
      Ace::Assign.config["execution"] = {"provider" => "pi:zai/glm-5.4:medium@yolo"}
      with_temp_cache do |cache_dir|
        steps = [{"name" => "work-on-task", "instructions" => "Implement", "context" => "fork",
          "sub_steps" => %w[plan-task work-on-task]}]
        config_path = create_test_config(cache_dir, steps: steps)
        Ace::Assign.config["cache_dir"] = cache_dir
        executor = build_fast_executor(cache_base: cache_dir)
        result = executor.start(config_path)
        root = result[:state].find_by_number("010")
        assert_equal :pending, root.status
        launcher = SpyLauncher.new

        error = assert_raises(Ace::Assign::Error) do
          run_fork_run_command(cache_base: cache_dir, launcher: launcher, root: "010", assignment: result[:assignment].id)
        end

        assert_match(/\Aace-assign fork-run refused: model policy .*: declares llm\.policy\.planning: inline — same-agent planning; no external planner, no planner subprocess\. Forked subtree 010 contains planner step\(s\) 010\.01 plan-task\. Plan inline in the driving session\./, error.message)
        assert_equal 1, error.exit_code
        assert_empty launcher.calls, "no session is launched"
        assert_equal "pending", File.read(root.file_path)[/^status: (\w+)$/, 1], "the subtree is not marked active"
        refute Dir.exist?(File.join(cache_dir, "sessions")), "no session metadata is written"
        Ace::Assign.reset_config!
      end
    end
  end

  def test_fork_run_refuses_a_non_policy_provider_under_the_policy_before_any_launch
    with_test_config(model_policy_config) do
      with_temp_cache do |cache_dir|
        steps = [{"name" => "work-on-task", "instructions" => "Implement", "context" => "fork",
          "fork" => {"provider" => "claude:sonnet"}, "sub_steps" => %w[work-on-task]}]
        config_path = create_test_config(cache_dir, steps: steps)
        Ace::Assign.config["cache_dir"] = cache_dir
        executor = build_fast_executor(cache_base: cache_dir)
        result = executor.start(config_path)
        root = result[:state].find_by_number("010")
        launcher = SpyLauncher.new

        error = assert_raises(Ace::Assign::Error) do
          run_fork_run_command(cache_base: cache_dir, launcher: launcher, root: "010", assignment: result[:assignment].id)
        end

        assert_match(/\Aace-assign fork-run refused: model policy .*: "claude:sonnet" resolves to "claude:/, error.message)
        assert_empty launcher.calls
        assert_equal "pending", File.read(root.file_path)[/^status: (\w+)$/, 1]
        Ace::Assign.reset_config!
      end
    end
  end

  def test_fork_run_without_a_declared_policy_still_forks_a_planner_subtree
    with_test_config({}) do
      with_temp_cache do |cache_dir|
        steps = [{"name" => "work-on-task", "instructions" => "Implement", "context" => "fork",
          "sub_steps" => %w[plan-task work-on-task]}]
        config_path = create_test_config(cache_dir, steps: steps)
        Ace::Assign.config["cache_dir"] = cache_dir
        executor = build_fast_executor(cache_base: cache_dir)
        result = executor.start(config_path)

        output = capture_fork_run_command(cache_base: cache_dir, launcher: DirectSubtreeCompletingLauncher.new(cache_base: cache_dir),
          root: "010", assignment: result[:assignment].id)

        assert_includes output.first, "Fork subtree 010 completed successfully."
        Ace::Assign.reset_config!
      end
    end
  end
end

