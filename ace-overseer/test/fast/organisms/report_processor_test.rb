# frozen_string_literal: true

require_relative "../../test_helper"
require_relative "../../support/auto_toolchain"

# The continuation message prints the start command of the running
# toolchain; the project-bundle (auto) command is the one asserted here.
class ReportProcessorTest < AceOverseerTestCase
  include AutoToolchain

  FakeTask = Struct.new(:id, :status, :metadata, :subtasks, :dependencies, keyword_init: true)

  def test_managed_reports_refuse_before_read_or_retire_without_live_eyes
    prior = ENV["ACE_MANAGER_POLICY"]
    ENV["ACE_MANAGER_POLICY"] = "synthetic"
    processor = Ace::Overseer::Organisms::ReportProcessor.new(inbox: Object.new)
    launcher = Object.new
    launcher.define_singleton_method(:ready!) { raise Ace::Overseer::Error, "missing eyes" }
    Ace::Overseer::Molecules::CoworkerLauncher.stub(:new, launcher) do
      Ace::Overseer::Molecules::ManagerOperations.stub(:active_policy!, {}) do
        assert_equal "missing eyes", assert_raises(Ace::Overseer::Error) { processor.call }.message
      end
    end
  ensure
    ENV["ACE_MANAGER_POLICY"] = prior
  end

  class FakeInbox
    def initialize(events)
      @events = events
    end

    def incoming_events
      @events
    end
  end

  class FakeTaskManager
    attr_reader :updates

    def initialize(managers, vanish: nil)
      @managers = managers
      @vanish = vanish
      @updates = []
    end

    def list(in_folder: "next", **)
      @managers
    end

    def show(ref)
      @managers.find { |m| m.id.to_s == ref.to_s } ||
        @managers.flat_map(&:subtasks).find { |s| s.id.to_s == ref.to_s }
    end

    def update(ref, set: {}, **)
      return nil if ref.to_s == @vanish

      @updates << {ref: ref.to_s, set: set}
      task = show(ref)
      set.each do |key, value|
        key == "status" ? task.status = value : task.metadata[key] = value
      end
      task
    end
  end

  class FakeHandoff
    attr_reader :calls, :options

    def initialize(error: nil, status: "ready", next_role: "reviewer")
      @error = error
      @status = status
      @next_role = next_role
      @calls = []
      @options = []
    end

    def call(task_ref:, **options)
      @options << options
      @calls << task_ref
      raise @error if @error

      {task_ref: task_ref, status: @status, worktree_path: "/wt/prj",
        next: (@next_role.nil? ? nil : {"role" => @next_role, "assignment" => "r1",
          "start_config" => ".ace-local/coworker/prepare/#{@next_role}.yml"})}
    end
  end

  class FakeWorkOn
    attr_reader :calls, :starts

    def initialize(error: nil)
      @error = error
      @calls = []
      @starts = []
    end

    # Models the real work-on gate: launching into a worktree whose
    # assignment is already active reuses it instead of starting a second
    # executor, exactly like WorkOnOrchestrator#existing_assignment.
    def call(task_ref:, **)
      @calls << task_ref
      raise @error if @error

      if @starts.include?(task_ref)
        {task_ref: task_ref, assignment_id: "a9", worktree_path: "/wt/step", assignment_created: false}
      else
        @starts << task_ref
        {task_ref: task_ref, assignment_id: "a9", worktree_path: "/wt/step", assignment_created: true}
      end
    end
  end

  def step(id, status: "progress", metadata: {}, dependencies: [])
    FakeTask.new(id: id, status: status, metadata: metadata, subtasks: [], dependencies: dependencies)
  end

  def manager(steps:, metadata: {"project_task" => "8xg.t.prj"})
    FakeTask.new(id: "8xg.t.mgr", status: "in-progress", metadata: metadata,
      subtasks: steps, dependencies: [])
  end

  def report(id: "ab12cd", result: "success", type: "report", assignment: "w1", task: "8xg.t.prj")
    {"id" => id, "type" => type, "result" => result, "task" => task,
     "assignment" => assignment, "step" => nil, "title" => "Work done"}
  end

  def processor(events:, managers:, handoff: FakeHandoff.new, work_on: FakeWorkOn.new)
    Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new(events),
      task_manager: FakeTaskManager.new(managers),
      handoff: handoff,
      work_on: work_on
    )
  end




  def test_mutated_duplicate_cannot_retire_another_assignment_or_continue
    completed = step("8xg.t.mgr.0", status: "done", metadata: {
      "assignment" => "w1", "role" => "worker", "worktree" => "/wt/prj",
      "processed_report" => "ab12cd", "report_result" => "success"})
    tree = manager(steps: [completed]); tree.status = "done"
    [{"assignment" => "other"}, {"task" => "other"}, {"role" => "integrator"}, {"result" => "error"}].each do |mutation|
      subject = Ace::Overseer::Organisms::ReportProcessor.new(
        inbox: FakeInbox.new([report.merge(mutation)]), task_manager: FakeTaskManager.new([tree]),
        retire: ->(**) { flunk "mutated report must not retire any executor" },
        handoff: ->(**) { flunk "mutated report must not continue" })
      assert_equal :unmatched, subject.call[:outcomes].first[:status]
    end
  end

  def test_closed_history_reads_private_index_once_without_rechecking_completed_assignments
    completed = step("8xg.t.mgr.0", status: "done", metadata: {
      "assignment" => "w1", "processed_report" => "ab12cd", "report_result" => "success"})
    tree = manager(steps: [completed])
    tree.status = "done"
    tasks = FakeTaskManager.new([tree])
    lists = 0
    tasks.define_singleton_method(:list) { |**| lists += 1; [tree] }
    messages = []
    subject = Ace::Overseer::Organisms::ReportProcessor.new(inbox: FakeInbox.new([report, report]),
      task_manager: tasks, completion_check: ->(**) { flunk "accepted closed history should not recheck assignment" },
      retire: ->(**) {}, handoff: ->(**) { flunk "closed history must not continue" })
    result = subject.call(on_progress: ->(message) { messages << message })
    assert_equal 1, lists
    assert_equal 2, result[:counts][:duplicate]
    assert messages.any? { |message| message.match?(/Completed collect reports \(\d+\.\d{3}s\)/) }
    assert_empty tasks.updates
  end

  def test_success_report_updates_step_and_starts_next_unblocked_step_via_work_on
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ])]
    work_on = FakeWorkOn.new

    result = processor(events: [report], managers: managers, work_on: work_on).call

    assert_equal 1, result[:counts][:success]
    update = result[:outcomes].first
    assert_equal "8xg.t.mgr.0", update[:step_ref]
    assert_equal "done", managers.first.subtasks.first.status
    assert_equal "ab12cd", managers.first.subtasks.first.metadata["processed_report"]
    assert_equal ["8xg.t.mgr.1"], work_on.calls
    assert_equal "work-on", update[:continuation][:action]
    assert_equal "8xg.t.mgr.1", update[:continuation][:step_ref]
  end

  def test_success_report_continues_same_worktree_through_handoff_gate
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ], metadata: {"project_task" => "8xg.t.prj", "worktree" => ".ace-wt/prj"})]
    handoff = FakeHandoff.new

    result = processor(events: [report], managers: managers, handoff: handoff).call

    assert_equal 1, handoff.calls.length
    assert_equal "8xg.t.prj", handoff.calls.first
    continuation = result[:outcomes].first[:continuation]
    assert_equal "handoff", continuation[:action]
    assert_equal "reviewer", continuation.dig(:next, "role")
    # queue.wf.md section 4: the gate ensures the window; the overseer
    # agent runs the printed command. The message must carry that command
    # instead of asserting the handoff already started the role.
    assert_equal "ace-coworker start --config .ace-local/coworker/prepare/reviewer.yml",
      continuation[:start_command]
    message = result[:outcomes].first[:message]
    assert_includes message, "window ensured"
    assert_includes message, "ace-coworker start --config .ace-local/coworker/prepare/reviewer.yml"
    refute_includes message, "handed to the next role"
    refute_includes message, "close the managing task"
  end

  def test_repeated_report_rechecks_continuation_without_second_start
    steps = [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ]
    task_manager = FakeTaskManager.new([manager(steps: steps)])
    handoff = FakeHandoff.new
    work_on = FakeWorkOn.new
    orchestrator = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: task_manager,
      handoff: handoff, work_on: work_on)

    first = orchestrator.call
    # Same event delivered again (redelivery after an interruption).
    second = orchestrator.call

    assert_equal 1, first[:counts][:success]
    assert_equal 1, second[:counts][:duplicate]
    # The report is recorded exactly once and never re-run...
    assert_equal 1, task_manager.updates.length
    assert_equal 1, work_on.starts.length, "a second executor must never start"
    assert_empty handoff.calls
    # ...but the duplicate re-checks the continuation from current state
    # instead of silently assuming it happened.
    duplicate = second[:outcomes].first
    assert_equal "work-on", duplicate[:continuation][:action]
    assert_equal false, duplicate[:continuation][:assignment_created]
    assert_includes duplicate[:message], "continuation re-checked"
    assert_includes duplicate[:message], "already has an active assignment"
  end

  def test_recorded_report_with_failed_continuation_recovers_on_next_run
    steps = [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ]
    task_manager = FakeTaskManager.new([manager(steps: steps,
      metadata: {"project_task" => "8xg.t.prj", "worktree" => ".ace-wt/prj"})])
    failed = FakeHandoff.new(error: Ace::Overseer::Error.new("terminal temporarily unavailable"))
    first = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: task_manager, handoff: failed).call

    assert_equal 1, first[:counts][:success]
    assert_equal "blocked", first[:outcomes][0][:continuation][:action]

    # The report result was persisted before the failed dispatch; a later
    # run must resume the continuation from the recorded duplicate instead
    # of letting it suppress the next role forever.
    recovered = FakeHandoff.new
    second = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: task_manager, handoff: recovered).call

    assert_equal 1, second[:counts][:duplicate]
    assert_equal 1, recovered.calls.size, "the next role was never started, yet the recorded report suppressed recovery"
    continuation = second[:outcomes][0][:continuation]
    assert_equal "handoff", continuation[:action]
    assert_equal "ace-coworker start --config .ace-local/coworker/prepare/reviewer.yml",
      continuation[:start_command]
  end

  def test_error_report_keeps_step_open_and_does_not_continue
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ])]
    work_on = FakeWorkOn.new

    result = processor(events: [report(result: "error")], managers: managers, work_on: work_on).call

    assert_equal 1, result[:counts][:error]
    assert_equal "progress", managers.first.subtasks.first.status
    assert_equal "error", managers.first.subtasks.first.metadata["report_result"]
    assert_empty work_on.calls
    assert_nil result[:outcomes].first[:continuation]
    assert_includes result[:outcomes].first[:message], "not treated as success"
  end

  def test_question_surfaces_answer_path_and_writes_nothing
    managers = [manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1"})])]
    task_manager = FakeTaskManager.new(managers)
    orchestrator = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(type: "question")]), task_manager: task_manager,
      handoff: FakeHandoff.new, work_on: FakeWorkOn.new)

    result = orchestrator.call

    assert_equal 1, result[:counts][:needs_answer]
    assert_empty task_manager.updates
    assert_equal "progress", managers.first.subtasks.first.status
    assert_includes result[:outcomes].first[:message], "ace-hitl update ab12cd --answer"
  end

  def test_report_about_unknown_task_is_kept_for_clarification
    task_manager = FakeTaskManager.new([manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1"})])])
    orchestrator = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(task: "8xg.t.other", assignment: "zz9")]),
      task_manager: task_manager, handoff: FakeHandoff.new, work_on: FakeWorkOn.new)

    result = orchestrator.call

    assert_equal 1, result[:counts][:unmatched]
    assert_empty task_manager.updates
  end

  def test_stale_assignment_report_with_matching_task_falsely_completing_nothing
    steps = [
      step("8xg.t.mgr.0", status: "done", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", metadata: {"assignment" => "r1"})
    ]
    task_manager = FakeTaskManager.new([manager(steps: steps)])

    result = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(assignment: "stale-assignment")]),
      task_manager: task_manager, handoff: FakeHandoff.new, work_on: FakeWorkOn.new).call

    # The report's task matches the manager, but its assignment belongs to
    # no open allocation: task-only matching must not complete the pending
    # reviewer step.
    assert_equal 1, result[:counts][:unmatched]
    assert_equal "pending", steps.last.status
    assert_empty task_manager.updates
  end

  def test_planner_readiness_report_never_completes_pending_integration
    steps = [
      step("8xg.t.mgr.0", status: "done"),
      step("8xg.t.mgr.1", status: "done"),
      step("8xg.t.mgr.2", status: "done"),
      step("8xg.t.mgr.3", status: "pending", metadata: {"assignment" => "integrator"})
    ]
    task_manager = FakeTaskManager.new([manager(steps: steps)])

    result = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(id: "planner-ready", assignment: nil)]),
      task_manager: task_manager, handoff: FakeHandoff.new, work_on: FakeWorkOn.new).call

    assert_equal 1, result[:counts][:unmatched]
    assert_equal "pending", steps.last.status
    assert_empty task_manager.updates
  end

  def test_blocked_next_step_continuation_reports_reason_without_starting
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.missing"])
    ])]
    work_on = FakeWorkOn.new

    result = processor(events: [report], managers: managers, work_on: work_on).call

    assert_equal 1, result[:counts][:success]
    continuation = result[:outcomes].first[:continuation]
    assert_equal "none", continuation[:action]
    assert_includes continuation[:reason], "no unblocked step"
    assert_empty work_on.calls
  end

  def test_refused_handoff_continuation_is_blocked_not_success
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ], metadata: {"project_task" => "8xg.t.prj", "worktree" => ".ace-wt/prj"})]
    handoff = FakeHandoff.new(error: Ace::Overseer::Error.new("Handoff refused: predecessor running"))

    result = processor(events: [report], managers: managers, handoff: handoff).call

    continuation = result[:outcomes].first[:continuation]
    assert_equal "blocked", continuation[:action]
    assert_includes continuation[:reason], "Handoff refused"
    assert_includes result[:outcomes].first[:message], "blocked"
  end

  def test_dry_run_interprets_without_writes_or_continuation
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ])]
    task_manager = FakeTaskManager.new(managers)
    orchestrator = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: task_manager,
      handoff: FakeHandoff.new, work_on: FakeWorkOn.new)

    result = orchestrator.call(dry_run: true)

    assert result[:dry_run]
    assert_equal 1, result[:counts][:success]
    assert_equal "progress", managers.first.subtasks.first.status
    assert_empty task_manager.updates
    assert_includes result[:outcomes].first[:message], "dry-run"
  end

  def test_exact_receipt_is_acknowledgeable_only_after_cleanup_and_continuation
    event = report.merge("key" => "a" * 64, "revision" => "b" * 64)
    tree = manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1"})])
    tasks = FakeTaskManager.new([tree])
    cleanup_attempts = 0
    processor = Ace::Overseer::Organisms::ReportProcessor.new(
      inbox: FakeInbox.new([event]), task_manager: tasks, completion_check: ->(**) { nil },
      retire: ->(**) { cleanup_attempts += 1; raise Ace::Overseer::Error, "busy" if cleanup_attempts == 1 })
    tree.subtasks.first.metadata["worktree"] = "/wt/prj"
    first = processor.call[:outcomes].first
    assert first[:accepted]
    refute first[:acknowledge]
    assert_equal "pending", first[:cleanup]
    second = processor.call[:outcomes].first
    assert second[:acknowledge]
    assert_equal "b" * 64, second[:revision]
    assert_equal "complete", second[:cleanup]
    event["revision"] = "c" * 64
    third = processor.call[:outcomes].first
    refute third[:acknowledge]
    assert_equal :unmatched, third[:status]
    tree.subtasks.first.metadata.delete("processed_report_revision")
    event["revision"] = "b" * 64
    unknown = processor.call[:outcomes].first
    refute unknown[:acknowledge], "missing historical revision is not proof of adoption"
    assert_equal :unmatched, unknown[:status]
  end

  def test_pending_decision_keeps_manager_open
    tree = manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1"})])
    processor = Ace::Overseer::Organisms::ReportProcessor.new(
      inbox: FakeInbox.new([report]), task_manager: FakeTaskManager.new([tree]),
      completion_check: ->(**) { nil }, retire: ->(**) {}, decision_check: ->(_) { "Captain decision pending" })
    result = processor.call[:outcomes].first
    assert_equal "blocked", result[:continuation][:action]
    assert_equal "in-progress", tree.status
  end

  def test_all_required_steps_done_closes_manager_through_task_owner
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "done")
    ])]
    work_on = FakeWorkOn.new

    result = processor(events: [report], managers: managers, work_on: work_on).call

    continuation = result[:outcomes].first[:continuation]
    assert_equal "none", continuation[:action]
    assert_includes continuation[:reason], "closed by ace-task"
    assert_equal "done", managers.first.status
    assert_empty work_on.calls
  end

  def test_distinct_id_success_report_for_done_step_is_not_re_advanced
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "done",
        metadata: {"assignment" => "w1", "processed_report" => "ab12cd", "report_result" => "success"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ])]
    handoff = FakeHandoff.new
    work_on = FakeWorkOn.new
    orchestrator = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(id: "ef99xy")]), task_manager: FakeTaskManager.new(managers),
      handoff: handoff, work_on: work_on)

    result = orchestrator.call

    assert_equal 1, result[:counts][:duplicate]
    assert_equal 0, result[:counts][:success]
    # The done step is never re-advanced and nothing is re-recorded.
    assert_equal "done", managers.first.subtasks.first.status
    assert_equal "ab12cd", managers.first.subtasks.first.metadata["processed_report"]
    assert_empty orchestrator.instance_variable_get(:@task_manager).updates
    assert_empty handoff.calls
    # The duplicate still resumes the queue: the report was recorded but
    # step 8xg.t.mgr.1 was never started, so the continuation dispatches.
    assert_equal ["8xg.t.mgr.1"], work_on.starts
    continuation = result[:outcomes].first[:continuation]
    assert_equal "work-on", continuation[:action]
    assert_equal true, continuation[:assignment_created]
  end

  def test_nil_update_return_blocks_and_keeps_report_for_clarification
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ])]
    work_on = FakeWorkOn.new
    orchestrator = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: FakeTaskManager.new(managers, vanish: "8xg.t.mgr.0"),
      handoff: FakeHandoff.new, work_on: work_on)

    result = orchestrator.call

    outcome = result[:outcomes].first
    assert_equal "blocked", outcome[:continuation][:action]
    assert_includes outcome[:continuation][:reason], "no longer resolves"
    assert_includes outcome[:message], "kept in ace-hitl for clarification"
    assert_empty work_on.calls
  end

  def test_sequence_complete_handoff_is_not_described_as_next_role
    managers = [manager(steps: [
      step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ], metadata: {"project_task" => "8xg.t.prj", "worktree" => ".ace-wt/prj"})]
    handoff = FakeHandoff.new(status: "sequence_complete", next_role: nil)

    result = processor(events: [report], managers: managers, handoff: handoff).call

    message = result[:outcomes].first[:message]
    assert_includes message, "sequence complete"
    refute_includes message, "handed to the next role"
    refute_includes message, "close the managing task"
    assert_includes message, "pending coordination steps"
  end
  def test_readiness_cannot_close_confirm_start_without_an_executor_assignment
    steps = [step("8xg.t.mgr.0", status: "done"), step("8xg.t.mgr.1", status: "done"),
      step("8xg.t.mgr.2", status: "blocked", metadata: {"role" => "confirm-start"})]
    task_manager = FakeTaskManager.new([manager(steps: steps)])
    handoff, work_on = FakeHandoff.new, FakeWorkOn.new
    result = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(id: "planner-ready", assignment: nil)]),
      task_manager: task_manager, handoff: handoff, work_on: work_on).call
    assert_equal 1, result[:counts][:unmatched]
    assert_equal "blocked", steps.last.status
    assert_empty task_manager.updates
    assert_empty handoff.calls
    assert_empty work_on.calls
  end

  def test_completion_refusal_blocks_dry_run_and_apply_before_any_task_write
    [true, false].each do |dry_run|
      tasks = FakeTaskManager.new([manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1"})])])
      handoff, work_on = FakeHandoff.new, FakeWorkOn.new
      result = Ace::Overseer::Organisms::ReportProcessor.new(
        completion_check: ->(**) { "assignment plan is empty" }, inbox: FakeInbox.new([report]),
        task_manager: tasks, handoff: handoff, work_on: work_on).call(dry_run: dry_run)
      assert_equal 1, result[:counts][:unmatched]
      assert_empty tasks.updates
      assert_empty handoff.calls
      assert_empty work_on.calls
      assert_includes result[:outcomes].first[:message], "not treated as success"
    end
  end

  def test_accepted_verifier_leaves_confirm_start_to_coordinator_without_dispatch
    tasks = FakeTaskManager.new([manager(steps: [
      step("8xg.t.mgr.0", metadata: {"assignment" => "w1", "role" => "bootstrap-verifier"}),
      step("8xg.t.mgr.1", status: "pending", metadata: {"role" => "confirm-start"}, dependencies: ["8xg.t.mgr.0"])
    ], metadata: {"project_task" => "8xg.t.prj", "worktree" => ".ace-wt/prj"})])
    handoff, work_on = FakeHandoff.new, FakeWorkOn.new
    result = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: tasks, handoff: handoff, work_on: work_on).call
    assert_equal "coordinator", result[:outcomes].first[:continuation][:action]
    assert_equal "pending", tasks.show("8xg.t.mgr.1").status
    assert_empty handoff.calls
    assert_empty work_on.calls
  end

  def test_persists_acceptance_before_retirement_and_retries_cleanup_without_another_executor
    steps = [step("8xg.t.mgr.0", metadata: {"assignment" => "w1", "worktree" => "/wt/prj"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])]
    tasks = FakeTaskManager.new([manager(steps: steps)])
    attempts = 0
    retirement = lambda do |worktree_path:, assignment:|
      assert_equal "/wt/prj", worktree_path
      assert_equal "w1", assignment
      assert_equal "ab12cd", tasks.show("8xg.t.mgr.0").metadata["processed_report"]
      attempts += 1
      raise Ace::Overseer::Error, "terminal unavailable" if attempts == 1
    end
    handoff = FakeHandoff.new
    subject = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: tasks, retire: retirement, handoff: handoff)
    first = subject.call[:outcomes].first
    assert_equal "blocked", first[:continuation][:action]
    assert_empty handoff.calls
    second = subject.call[:outcomes].first
    assert_equal :duplicate, second[:status]
    assert_equal ["8xg.t.prj"], handoff.calls
    assert_equal 1, tasks.updates.size
  end

  def test_duplicate_error_retries_retirement_without_advancing_or_rewriting_report
    tasks = FakeTaskManager.new([manager(steps: [
      step("8xg.t.mgr.0", metadata: {"assignment" => "w1", "worktree" => "/wt/prj"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
    ])])
    attempts = 0
    retirement = lambda do |**|
      attempts += 1
      raise Ace::Overseer::Error, "temporary retirement failure" if attempts == 1
    end
    handoff, work_on = FakeHandoff.new, FakeWorkOn.new
    subject = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report(result: "error")]), task_manager: tasks,
      retire: retirement, handoff: handoff, work_on: work_on)
    assert_equal "blocked", subject.call[:outcomes].first[:continuation][:action]
    assert_equal :duplicate, subject.call(dry_run: true)[:outcomes].first[:status]
    assert_equal 1, attempts
    assert_equal :duplicate, subject.call[:outcomes].first[:status]
    assert_equal 2, attempts
    assert_equal 1, tasks.updates.size
    assert_equal "progress", tasks.show("8xg.t.mgr.0").status
    assert_empty handoff.calls
    assert_empty work_on.calls
  end

  def test_passes_private_manager_to_handoff_owner_for_execution_binding
    steps = [step("8xg.t.mgr.0", metadata: {"assignment" => "w1"}),
      step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])]
    tasks = FakeTaskManager.new([manager(steps: steps, metadata: {"project_task" => "8xg.t.prj", "worktree" => "/wt/prj"})])
    handoff = Object.new
    received = []
    handoff.define_singleton_method(:call) do |**arguments|
      received << arguments
      {status: "ready", worktree_path: "/wt/prj", next: {"assignment" => "r1", "role" => "reviewer"},
       execution: {"assignment" => "r1", "role" => "reviewer", "terminal_id" => "term_123", "agent" => "coworker-r1"}}
    end
    result = Ace::Overseer::Organisms::ReportProcessor.new(completion_check: ->(**) { nil },
      inbox: FakeInbox.new([report]), task_manager: tasks, handoff: handoff, retire: ->(**) {}).call
    assert_equal [{task_ref: "8xg.t.prj", manager_ref: "8xg.t.mgr"}], received
    assert_nil steps.last.metadata["assignment"], "report processor must not duplicate handoff writes"
    assert_equal "pending", steps.last.status
    assert_includes result[:outcomes].first[:message], "executor coworker-r1 started"
  end

  def test_lab_continuation_uses_project_checkout_without_moving_private_task_owner
    Dir.mktmpdir("report-project") do |root|
      original = Dir.pwd
      tasks = [manager(steps: [
        step("8xg.t.mgr.0", status: "progress", metadata: {"assignment" => "w1"}),
        step("8xg.t.mgr.1", status: "pending", dependencies: ["8xg.t.mgr.0"])
      ], metadata: {"project_task" => "8xg.t.prj", "worktree" => "/wt/prj", "project_root" => root})]
      task_owner = FakeTaskManager.new(tasks)
      handoff = FakeHandoff.new
      construction_roots = []
      factory = ->(**) { construction_roots << Dir.pwd; handoff }
      instance = Ace::Overseer::Organisms::ReportProcessor.new(inbox: FakeInbox.new([report]),
        task_manager: task_owner, completion_check: ->(**) { nil }, retire: ->(**) {})
      result = Ace::Overseer::Organisms::HandoffOrchestrator.stub(:new, factory) { instance.call }
      assert_equal [File.realpath(root)], construction_roots
      assert_equal ["8xg.t.prj"], handoff.calls
      assert_equal "done", tasks.first.subtasks.first.status
      assert_equal "handoff", result[:outcomes].first[:continuation][:action]
      assert_equal original, Dir.pwd
    end
  end

  def test_foreign_project_error_never_updates_or_retires_matching_assignment_id
    tasks = [manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1", "worktree" => "/wt/prj"})],
      metadata: {"project_task" => "8xg.t.prj", "project_root" => "/lab/a"})]
    owner = FakeTaskManager.new(tasks)
    event = report(result: "error").merge("project_root" => "/lab/b")
    retirements = []
    result = Ace::Overseer::Organisms::ReportProcessor.new(inbox: FakeInbox.new([event]),
      task_manager: owner, retire: ->(**args) { retirements << args }).call
    assert_equal 1, result[:counts][:unmatched]
    assert_empty owner.updates
    assert_empty retirements
  end

  def test_pending_decision_unwraps_hitl_manager_show_hash_and_closes_only_after_applied_or_closed
    tasks = [manager(steps: [step("8xg.t.mgr.0", metadata: {"assignment" => "w1", "worktree" => "/wt/prj"})],
      metadata: {"project_task" => "8xg.t.prj", "hitl_case" => "8ybubn"})]
    owner = FakeTaskManager.new(tasks)
    fake_event = Struct.new(:answered, :metadata) do
      def answered? = answered
    end
    unanswered_mgr = Object.new
    unanswered_mgr.define_singleton_method(:show) { |ref, scope:| {event: fake_event.new(false, {})} }
    instance = Ace::Overseer::Organisms::ReportProcessor.new(inbox: FakeInbox.new([report]),
      task_manager: owner, completion_check: ->(**) { nil }, retire: ->(**) {})
    first = Ace::Hitl::Organisms::HitlManager.stub(:new, unanswered_mgr) { instance.call }
    assert_equal "blocked", first[:outcomes].first[:continuation][:action]
    assert_includes first[:outcomes].first[:continuation][:reason], "decision 8ybubn is not applied; manager remains open"
    assert_equal "in-progress", tasks.first.status

    closed_mgr = Object.new
    closed_mgr.define_singleton_method(:show) { |ref, scope:| {event: fake_event.new(true, {"application" => {"state" => "closed"}})} }
    second = Ace::Hitl::Organisms::HitlManager.stub(:new, closed_mgr) { instance.call }
    assert_equal "none", second[:outcomes].first[:continuation][:action]
    assert_equal "done", tasks.first.status
  end

end

