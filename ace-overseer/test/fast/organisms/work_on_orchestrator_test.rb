# frozen_string_literal: true

require "tmpdir"
require_relative "../../test_helper"

class WorkOnOrchestratorTest < AceOverseerTestCase
  def setup
    super
    @lifecycle_root = Dir.mktmpdir("controlled-work-on-exclusion")
    @exclusion = Ace::Assign::Molecules::LifecycleExclusion.new(root: @lifecycle_root)
  end

  def teardown
    FileUtils.rm_rf(@lifecycle_root)
    super
  end

  class FakeTaskManager
    attr_reader :calls

    def initialize(tasks)
      @tasks = tasks
      @calls = []
    end

    def show(ref)
      @calls << ref
      data = @tasks.is_a?(Hash) ? @tasks[ref] : @tasks
      return nil unless data

      FakeTask.new(data)
    end
  end

  class FakeTask
    attr_reader :metadata, :subtasks, :status, :id, :dependencies, :path, :file_path

    def initialize(data)
      @metadata = data[:metadata] || {}
      @path, @file_path = data.values_at(:path, :file_path)
      @status = data[:status]
      @id = data[:id]
      @dependencies = Array(data[:dependencies])
      @subtasks = if data[:subtasks]
        data[:subtasks].map { |s| FakeTask.new(s) }
      elsif data[:is_orchestrator] && data[:subtask_entries]&.any?
        data[:subtask_entries].map { |e| FakeSubtaskRef.new(e[:id], status: e[:status]) }
      elsif data[:is_orchestrator] && data[:subtask_ids]&.any?
        data[:subtask_ids].map { |id| FakeSubtaskRef.new(id) }
      end
    end
  end

  class FakeSubtaskRef
    attr_reader :id, :status

    def initialize(id, status: nil)
      @id = id
      @status = status
    end
  end

  class FakeWorktreeProvisioner
    attr_reader :calls

    def initialize(result)
      @result = result
      @calls = []
    end

    def provision(task_ref)
      @calls << task_ref
      @result
    end
  end

  class FakeWindowOpener
    attr_reader :calls

    def initialize
      @calls = []
    end

    def open(**kwargs)
      @calls << kwargs
    end
  end

  class FakeAssignmentLauncher
    attr_reader :calls

    def initialize(supports_taskrefs: true)
      @calls = []
      @supports_taskrefs = supports_taskrefs
    end

    def preset_supports_taskrefs?(preset_name:, worktree_path: nil)
      @supports_taskrefs
    end

    def launch(**kwargs)
      @calls << kwargs
      {assignment_id: "8or5kx", first_step: "010-onboard", job_path: ".ace-local/assign/jobs/work-on-task-230-job.yml"}
    end
  end

  def test_native_delegation_prepares_actual_role_sequence_and_reuses_assignments
    Dir.mktmpdir("native-work-on") do |root|
      ref = "8xg.t.abc"
      folder = File.join(root, ".ace-tasks", "#{ref}-fixture")
      FileUtils.mkdir_p(folder)
      File.write(File.join(folder, "#{ref}-fixture.s.md"), "---\nid: #{ref}\nstatus: pending\npriority: medium\n---\n# Fixture\n")
      calls = []
      launcher = Object.new
      launcher.define_singleton_method(:ready!) { true }
      launcher.define_singleton_method(:recipient) { "lab-overseer" }
      launcher.define_singleton_method(:call) do |worktree_path:, config_path:, recovery: false|
        config = YAML.safe_load_file(File.join(worktree_path, config_path))
        calls << config.merge("recovery" => recovery)
        {"agent" => "worker-#{config['assignment']}", "assignment" => config["assignment"], "state" => "running"}
      end
      manager = FakeTaskManager.new(ref => {id: ref, status: "pending", metadata: {"roles" => %w[worker reviewer integrator]}})
      work_on = Ace::Overseer::Organisms::WorkOnOrchestrator.new(task_loader: manager,
        lifecycle_exclusion: @exclusion, coworker_launcher: launcher, config: {"runtime" => "herdr"},
        worktree_provisioner: FakeWorktreeProvisioner.new(worktree_path: root, branch: "fixture", created: false))
      first = work_on.call(task_ref: ref)
      second = work_on.call(task_ref: ref)
      paths = Dir.glob(File.join(root, ".ace-local/coworker/prepare/*.yml"))
      assert_equal %w[integrator reviewer worker], paths.map { |path| YAML.safe_load_file(path).fetch("role") }.sort
      assert_equal ["lab-overseer"], paths.map { |path| YAML.safe_load_file(path).fetch("overseer") }.uniq
      assert_equal 3, Dir.glob(File.join(root, ".ace-local/assign/*/assignment.yaml")).size
      assert_equal first[:assignment_id], second[:assignment_id]
      assert_equal true, first[:assignment_created]
      assert_equal false, second[:assignment_created]
      assert_equal %w[worker worker], calls.map { |config| config.fetch("role") }
      # Ordinary legs dispatch without the recovery flag.
      assert_equal [false, false], calls.map { |config| config.fetch("recovery") }
    end
  end

  def native_delegation_fixture(roles: %w[worker reviewer])
    root = Dir.mktmpdir("native-recovery")
    ref = "8xg.t.abc"
    folder = File.join(root, ".ace-tasks", "#{ref}-fixture")
    FileUtils.mkdir_p(folder)
    File.write(File.join(folder, "#{ref}-fixture.s.md"), "---\nid: #{ref}\nstatus: pending\npriority: medium\n---\n# Fixture\n")
    launcher = Object.new
    launcher.define_singleton_method(:ready!) { true }
    launcher.define_singleton_method(:recipient) { "lab-overseer" }
    launcher_calls = []
    launcher.define_singleton_method(:call) do |worktree_path:, config_path:, recovery: false|
      config = YAML.safe_load_file(File.join(worktree_path, config_path))
      launcher_calls << config.merge("recovery" => recovery)
      {"agent" => "coworker-#{config['assignment']}", "assignment" => config["assignment"], "state" => "running"}
    end
    manager = FakeTaskManager.new(ref => {id: ref, status: "pending", metadata: {"roles" => roles}})
    work_on = Ace::Overseer::Organisms::WorkOnOrchestrator.new(task_loader: manager,
      lifecycle_exclusion: @exclusion, coworker_launcher: launcher, config: {"runtime" => "herdr"},
      worktree_provisioner: FakeWorktreeProvisioner.new(worktree_path: root, branch: "fixture", created: false))
    sequence = Ace::Coworker::Molecules::RoleSequenceComposer.new(project_root: root).call(task: ref, roles: roles)
    [root, ref, work_on, launcher_calls, sequence]
  end

  def flip_worker_steps(root, ref, failed_number, done_numbers: [])
    worker_dir = Dir.glob(File.join(root, ".ace-local", "assign", "*", "assignment.yaml")).filter_map do |path|
      data = YAML.safe_load_file(path, permitted_classes: [Time, Date], aliases: true)
      File.dirname(path) if data.is_a?(Hash) && data["name"] == "#{ref}-worker"
    end.first
    raise "worker assignment missing" unless worker_dir
    writer = Ace::Assign::Molecules::StepWriter.new
    Dir.glob(File.join(worker_dir, "steps", "*.st.md")).each do |step_path|
      number = File.basename(step_path, ".st.md").split("-", 2).first
      if number == failed_number
        writer.mark_active(step_path)
        writer.mark_failed(step_path, error_message: "blocked: predecessor stalled")
      elsif done_numbers.include?(number)
        writer.mark_active(step_path)
        writer.mark_done(step_path, report_content: "Verified #{number}", reports_dir: File.join(worker_dir, "reports"))
      end
    end
    worker_dir
  end

  def add_linked_retry(worker_dir, failed_number, number:)
    # Existing queues can place the retry immediately after the last
    # successful step, before the failed step in numeric order.
    original = Dir.glob(File.join(worker_dir, "steps", "#{failed_number}-*.st.md")).first
    parser = Ace::Assign::Atoms::StepFileParser
    fields = parser.extract_fields(parser.parse(File.read(original)))
    Ace::Assign::Molecules::StepWriter.new.create(
      steps_dir: File.join(worker_dir, "steps"),
      number: number,
      name: fields.fetch(:name),
      instructions: fields.fetch(:instructions),
      status: :pending,
      added_by: "retry_of:#{failed_number}")
  end

  def test_native_delegation_recovers_failed_leg_with_pending_linked_retry
    root, ref, work_on, launcher_calls, sequence = native_delegation_fixture
    worker_id = sequence.find { |entry| entry["role"] == "worker" }.fetch("assignment")
    worker_dir = flip_worker_steps(root, ref, "030", done_numbers: %w[010 020])
    add_linked_retry(worker_dir, "030", number: "021")

    result = work_on.call(task_ref: ref)

    # Regression (8yf.t.3ew, retry-refusal): the failed worker leg with a
    # pending linked retry re-enters as an explicit managed recovery on
    # the SAME assignment — the verifier is not selected and no
    # replacement assignment is created.
    assert_equal worker_id, result[:assignment_id]
    assert_equal 1, launcher_calls.length
    assert_equal worker_id, launcher_calls.first.fetch("assignment")
    assert_equal true, launcher_calls.first.fetch("recovery")
    # Failed history and linked-retry semantics are preserved: dispatch
    # is a read-only selection over ace-assign-owned files.
    assert_includes File.read(Dir.glob(File.join(worker_dir, "steps", "030-*.st.md")).first), "status: failed"
    retry_path = Dir.glob(File.join(worker_dir, "steps", "021-*.st.md")).first
    assert_includes File.read(retry_path), "status: pending"
    assert_includes File.read(retry_path), "added_by: retry_of:030"
  ensure
    FileUtils.remove_entry(root) if root && File.directory?(root)
  end

  def test_native_delegation_recovered_leg_exits_to_next_role_after_retry_done
    # Review fix (8yf.t.3ew, 8yf6u7i1): the full recovery arc has a
    # normal-lifecycle exit. After the linked retry completes, the
    # aggregate is a truthful completed verdict (failed row preserved),
    # and the next dispatch selects the REVIEWER leg on the ordinary
    # path instead of refusing the sequence forever.
    root, ref, work_on, launcher_calls, sequence = native_delegation_fixture
    worker_id = sequence.find { |entry| entry["role"] == "worker" }.fetch("assignment")
    reviewer_id = sequence.find { |entry| entry["role"] == "reviewer" }.fetch("assignment")
    worker_dir = flip_worker_steps(root, ref, "030", done_numbers: %w[010 020])
    add_linked_retry(worker_dir, "030", number: "021")

    first = work_on.call(task_ref: ref)
    assert_equal worker_id, first[:assignment_id]
    assert_equal true, launcher_calls.first.fetch("recovery")

    # The recovery executor completes the linked retry; the failed
    # original keeps its failed row (history preserved).
    writer = Ace::Assign::Molecules::StepWriter.new
    retry_path = Dir.glob(File.join(worker_dir, "steps", "021-*.st.md")).first
    writer.mark_active(retry_path)
    writer.mark_done(retry_path, report_content: "Verified retry", reports_dir: File.join(worker_dir, "reports"))

    second = work_on.call(task_ref: ref)
    assert_equal reviewer_id, second[:assignment_id]
    assert_equal false, launcher_calls.last.fetch("recovery"), "an ordinary leg start, never a second recovery"
    assert_equal 2, launcher_calls.length
    assert_includes File.read(Dir.glob(File.join(worker_dir, "steps", "030-*.st.md")).first), "status: failed"
  ensure
    FileUtils.remove_entry(root) if root && File.directory?(root)
  end

  def test_native_delegation_refuses_failed_aggregate_without_retry_and_never_selects_verifier
    root, ref, work_on, launcher_calls, = native_delegation_fixture
    flip_worker_steps(root, ref, "030", done_numbers: %w[010 020])

    # Regression (8yf.t.3ew, completed-aggregate skip): the terminal
    # failed aggregate is refused as an unsuccessful leg — it is never
    # summarized as completed, so the verifier leg is not selected and
    # the dependency deadlock cannot silently form.
    error = assert_raises(Ace::Overseer::Error) { work_on.call(task_ref: ref) }
    assert_includes error.message, "is failed; investigate before dispatch"
    assert_empty launcher_calls, "no executor may start from an unreconciled failed aggregate"
  ensure
    FileUtils.remove_entry(root) if root && File.directory?(root)
  end

  def test_native_delegation_requires_roles_before_creating_a_worktree
    [nil, [], "worker", ["worker", "worker"], ["worker", " worker "]].each do |roles|
      launcher = Object.new
      launcher.define_singleton_method(:ready!) { true }
      provisioner = FakeWorktreeProvisioner.new({})
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        task_loader: FakeTaskManager.new("task" => {id: "task", status: "pending", metadata: {"roles" => roles}}),
        lifecycle_exclusion: @exclusion, coworker_launcher: launcher,
        config: {"runtime" => "herdr"}, worktree_provisioner: provisioner)
      error = assert_raises(Ace::Overseer::Error) { orchestrator.call(task_ref: "task") }
      assert_includes error.message, "explicit nonempty role sequence"
      assert_empty provisioner.calls
    end
  end

  def test_ignored_coordination_task_is_rejected_before_setup_or_dispatch
    Dir.mktmpdir("private-commission") do |root|
      assert system("git", "init", "-q", root)
      File.write(File.join(root, ".gitignore"), "/private/\n")
      folder = File.join(root, "private", "advisor")
      FileUtils.mkdir_p(folder)
      spec = File.join(folder, "advisor.s.md")
      File.write(spec, "private coordinator data")
      provisioner = FakeWorktreeProvisioner.new({})
      launcher = Object.new
      def launcher.ready! = raise("must fail before launcher readiness")
      task = {id: "advisor", status: "pending", path: folder, file_path: spec,
        metadata: {"role" => "second-captain", "hitl_case" => "existing-case"}}
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        task_loader: FakeTaskManager.new("advisor" => task),
        lifecycle_exclusion: @exclusion, coworker_launcher: launcher,
        config: {"runtime" => "herdr"}, worktree_provisioner: provisioner)
      error = assert_raises(Ace::Overseer::Error) { orchestrator.call(task_ref: "advisor") }
      assert_includes error.message, "Git-ignored coordination state"
      assert_includes error.message, "separate project task"
      assert_empty provisioner.calls
      refute Dir.exist?(File.join(root, ".ace-local"))
    end
  end

  def test_resolves_preset_from_task_frontmatter
    Dir.mktmpdir("task.230") do |worktree|
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("230" => {metadata: {"assign" => {"preset" => "fix-bug"}}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "230-feature", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      result = orchestrator.call(task_ref: "230", cli_preset: "quick-implement")

      assert_equal "fix-bug", result[:preset]
      assert_equal "8or5kx", result[:assignment_id]
    end
  end

  def test_on_progress_receives_step_messages
    Dir.mktmpdir("task.232") do |worktree|
      messages = []
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("232" => {metadata: {}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "232-feature", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "232", on_progress: ->(msg) { messages << msg })

      assert messages.any? { |m| m.include?("Loading task 232") }
      assert messages.any? { |m| m.include?("Provisioning worktree") }
      assert messages.any? { |m| m.include?("Worktree created at") }
      assert messages.any? { |m| m.include?("Opening terminal window") }
      assert messages.any? { |m| m.include?("Checking assignment status") }
      assert messages.any? { |m| m.include?("Launching assignment") }
    end
  end

  def test_on_progress_reports_existing_worktree
    Dir.mktmpdir("task.233") do |worktree|
      messages = []
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("233" => {metadata: {}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "233-feature", created: false}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "233", on_progress: ->(msg) { messages << msg })

      assert messages.any? { |m| m.include?("Worktree exists at") }
    end
  end

  def test_on_progress_reports_existing_assignment
    Dir.mktmpdir("task.234") do |worktree|
      messages = []
      existing = {
        "assignment" => {"id" => "existing-id"},
        "focus_step" => {"number" => "020-implement"}
      }
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("234" => {metadata: {}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "234-feature", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) { existing }
      )

      result = orchestrator.call(task_ref: "234", on_progress: ->(msg) { messages << msg })

      assert messages.any? { |m| m.include?("Assignment already active: existing-id") }
      assert_equal "020-implement", result[:first_step]
    end
  end

  def test_passes_subtask_refs_for_orchestrator_task
    Dir.mktmpdir("task.272") do |worktree|
      task = {
        metadata: {"assign" => {"preset" => "work-on-task"}},
        is_orchestrator: true,
        subtask_ids: [
          "8pp.t.q7w.a",
          "8pp.t.q7w.b",
          "8pp.t.q7w.c"
        ]
      }
      launcher = FakeAssignmentLauncher.new
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("272" => task),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "272-orchestrator", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: launcher,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "272")

      assert_equal 1, launcher.calls.length
      call = launcher.calls.first
      assert_equal %w[8pp.t.q7w.a 8pp.t.q7w.b 8pp.t.q7w.c], call[:subtask_refs]
    end
  end

  def test_default_assignment_launcher_uses_injected_task_manager
    task_manager = FakeTaskManager.new("280" => {metadata: {}, is_orchestrator: false})
    captured_task_manager = nil

    Ace::Overseer::Molecules::AssignmentLauncher.stub(:new, ->(**kwargs) {
      captured_task_manager = kwargs[:task_manager]
      FakeAssignmentLauncher.new
    }) do
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: task_manager,
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: "/tmp/worktree", branch: "280-feature", created: false}
        ),
        window_opener: FakeWindowOpener.new,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "280")
    end

    assert_same task_manager, captured_task_manager
  end

  def test_does_not_pass_subtask_refs_for_non_orchestrator_task
    Dir.mktmpdir("task.150") do |worktree|
      task = {metadata: {}, is_orchestrator: false}
      launcher = FakeAssignmentLauncher.new
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("150" => task),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "150-feature", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: launcher,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "150")

      assert_equal 1, launcher.calls.length
      assert_nil launcher.calls.first[:subtask_refs]
    end
  end

  def test_falls_back_to_cli_preset
    Dir.mktmpdir("task.231") do |worktree|
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("231" => {metadata: {}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "231-feature", created: false}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      result = orchestrator.call(task_ref: "231", cli_preset: "quick-implement")

      assert_equal "quick-implement", result[:preset]
    end

  end

  def test_passes_window_preset_from_overseer_config
    Dir.mktmpdir("task.235") do |worktree|
      opener = FakeWindowOpener.new
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("235" => {metadata: {}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "235-feature", created: true}
        ),
        window_opener: opener,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task",
          "window_presets" => {
            "work-on-task" => "work-on-task"
          }
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "235", cli_preset: "work-on-task", runtime: "tmux")

      assert_equal 1, opener.calls.length
      assert_equal(
        {worktree_path: worktree, preset: "work-on-task", runtime: "tmux"},
        opener.calls.first
      )
    end
  end

  def test_passes_no_window_preset_when_mapping_missing
    Dir.mktmpdir("task.236") do |worktree|
      opener = FakeWindowOpener.new
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("236" => {metadata: {}}),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "236-feature", created: true}
        ),
        window_opener: opener,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {
          "default_assign_preset" => "work-on-task",
          "window_presets" => {
            "other-preset" => "work-on-task"
          }
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "236")

      assert_equal 1, opener.calls.length
      assert_equal({worktree_path: worktree, preset: nil}, opener.calls.first)
    end
  end

  def test_multi_input_preserves_order_and_expands_orchestrators_in_place
    Dir.mktmpdir("task.288") do |worktree|
      launcher = FakeAssignmentLauncher.new
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "288" => {
            metadata: {},
            is_orchestrator: true,
            subtask_ids: ["8pp.t.q7w.a", "8pp.t.q7w.b"]
          },
          "287.01" => {metadata: {}, is_orchestrator: false},
          "300" => {metadata: {}, is_orchestrator: false}
        ),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "288-orchestrator", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: launcher,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "288", task_refs: ["288", "287.01", "300"], cli_preset: "work-on-task")

      assert_equal 1, launcher.calls.length
      call = launcher.calls.first
      assert_equal %w[8pp.t.q7w.a 8pp.t.q7w.b 287.01 300], call[:task_refs]
      assert_equal "288", call[:task_ref]
    end
  end

  def test_multi_input_requires_taskrefs_preset_before_side_effects
    Dir.mktmpdir("task.288") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "288-orchestrator", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new(supports_taskrefs: false)

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "288" => {metadata: {}, is_orchestrator: false},
          "287" => {metadata: {}, is_orchestrator: false}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "288", task_refs: %w[288 287], cli_preset: "work-on-task")
      end

      assert_includes error.message, "accepts only single taskref"
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_multi_input_validation_happens_before_side_effects
    Dir.mktmpdir("task.288") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "288-orchestrator", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "288" => {metadata: {}, is_orchestrator: false},
          "999" => nil
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {
          "default_assign_preset" => "work-on-task"
        },
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "288", task_refs: %w[288 999], cli_preset: "work-on-task")
      end

      assert_equal "Task not found: 999", error.message
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_rejects_draft_task_before_side_effects
    Dir.mktmpdir("task.draft") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "draft-feature", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("400" => {metadata: {}, status: "draft"}),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "400")
      end

      assert_includes error.message, "status 'draft'"
      assert_includes error.message, "/as-task-review 400"
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_raises_error_when_no_valid_task_refs_provided
    Dir.mktmpdir("task.empty") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "empty-test", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new({}),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "", task_refs: [])
      end

      assert_equal "No valid task references provided", error.message
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_rejects_single_terminal_task_before_side_effects
    Dir.mktmpdir("task.done") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "done-feature", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("401" => {metadata: {}, status: "done"}),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "401")
      end

      assert_includes error.message, "already terminal"
      assert_includes error.message, "401"
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_rejects_all_terminal_requested_refs_before_side_effects
    Dir.mktmpdir("task.all-done") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "all-done", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "402" => {metadata: {}, status: "done"},
          "403" => {metadata: {}, status: "skipped"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "402", task_refs: %w[402 403], cli_preset: "work-on-task")
      end

      assert_includes error.message, "already terminal"
      assert_includes error.message, "402"
      assert_includes error.message, "403"
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_skips_terminal_requested_ref_in_mixed_set
    Dir.mktmpdir("task.mixed") do |worktree|
      messages = []
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "404" => {metadata: {}, status: "done"},
          "405" => {metadata: {}, status: nil}
        ),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "mixed-set", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      result = orchestrator.call(
        task_ref: "404",
        task_refs: %w[404 405],
        cli_preset: "work-on-task",
        on_progress: ->(msg) { messages << msg }
      )

      assert_equal 1, launcher.calls.length
      assert_equal %w[405], launcher.calls.first[:task_refs]
      assert messages.any? { |m| m.include?("Skipped terminal tasks") && m.include?("404") }
    end
  end

  def test_filters_terminal_subtasks_during_expansion
    Dir.mktmpdir("task.subtask-filter") do |worktree|
      launcher = FakeAssignmentLauncher.new
      task = {
        metadata: {},
        is_orchestrator: true,
        subtask_entries: [
          {id: "8pp.t.q7w.a", status: nil},
          {id: "8pp.t.q7w.b", status: "done"},
          {id: "8pp.t.q7w.c", status: "pending"}
        ]
      }

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new("500" => task),
        worktree_provisioner: FakeWorktreeProvisioner.new(
          {worktree_path: worktree, branch: "500-orchestrator", created: true}
        ),
        window_opener: FakeWindowOpener.new,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      orchestrator.call(task_ref: "500")

      call = launcher.calls.first
      assert_equal %w[8pp.t.q7w.a 8pp.t.q7w.c], call[:task_refs]
      assert_equal %w[8pp.t.q7w.a 8pp.t.q7w.c], call[:subtask_refs]
    end
  end

  def test_rejects_step_whose_dependency_is_not_integrated_before_side_effects
    Dir.mktmpdir("task.blocked") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "blocked-feature", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "600" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                    dependencies: ["8xh.t.grm.3"]},
          "8xh.t.grm.3" => {id: "8xh.t.grm.3", metadata: {}, status: "in-progress"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "600")
      end

      assert_includes error.message, "unsatisfied dependencies"
      assert_includes error.message, "8xh.t.grn.0"
      assert_includes error.message, "8xh.t.grm.3"
      assert_includes error.message, "not integrated yet"
      assert_includes error.message, "open PR does not unlock"
      assert_empty worktree_provisioner.calls
      assert_empty opener.calls
      assert_empty launcher.calls
    end
  end

  def test_starts_step_after_dependency_integration_confirmed
    Dir.mktmpdir("task.unblocked") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "unblocked-feature", created: true}
      )
      opener = FakeWindowOpener.new
      launcher = FakeAssignmentLauncher.new

      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "600" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                    dependencies: ["8xh.t.grm.3"]},
          "8xh.t.grm.3" => {id: "8xh.t.grm.3", metadata: {}, status: "done"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: opener,
        assignment_launcher: launcher,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      result = orchestrator.call(task_ref: "600")

      assert_equal "600", result[:task_ref]
      assert_equal "8or5kx", result[:assignment_id]
      assert_equal 1, worktree_provisioner.calls.length
      assert_equal 1, launcher.calls.length
    end
  end

  def test_finished_worker_does_not_unlock_dependent_step
    Dir.mktmpdir("task.worker-done") do |worktree|
      # A's implement step is done ("work done"), but B depends on A's
      # integration step, which is still pending: B must not start.
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "worker-done-feature", created: true}
      )
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "600" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                    dependencies: ["8xh.t.grm.3"]},
          "8xh.t.grm.1" => {id: "8xh.t.grm.1", metadata: {}, status: "done"},
          "8xh.t.grm.3" => {id: "8xh.t.grm.3", metadata: {}, status: "pending"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "600")
      end

      assert_includes error.message, "8xh.t.grm.3: predecessor not integrated yet (status: pending)"
      assert_empty worktree_provisioner.calls
    end
  end

  def test_cancelled_dependency_predecessor_is_not_satisfaction
    Dir.mktmpdir("task.cancelled-dep") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "cancelled-dep-feature", created: true}
      )
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "600" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                    dependencies: ["8xh.t.gsc.0"]},
          "8xh.t.gsc.0" => {id: "8xh.t.gsc.0", metadata: {}, status: "cancelled"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "600")
      end

      assert_includes error.message, "8xh.t.gsc.0: predecessor cancelled (no accepted/integrated result)"
      assert_empty worktree_provisioner.calls
    end
  end

  def test_missing_and_cyclic_dependencies_block_start
    Dir.mktmpdir("task.bad-deps") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "bad-deps-feature", created: true}
      )
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "600" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                    dependencies: ["8xh.t.missing", "8xh.t.grn.0"]},
          "8xh.t.grn.0" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                            dependencies: ["8xh.t.grn.0"]}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "600")
      end

      assert_includes error.message, "8xh.t.missing: dependency not found"
      assert_includes error.message, "cyclic dependency"
      assert_empty worktree_provisioner.calls
    end
  end

  def test_blocked_subtask_blocks_manager_start
    Dir.mktmpdir("task.blocked-subtask") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "blocked-subtask-feature", created: true}
      )
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "700" => {
            id: "8xh.t.grn", metadata: {}, status: "pending",
            subtasks: [
              {id: "8xh.t.grn.0", metadata: {}, status: "pending",
               dependencies: ["8xh.t.grm.3"]}
            ]
          },
          "8xh.t.grm.3" => {id: "8xh.t.grm.3", metadata: {}, status: "pending"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "700")
      end

      assert_includes error.message, "8xh.t.grn.0"
      assert_includes error.message, "8xh.t.grm.3"
      assert_empty worktree_provisioner.calls
    end
  end

  def test_manager_own_dependencies_gate_the_start_too
    Dir.mktmpdir("task.manager-own-deps") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "manager-own-deps-feature", created: true}
      )
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "700" => {
            id: "8xh.t.grn", metadata: {}, status: "pending",
            dependencies: ["8xh.t.gsc.9"],
            subtasks: [
              {id: "8xh.t.grn.0", metadata: {}, status: "pending"}
            ]
          },
          "8xh.t.gsc.9" => {id: "8xh.t.gsc.9", metadata: {}, status: "pending"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "700")
      end

      # The manager's OWN dependency blocks the whole family start even
      # though the subtask itself has none.
      assert_includes error.message, "8xh.t.grn:"
      assert_includes error.message, "8xh.t.gsc.9: predecessor not integrated yet"
      assert_empty worktree_provisioner.calls
    end
  end

  def test_multi_ref_invocation_with_one_blocked_step_refuses_all
    Dir.mktmpdir("task.multi-ref-blocked") do |worktree|
      worktree_provisioner = FakeWorktreeProvisioner.new(
        {worktree_path: worktree, branch: "multi-ref-feature", created: true}
      )
      orchestrator = Ace::Overseer::Organisms::WorkOnOrchestrator.new(
        lifecycle_exclusion: @exclusion,
        task_loader: FakeTaskManager.new(
          "600" => {id: "8xh.t.grn.0", metadata: {}, status: "pending",
                    dependencies: ["8xh.t.grm.3"]},
          "601" => {id: "8xh.t.grn.1", metadata: {}, status: "pending"},
          "8xh.t.grm.3" => {id: "8xh.t.grm.3", metadata: {}, status: "pending"}
        ),
        worktree_provisioner: worktree_provisioner,
        window_opener: FakeWindowOpener.new,
        assignment_launcher: FakeAssignmentLauncher.new,
        config: {"default_assign_preset" => "work-on-task"},
        assignment_detector: ->(_path) {}
      )

      error = assert_raises(Ace::Overseer::Error) do
        orchestrator.call(task_ref: "600", task_refs: ["600", "601"])
      end

      # All-or-nothing: the ready step 601 must not start either.
      assert_includes error.message, "8xh.t.grn.0"
      assert_empty worktree_provisioner.calls
    end
  end
end
