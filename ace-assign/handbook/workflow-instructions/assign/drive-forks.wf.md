---
name: assign-drive-forks
description: Delegation, scoped execution and interrupted fork recovery for the assignment driver.
doc-type: workflow
---

# Fork and batch execution

Use only with the pinned target and stop conditions from `wfi://assign/drive`.
Return to the common execution loop after reconciling the scoped result.

### 2. Auto-Delegate Fork Subtrees (When Applicable)

Before executing the current step inline, check whether the active step is inside a fork-enabled subtree.

#### Pre-Fork Clean Tree Guard

Before launching any `fork-run`, verify the working tree is clean:

```bash
DIRTY=$(git status --short)
if [ -n "$DIRTY" ]; then
  # Filter out expected assignment metadata (always dirty during drive)
  UNRELATED=$(echo "$DIRTY" | grep -v '\.ace-local/assign/' | grep -v '\.ace-tasks/' | grep -v '\.ace-retros/')
  if [ -n "$UNRELATED" ]; then
    echo "WARNING: Unrelated dirty files detected before fork-run:"
    echo "$UNRELATED"
    # Commit to prevent fork agent stall
    ace-git-commit -i "pre-fork: commit dirty tree before ${FORK_ROOT}"
  fi
fi
```

This prevents fork agents from stalling on pre-existing unrelated changes. Assignment metadata files (`.ace-local/`, `.ace-tasks/`, `.ace-retros/`) are expected to be dirty during drive execution and are excluded.

Dirty-tree classification rule:

- Do not auto-commit every unrelated dirty path.
- First classify the dirty state:
  - **intentional work**: user edits, task implementation, or other meaningful repo changes that must be preserved
  - **generated side effects**: bootstrap/config scaffolding, handbook projection output, caches, or other machine-generated files outside the current task scope
- If the dirty paths are intentional work, preserve them and either continue with scope awareness or commit them deliberately.
- If the dirty paths are generated side effects outside the current task scope, clean/reset them before `fork-run` instead of committing them.
- Only stop for user input when classification remains ambiguous after inspection.

Example:

- A bulk untracked `.ace/...` tree created by `ace-config sync` is generated side-effect output. Clean it; do not create a "pre-fork" commit for it.

#### Delegation Rule

**FORK SIGNAL**: If a step row shows `yes` in the `FORK` column, the step itself has `context: fork` and MUST be delegated via `fork-run`.

| Column | Meaning | Action |
|--------|---------|--------|
| `FORK: yes` | Step has `context: fork` | Delegate via `fork-run` |
| `FORK: ` (empty) | Step is not fork-enabled | Execute inline (or inspect fork-enabled children if batch parent) |

**Example status output:**

```
NUMBER       STATUS       NAME                           FORK   CHILDREN
------------------------------------------------------------------------------
010          ✓ Done       onboard
020          ○ Pending    implement-step                 yes
```

Step 020 shows `FORK: yes` → run:

```bash
ace-assign fork-run --assignment <id>@020
```

**Delegation boundary rule**

- Outside a delegated fork scope, do NOT execute fork steps inline.
- First decide whether the fork boundary is already entered before issuing `fork-run`.
- If scoped status for `--assignment <id>@<root>` already resolves work inside `<root>`, the fork boundary is already entered: continue inline and never call `fork-run` again for the same `<root>`.
- A same-root call to `ace-assign fork-run --assignment <id>@<root>` from inside that exact scoped subtree is invalid and must be treated as an error, not a retry path.
- If the scoped root itself is active and no child in that subtree is active yet, run:

  - `ace-assign start --assignment "$ASSIGNMENT_TARGET"`

- After a child step inside the scoped subtree becomes active, continue executing that child inline within the same scope.
- Only if the current step is a top-level step with `FORK: yes` and no matching scope is already active should the driver delegate via `fork-run`.

#### Nested Batch Containers (Container → Fork Children)

A batch container (e.g., `010`) may have children but no fork context itself (`FORK` column empty). In that case, delegate child steps according to scheduler metadata on the parent:

- `batch_parent: true`
- `parallel: true|false`
- `max_parallel: <N>`
- `fork_retry_limit: <N>` (default `1`)

**How to distinguish:**

- **Direct fork target**: `FORK: yes` on the current step → fork-run the current step.
- **Batch container**: `FORK: ` on parent, but children include `FORK: yes` steps.

**Pattern for batch containers:**

```bash
# Read scheduler metadata from parent step 010
# parallel=false  => sequential, still fork every child
# parallel=true   => windowed fork concurrency with max_parallel
```

**Sequential mode (`parallel: false`)**

- Iterate pending child steps in number order.
- For each child with `FORK: yes`, run:

  - `ace-assign fork-run --assignment <id>@<child>`

- Re-check status after each child.
- Do not pause for user input between children -- treat the batch loop as a single unit (see Batch Continuation Rule below).

**Parallel mode (`parallel: true`)**

- `max_parallel` is an in-flight concurrency cap, not a wave size.
- Maintain up to `max_parallel` in-flight child `fork-run` processes.
- Launch only child steps with `FORK: yes`.
- Refill a free slot immediately when any child completes, until pending queue is empty.
- Do not launch a fixed group and wait for the whole group to finish before launching more work.

**Rolling scheduler loop (required)**

1. Build pending fork-child queue in step-number order.
2. Launch children until `in_flight == max_parallel` or pending is empty.
3. Wait for any in-flight child to finish, then record done/failed state.
4. If child succeeded, immediately launch the next pending child; if no pending remains, continue draining in-flight children.
5. Stop only when both pending and in-flight are empty.

**Batch Continuation Rule**

The driver MUST NOT pause for user input between child fork-runs within a batch container. After each child completes:

1. Verify the child's reports (see Subtree Guard below).
2. If reports indicate successful completion, immediately launch the next pending child.
3. Treat the entire batch loop as a single unit of execution -- only pause on quality concerns flagged during report review.
4. For timeout-constrained environments: launch `fork-run` in background, poll for completion, then loop to the next child without pausing.

Conversational boundary rule:

- Do not end the turn or emit a final user-facing completion summary after a child subtree unless the entire assignment now satisfies a real stop condition from the Run-Until-Blocked Contract in `wfi://assign/drive`.
- If child `010.01` completes, reports are clean, and `010.02` is still pending, immediately advance/resume the queue and continue driving.
- Treat child-subtree completion as progress within the same drive session, not as permission to stop.

**Failure policy (retry-then-stop)**

- On any child failure:

  - Pause launching new children immediately.
  - Wait for in-flight children to finish.
  - Retry failed child once (`fork_retry_limit=1` default).
  - If retry succeeds, resume launches.
  - If retry fails, stop driving and fail the batch subtree.

#### Example

```bash
STATUS_JSON=$(ace-assign status --assignment "$ASSIGNMENT_TARGET" --format json)
ASSIGNMENT_ID=$(echo "$STATUS_JSON" | ruby -rjson -e 'puts JSON.parse(STDIN.read).dig("assignment", "id")')
SCOPED_ROOT="${ASSIGNMENT_TARGET#*@}"
ACTIVE_STEP=$(echo "$STATUS_JSON" | ruby -rjson -e '
  scoped_root = ARGV[0].to_s
  active = Array(JSON.parse(STDIN.read)["active_steps"])
  child = active.find { |step| step["number"] != scoped_root && step["number"].start_with?("#{scoped_root}.") }
  puts(child ? child["number"] : active.first&.fetch("number", nil))
' "$SCOPED_ROOT")

if [ -n "$SCOPED_ROOT" ] && [ "$ACTIVE_STEP" = "$SCOPED_ROOT" ]; then
  ace-assign start --assignment "$ASSIGNMENT_TARGET"
  continue
fi

FORK_ROOT=$(echo "$STATUS_JSON" | ruby -rjson -e '
  scoped_root = ARGV[0].to_s
  active = Array(JSON.parse(STDIN.read)["active_steps"])
  next_fork = active.find do |step|
    step["context"] == "fork" &&
      (scoped_root.empty? || (step["number"] != scoped_root && !step["number"].start_with?("#{scoped_root}.")))
  end
  puts next_fork["number"] if next_fork
' "$SCOPED_ROOT")
if [ -n "$FORK_ROOT" ] && [ "$FORK_ROOT" != "$SCOPED_ROOT" ]; then
  ace-assign fork-run --assignment "${ASSIGNMENT_ID}@${FORK_ROOT}"
  # Re-check status after subtree delegation completes
  continue
fi
```

`fork-run` executes the entire subtree in one dedicated process and returns when the subtree is complete or failed.

#### Fork Wait Continuation Rule

After launching `ace-assign fork-run`, the driver remains inside the same drive session.

- If fork session metadata includes `callback_pane`, callback mode is active. In that case:

  - do not poll the forked subtree on a timer
  - do not run the `sleep 360` loop
  - remain idle after launch and wait for the child forked agent to send a final status message back into the origin pane
  - treat the callback message as the trigger to resume the parent drive loop
  - if the callback never arrives and the session is resumed later, recover from assignment state and scoped status instead of waiting forever

- Treat "fork subtree is still running" as an internal progress state, not as a stop condition.
- Do not end the turn, emit a final user-facing completion summary, or hand control back to the user merely because the driver is waiting on fork completion.
- Poll the forked subtree every 6 minutes by default. Use two signals on each poll:

  1. poll the live fork session/process handle
  2. poll scoped assignment status with `ace-assign status --assignment "${ASSIGNMENT_ID}@${FORK_ROOT}"`

- Treat scoped assignment status as the source of truth for subtree completion. Terminal PTY output is helpful telemetry, but it is not the canonical completion signal.
- Continue polling until one of these is true:

  - the `fork-run` process exits
  - scoped status for the subtree proves every step inside that subtree is terminal (`done` or `failed`)
  - the workflow reaches a documented blocker or failure path

- If scoped subtree status is terminal, immediately treat the fork as complete even if the PTY stayed quiet or the original terminal handle has already disappeared.
- A quiet terminal is not a stall by itself. Only treat the fork as stalled when there is no scoped status movement, no new subtree reports, and no process exit for about 30 minutes.
- When the wait ends, immediately re-enter the parent drive loop. Do not stop between "fork finished" and "next runnable step started."

#### Fork Callback Rule

When `ACE_ASSIGN_CALLBACK_PANE` is present in the forked child environment:

- before stopping for either success or failure, send one final sentence back to the origin pane with direct `ace-runtime send`
- use the exact pane target from `ACE_ASSIGN_CALLBACK_PANE`
- use a success sentence shaped like:

  ```bash
  ace-runtime send --pane "$ACE_ASSIGN_CALLBACK_PANE" --msg "Fork subtree ${FORK_ROOT} for assignment ${ASSIGNMENT_ID} completed. Resume parent assignment drive now." --key Enter
  ```

- use a failure sentence shaped like:

  ```bash
  ace-runtime send --pane "$ACE_ASSIGN_CALLBACK_PANE" --msg "Fork subtree ${FORK_ROOT} for assignment ${ASSIGNMENT_ID} failed. Resume parent assignment drive and inspect scoped status." --key Enter
  ```

- do not invent a new skill or wrapper for this callback; use `ace-runtime send` directly

#### Post-Fork Resume Checklist

Immediately after the fork wait ends, run this checklist in order:

1. If `fork-run` exited non-zero, enter [Fork-Run Recovery](#fork-run-recovery).
2. Read and review subtree reports.
3. Check for uncommitted changes and commit safety-net leftovers if needed.
4. Query parent assignment status.
5. If no active step exists but pending work remains, run:

   ```bash
   ace-assign start --assignment "$ASSIGNMENT_TARGET"
   ```

6. If pending or `active` work remains and no blocker was recorded, continue the main loop immediately.
7. Only stop if the assignment now satisfies a real stop condition from the Run-Until-Blocked Contract in `wfi://assign/drive`.

#### Scoped Worker Completion Boundary

When `ASSIGNMENT_TARGET` already includes `@<root>`, the current process is the subtree worker, not the parent orchestrator.

- After report review, re-check `ace-assign status --assignment "$ASSIGNMENT_TARGET"`.
- If that scoped status is terminal, stop immediately.
- Do not query the parent assignment from that scoped worker.
- Do not widen a scoped target back to parent assignment status.
- Do not continue into later sibling roots such as `070` from `/as-assign-drive <id>@040`.
- Parent resume after subtree completion belongs only to the unscoped driver that launched the fork.

Detached-resume rule:

- If a prior drive session or terminal ended, a new `/as-assign-drive` invocation MUST recover from assignment state, not from the old terminal handle.
- On re-entry, first inspect parent `ace-assign status --assignment "$ASSIGNMENT_TARGET"` and, when applicable, scoped subtree status for the last in-flight fork root.
- If the child subtree is already terminal, run the same post-fork checklist immediately and continue the parent queue without waiting for any historical `fork-run` session to be observed again.

Concrete example:

- Incorrect: launch `fork-run` for `040`, post "waiting on subtree", stop responding, and never resume `070`.
- Correct: launch `fork-run` for `040`, poll until it finishes, review reports, re-check `ace-assign status --assignment "$ASSIGNMENT_TARGET"`, then advance and launch `070` if it is the next runnable step.
- Correct after interruption: re-run `/as-assign-drive <assignment-id>`, detect that `040` is already terminal from scoped status/reports, then immediately advance and launch `070`.

> **Long-running execution:** `fork-run` typically takes 10-30 minutes depending on subtree complexity. If your environment has bash timeout limits (e.g., Claude Code's 10-minute Bash tool limit), run `fork-run` in background and poll for completion:
>
> ```bash
> # Run fork-run in background (use run_in_background: true in Claude Code)
> ace-assign fork-run --assignment "${ASSIGNMENT_ID}@${FORK_ROOT}" &
>
> # Poll scoped status every 6 minutes until subtree completes
> while true; do
>   STATUS_JSON=$(ace-assign status --assignment "${ASSIGNMENT_ID}@${FORK_ROOT}" --format json)
>   COMPLETE=$(echo "$STATUS_JSON" | ruby -rjson -e '
>     json = JSON.parse(STDIN.read)
>     steps = json["steps"] || []
>     puts steps.all? { |step| step["status"] == "done" || step["status"] == "failed" }
>   ')
>   [ "$COMPLETE" = "true" ] && break
>   sleep 360
> done
> ace-assign status --assignment "$ASSIGNMENT_TARGET"
> ```

#### Subtree Completion: Task Status Verification

After a fork subtree completes (work-on-task finishes successfully):

1. **Verify ace-task status matches assignment status.** If the assignment shows `work-on-task` as done but ace-task still shows `in-progress`, status drift has occurred.

2. **If mark-task-done step was NOT included in the assignment** (common for ad-hoc assignments):

   ```bash
   # Manually sync status before reporting subtree complete
   ace-task done {taskref}
   ace-task {taskref}  # Verify it shows status: done
   ```

3. **Report the subtree complete only after verification.** This prevents the orchestrator from showing work as done while ace-task shows it as in-progress.

#### Subtree Guard: Review Fork Reports Before Continuing

After fork-run returns and completion is verified, the driver acts as the **guard** for the subtree. Before continuing to the next step:

1. **Read all subtree report files** from `.ace-local/assign/<assignment-id>/reports/`:

   ```bash
   # List and read all reports for the completed subtree
   ls .ace-local/assign/${ASSIGNMENT_ID}/reports/${FORK_ROOT}.*
   # Read each report file to review the forked agent's work
   ```

2. **Check for uncommitted changes** left by the fork agent:

   ```bash
   DIRTY=$(git status --short)
   if [ -n "$DIRTY" ]; then
     echo "WARNING: Fork subtree ${FORK_ROOT} left uncommitted changes:"
     echo "$DIRTY"
     # Commit orphaned changes as safety net
     ace-git-commit -i "commit changes left by fork subtree ${FORK_ROOT}"
   fi
   ```

   Fork agents are expected to commit all their work. Uncommitted files indicate incomplete commit discipline -- note this when reviewing reports.
3. **Verify quality**: Check that reports indicate successful completion, not just step advancement.
4. **Flag concerns**: If any report indicates partial work, errors, or skipped steps, stop and ask the user before continuing.
5. **Only then continue** the main drive loop to the next step.

> The driver is the only entity with cross-subtree visibility. Skipping report review means errors in one subtree propagate silently to the next.

#### Queue Advancement After Batch Container Completion

After all fork subtrees within a batch container complete, the container auto-marks as Done. However, the queue pointer may not automatically advance to the next top-level step.

**After verifying all fork subtree reports**, if `ace-assign status` shows no active step (all completed steps but no new active step), run:

```bash
ace-assign start --assignment "$ASSIGNMENT_TARGET"
```

This advances the queue to the next pending top-level step.

If pending steps still remain after this queue advancement, continue the drive loop immediately. Do not stop after printing a partial progress summary.

Concrete example:

```text
010.01 done
010.02 pending
010.03 pending
Current Step: none
```

This state means "resume driving", not "return final status". Run:

```bash
ace-assign start --assignment "$ASSIGNMENT_TARGET"
```

then continue the loop from status check.

#### Fork-Run Recovery

When `fork-run` exits non-zero, invoke the fork recovery workflow:

```bash
ace-bundle wfi://assign/recover-fork
```

Or invoke via skill: `/as-assign-recover-fork ${ASSIGNMENT_ID}@${FORK_ROOT}`

The recovery workflow handles three scenarios:

| Scenario | Signal | Recovery |
|----------|--------|----------|
| **Crash with partial progress** | `exit != 0` + uncommitted files or mixed step status | Commit partial work, inject recovery-onboard + continue-work children, re-fork |
| **Provider unavailability** | `exit != 0` + timeout/hang error (no code bug) | LLM-tool steps: inline or retry child. Code steps: wait or escalate |
| **Mixed state after provider failure** | Done + failed + pending children | Inject retry children, re-fork |

**Key principles** (enforced by the recovery workflow):

- Never execute fork work inline (except LLM-tool steps during provider unavailability)
- Recovery steps are always children inside the subtree, never top-level siblings
- Recovery-onboard must list explicit report file paths (not semantic references)
- Continue-work must copy the original failed step's instructions verbatim

See `wfi://assign/recover-fork` for the full protocol, detection rules, and recovery step construction templates.
