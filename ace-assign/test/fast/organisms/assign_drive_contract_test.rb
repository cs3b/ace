# frozen_string_literal: true

require_relative "../../test_helper"

class AssignDriveContractTest < AceAssignTestCase
  def test_drive_workflow_enforces_no_skip_and_local_execution_policy
    content = drive_workflow

    assert_includes content, "Planned steps are mandatory work items. Do not skip them by judgment."
    assert_includes content, 'Never use report text to "skip" or synthesize completion for planned steps.'
    assert_includes content, "### 4. Execute the Active Step Directly"
    assert_includes content, "ace-assign finish --message"
    assert_includes content, "exact error output"
    refute_includes content, "Skip Assessment"
    refute_includes content, "Attempt-First"
    refute_includes content, "attempt start"
    refute_includes content, "refs/ace/execution"
    refute_includes content, "journal"
  end

  def test_drive_workflow_documents_status_and_callback_fork_resume_paths
    forks = File.read(File.expand_path("../../../handbook/workflow-instructions/assign/drive-forks.wf.md", __dir__))
    assert_includes drive_workflow, "wfi://assign/drive-forks"
    assert_includes drive_workflow, "--mode resume"
    assert_includes drive_workflow, "`llm.policy.planning: inline`"
    assert_includes drive_workflow, "Never run a planning command"
    assert_includes drive_workflow, "authorized packet or `ace-bundle --preview`"
    assert_includes drive_workflow, "Only when planning commands are allowed, use `ace-task plan REF --preview`"
    assert_includes drive_workflow, "any permitted `ace-task plan REF --context`"
    refute_includes drive_workflow, "sleep 360"
    content = drive_workflow + forks

    assert_includes content, "If fork session metadata includes `callback_pane`, callback mode is active."
    assert_includes content, "do not poll the forked subtree on a timer"
    assert_includes content, "wait for the child forked agent to send a final status message back into the origin pane"
    assert_includes content, "ACE_ASSIGN_CALLBACK_PANE"
    assert_includes content, 'ace-runtime send --pane "$ACE_ASSIGN_CALLBACK_PANE"'
    assert_includes content, "Poll the forked subtree every 6 minutes by default."
    assert_includes content, "Treat scoped assignment status as the source of truth for subtree completion."
    assert_includes content, "ace-assign step --assignment \"$ASSIGNMENT_TARGET\""
    assert_includes content, "If scoped subtree status is terminal, immediately treat the fork as complete"
    assert_includes content, "If a prior drive session or terminal ended, a new `/as-assign-drive` invocation MUST recover from assignment state"
    assert_includes content, "Correct after interruption: re-run `/as-assign-drive <assignment-id>`"
    assert_includes content, "sleep 360"
    assert_includes content, "First decide whether the fork boundary is already entered before issuing `fork-run`."
    assert_includes content, "same-root call to `ace-assign fork-run --assignment <id>@<root>` from inside that exact scoped subtree is invalid"
    assert_includes content, "continue inline and never call `fork-run` again for the same `<root>`"
    assert_includes content, 'ace-assign start --assignment "$ASSIGNMENT_TARGET"'
    assert_includes content, "ACE_ASSIGN_DEFAULT_TARGET"
    assert_includes content, "If `ASSIGNMENT_TARGET` includes `@<root>`, that scoped subtree is the entire execution boundary."
    assert_includes content, "Do not widen a scoped target back to parent assignment status."
    assert_includes content, "Do not continue into later sibling roots such as `070` from `/as-assign-drive <id>@040`."
  end

  def test_drive_skill_remains_a_thin_workflow_wrapper
    content = drive_skill

    assert_includes content, "workflow: wfi://assign/drive"
    assert_includes content, "Load and run `ace-bundle wfi://assign/drive`"
    assert_includes content, "source of truth for fork completion"
    assert_includes content, "re-enter from assignment state"
    refute_includes content, "Planned steps are mandatory work items."
    refute_includes content, "External Action Rule (Attempt-First)"
  end

  private

  def drive_workflow
    @drive_workflow ||= File.read(File.expand_path("../../../handbook/workflow-instructions/assign/drive.wf.md", __dir__))
  end

  def drive_skill
    @drive_skill ||= File.read(File.expand_path("../../../handbook/skills/as-assign-drive/SKILL.md", __dir__))
  end
end
