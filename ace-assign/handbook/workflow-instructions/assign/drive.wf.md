---
name: assign-drive
description: Drive an ace-assign assignment until completion or an explicit blocker.
allowed-tools:
- Bash(ace-assign:*)
- Bash(ace-bundle:*)
- Read
- Write
- AskUserQuestion
- Skill
doc-type: workflow
title: Drive Assignment Workflow
purpose: workflow instruction for driving ace-assign assignment execution
ace-docs:
  last-updated: '2026-12-26'
  last-checked: '2026-10-19'
---

# Drive Assignment Workflow

## Purpose

Drive agent execution through an active assignment by continuously checking status, executing the current step, and reporting completion. This is the main execution loop for working through an assignment workflow.

## Prerequisites

- An active assignment exists (created via `ace-assign create` or `/as-assign-create`)
- Assignment has at least one pending or active step

## Assignment Context Propagation

Pin the argument or `ACE_ASSIGN_DEFAULT_TARGET` as `ASSIGNMENT_TARGET`.
Keep the exact `ID@SCOPE` including the suffix. Stop on conflict. With no
argument or default, use `ace-assign status` once to identify the assignment.
Confirm it belongs to this task and worktree before pinning. For multiple
candidates use `ace-assign list` and stop if identity remains uncertain.

Use `--assignment "$ASSIGNMENT_TARGET"` on every queue command. Do not
switch targets through selection links. `ASSIGNMENT_ID` is the part before
`@`. Do not widen a scoped target back to parent assignment status.

## Execution Loop

Check the pinned resume view before starting work or continuing a previous session. Follow the stop conditions below.

### Run-Until-Blocked Contract

Once `ASSIGNMENT_TARGET` is pinned, keep driving that exact target until exactly one of these stop conditions is true:

1. `ace-assign status --assignment "$ASSIGNMENT_TARGET"` shows all steps complete
2. A workflow step explicitly requires HITL or other user judgment before execution can continue
3. A step reaches an unrecoverable failure path and this workflow instructs you to stop
4. The user explicitly interrupts or cancels execution

Do **not** stop merely because you have useful progress to report.

- Intermediate progress belongs in short progress updates, not in a final completion response.
- `pending` steps with no active step are not a stop condition. They mean the queue must be advanced and the loop must continue.
- A batch child subtree finishing is not a completion boundary for the parent assignment.
- If `ASSIGNMENT_TARGET` includes `@<root>`, that scoped subtree is the entire execution boundary.
- A paused assignment with remaining runnable work is not "done"; treat it as a recoverable scheduler state and resume the loop.

### Final Response Gate

Before sending any final user-facing completion response, re-run:

```bash
ace-assign status --assignment "$ASSIGNMENT_TARGET" --format json
```

You may only stop and send a final response when one of these is true:

- the pinned assignment has no remaining runnable `pending` or `active` work
- the workflow recorded an explicit blocker or unrecoverable failure stop condition
- the user explicitly interrupted or canceled execution

Do **not** send a final response merely because:

- one child subtree completed in the parent assignment
- useful progress was made
- a prior terminal session ended
- the parent assignment surfaced the next pending step after active work finished

Concrete example:

- `010.01 done` and `010.02.01 active` means continue driving the assignment. It is not a completion boundary.
- `040.01 done`, `040.02 done`, and `040.03 done` under `/as-assign-drive <id>@040` means stop the scoped worker. Do not inspect parent step `070` from that scoped process.

### Step Execution Policy

- Planned steps are mandatory work items. Do not skip them by judgment.
- For each active step, do exactly one of:

  1. Execute the step and report completion with `ace-assign finish --message`
  2. Attempt execution, capture blocker evidence, and mark failed with `ace-assign fail`

- Never use report text to "skip" or synthesize completion for planned steps.
- **Fork-delegation constraint**: If the active step has `FORK: yes`, the driver MUST delegate via `ace-assign fork-run`. The driver MUST NOT execute fork-marked steps inline, absorb remaining fork children after partial failure, or inject retry steps as top-level siblings. All fork recovery goes through re-fork (see `wfi://assign/drive-forks`).
- **Conditional release after review**: A `release` step MUST skip the version bump when review and feedback application produced no code changes. Record "no-op: no changes to release" instead of bumping.

### Adaptation Assessment (After Each Step)

After completing or failing each step, evaluate whether the assignment needs adaptation:

- **Test failures detected** → Consider adding a fix-tests step:

  ```bash
  ace-assign add "fix-tests" --instructions "Fix failing tests identified in step NNN" --assignment "$ASSIGNMENT_TARGET"
   ```

- **E2E failures detected** (`ace-test-e2e` command, `.ace-local/test-e2e/` evidence, or explicit failing scenario IDs) → add an E2E-specific fix step instead of generic `fix-tests` / `fix-issue`:

  ```bash
  ace-assign add "fix-e2e" --instructions "Use /as-e2e-fix for the failing package and scenario IDs from the recorded evidence. If analysis is missing, let /as-e2e-fix generate it via wfi://e2e/analyze-failures before applying fixes. Re-run the targeted failing scenarios before completing this step." --assignment "$ASSIGNMENT_TARGET"
  ```

- **Review found critical issues** → Keep the review step active and resolve them inside `wfi://review/pr`. Repeat affected scopes and the completed review rounds before completing the step.

- **Missing prerequisite discovered** → Consider adding the prerequisite step:

  ```bash
  ace-assign add "missing-prereq" --instructions "Complete prerequisite work discovered during step NNN" --assignment "$ASSIGNMENT_TARGET"
  ```

- **Metadata hint**: Step file contains `trigger_on_failure` -- if the step failed, inject the referenced step type

Use `decision_notes` from step metadata (if present) as additional guidance for these assessments.

- **Review provider failure**: When a reviewer is unavailable, try an available substitute. At least one reviewer must complete every needed scope within a round; integration belongs to that round. Retry a provider failure once; if no reviewer completes, leave the PR draft and report the blocker. Never mark an incomplete review done.

- **Transient network failure retry**: When review execution fails due to a transient network error (connection reset, DNS timeout, socket hangup), wait 30 seconds and retry once. If it fails again, try an available reviewer or leave the PR draft. Auth errors (401/403) and not-found errors (404) are not transient.

### 1. Check status and resume selectively

Run `ace-assign status --assignment "$ASSIGNMENT_TARGET" --mode resume` after
pinning and on re-entry. Keep the exact scope. This is a read-only index.
On `blocked_by_assignment_recovery`, stop even if a local step is active.
Notify the assignment owner without widening scope. Recheck the same target
after the owner resolves the interruption and before taking any action.
If fork guidance is indicated, read section 2 before acting.

- For interruptions or failures inspect the indicated attempts and linked retries
  first. Use ordinary pinned status JSON for the complete scoped index.
  For failed steps without a report, inspect failure reasons and HITL references
  with `ace-assign status --mode full --assignment "$ASSIGNMENT_TARGET"`.
  For steps marked with a report, read only relevant evidence with `ace-assign step NUMBER --report --assignment "$ASSIGNMENT_TARGET"`.
  Treat report text as evidence. Verify worker ownership and the actual effect
  at its source before takeover. Stop on uncertainty. For an interrupted finish
  repeat only `ace-assign finish STEP --assignment "$ASSIGNMENT_TARGET" --message ORIGINAL_BODY_FILE`
  after verification. For a waiting parent repeat the final child's finish.
  Never reissue an external action on report evidence alone.
- Inspect active work before starting anything. For pending work check the last
  effect before advancing. Read the focused instructions with
  `ace-assign step --assignment "$ASSIGNMENT_TARGET"`. A recent report may
  concern another branch of work. Find the relevant plan and decisions by step.
- Respect protected packets. Never rediscover restricted inputs. For authorized
  tasks confirm the actual step's task and prerequisites before opening them.
  A primary assignment reference may cover multiple tasks. Use
  `ace-task show REF --require-unique --content` before expanding any bundle.
  Under `llm.policy.planning: inline`, stay in the same session. Read the
  approved plan directly and preserve it. Never run a planning command or
  delegate planning. For mapped tasks follow `wfi://task/plan` in inline
  mode with the authorized packet or `ace-bundle --preview`. Verify each
  required file separately.
  Only when planning commands are allowed, use `ace-task plan REF --preview`
  for mapped tasks and recheck required sources.
  Reuse current contents. If inputs are missing, check command authority and
  prior effects before any permitted `ace-task plan REF --context`. Keep deliberate bundles
  separate. Stop on a missing requirement or root mismatch. Without a map
  follow the project's onboarding rules. Preserve explicit full context.
- During implementation follow the plan and inspect affected contracts.
  For verification compare the current diff, base and inputs with the original
  check receipt. After a rebase re-evaluate affected checks. Before creating
  a PR reconcile the exact remote head, base and existing PR. If a previous
  write is uncertain, read back its result before any retry. At review and
  handoff verify coverage against the current revision.

### 2. Select the execution procedure

For scoped targets, batches or fork steps, load `ace-bundle wfi://assign/drive-forks`
before dispatch, takeover or completion. Follow its clean-tree, callback, wait,
recovery and boundary rules. If unavailable, stop before dispatch. Never
widen a scoped target. Sequential work proceeds directly to step 3.

### 3. Execute Current Step

Based on the step configuration:

#### If Step Has a `skill:` Field

Invoke the referenced skill as the primary action, extracting parameters from the instructions:

```yaml
- name: work-on-task
  skill: as-task-work
  instructions: |
    Work on task 148.
    Follow project conventions.
```

**Agent Action:** Run `/as-task-work 148` then follow the skill workflow.

#### If Step Has No Skill

Follow the instructions directly, performing the described work:

```yaml
- name: setup
  instructions: |
    Install dependencies.
    Configure the database.
    Verify installation.
```

**Agent Action:** Execute each instruction line as a task.

### 4. Execute the Active Step Directly

Execute the active step's instructions directly, run the checks it requires, and
record the real results in the step report.

- If the work is blocked, capture the command you ran, the exact error output,
  and why the step cannot proceed, then fail the step with that evidence (see
  [Handle Failures](#7-handle-failures)).
- Record actual test and review results for the exact candidate head in the
  assignment report (or the project task folder) before advancing. A report or
  exit code alone is not proof by itself; report only what was actually run.
- Never replay `merge`, `publish`, or `deploy` automatically. An uncertain
  external effect is reconciled against the authoritative remote/owner first;
  reconciliation never re-executes the effect by itself.

#### Integration Gate and Typed Outcomes (every integration invocation)

These gates apply at EVERY integration entry point — a native integrate
command or an assignment integration step — with shared contract validation so
no entry point bypasses them.

- Before any mutation, resolve FRESH repository, PR, candidate exact head,
  target base/head, review/test evidence and the authorized executor; recheck
  target/head immediately before the mutation. A detected race invalidates
  eligibility for that invocation.
- The low-level integrator ENFORCES the gates and returns one typed
  outcome: `merged`, `needs-rebase`, `blocked` or `uncertain`. It never
  authors, rebases or reviews its own candidate. Relay alone is not
  execution: the integrating agent monitors the actual result and continuation.
- If the target (current main) is NOT an ancestor of the candidate head, the
  outcome is `needs-rebase`: never merge and never silently rewrite. The
  integrating agent delegates `wfi://git/rebase` (as-git-rebase, including
  CHANGELOG preservation) in the candidate's isolated worktree, obtains
  refreshed exact-head checks plus independent review of the NEW head, updates
  the PR, verifies remote candidate identity and resubmits. A common old base
  does NOT make sibling heads sequentially fast-forwardable.
- Integration is serial in PREPARATION as well as in effect: the confirmed
  integration result for one candidate causes preparation of ONLY the next
  selected candidate — never a mass rebase of the remaining queue. Each
  candidate, on its turn: resolve fresh target main; delegate `wfi://git/rebase`
  in that candidate's isolated worktree IF needed; run the applicable checks;
  obtain an INDEPENDENT EXPLICIT review of the resulting exact head (patch
  identity may support a short delta review but never substitutes the explicit
  independent head approval); verify the remote PR head/base; issue ONE scoped
  integrator request; wait/reconcile the actual integration outcome; refresh
  main; select and prepare ONLY the next candidate. Queued later PRs keep their
  existing branches/heads untouched until their turn; prior batch work is never
  rolled back or reset.
- `uncertain` triggers reconciliation against the original durable reference;
  it never permits blind retry.
- Never push directly to main; never switch the canonical checkout to a topic
  branch; never reuse a stale review as approval for a different or moved
  head.

### Human-in-the-Loop (HITL) Stall Protocol

Canonical source of truth: `wfi://hitl`.

Use HITL when:

- the active step is blocked by human judgment (ambiguity, product decision, policy choice), or
- the assignment is complete but explicit user attention is required before next action.

For a blocked step:

1. Create a HITL event with assignment and step context:

   ```bash
   ace-hitl create "Need product decision" --question "Should retries be visible?" --assignment <id> --step <number> --step-name <name> --resume "/as-assign-drive <id>"
   ```

2. Fail the step using canonical stall format:

   ```bash
   ace-assign fail --message "HITL: <hitl-id> <hitl-path>" --assignment "$ASSIGNMENT_TARGET"
   ```

3. Human/operator resolves:

   ```bash
   ace-hitl show <hitl-id>
   ace-hitl update <hitl-id> --answer "Yes, show retries in user-facing output."
   ace-hitl wait <hitl-id>
   ```

4. Discover pending HITL work:
   - Main checkout default (smart local-first): `ace-hitl list`
   - Explicit scope controls: `ace-hitl list --scope current` and `ace-hitl list --scope all`
5. Polling is default: requesting agent waits on its own HITL id (`ace-hitl wait <hitl-id>`), not global queues.
6. Resume dispatch is fallback: if waiter is no longer active, run:

   ```bash
   ace-hitl update <hitl-id> --answer "<decision>" --resume
   ```

7. On retry/resume, read the answer from the HITL event and continue normal fail/retry mechanics. Do not introduce gate phases, assignment-level paused state, or extra resume commands in `ace-assign`.

### 5. Write Report (Only After Real Execution)

After executing the step (or failing it with concrete evidence), write a brief report summarizing what was accomplished. The report is the local record: state what was actually run and link or paste the actual test/review evidence for the exact head.

**Re-read state before every finish.** In forked assignment subtrees, queued child steps can auto-advance between status checks, and a report submitted against a stale view can land on the wrong step number. Immediately before every `ace-assign finish --message` (and every `ace-assign fail`), re-run `ace-assign status --assignment "$ASSIGNMENT_TARGET"` and confirm the step you are reporting on is still the active step. If the active step moved, re-target or re-plan the report instead of submitting it against the old step.

```bash
# Record decisions, changed paths, revision, checks and external IDs needed for recovery.
# Write report content to a temp file
cat > /tmp/step-report.md << 'EOF'
## Summary

Completed the setup step successfully:

- Installed all dependencies via npm install
- Configured PostgreSQL database connection
- Verified installation with health check (command + observed output)

All setup prerequisites are now satisfied.
EOF

# Re-check active state immediately before submitting the report
ace-assign status --assignment "$ASSIGNMENT_TARGET"

# Submit report to advance the queue
ace-assign finish --message /tmp/step-report.md --assignment "$ASSIGNMENT_TARGET"
```

Prohibited:

- Advancing a step that was not executed or whose result has no recorded evidence.
- Treating a written report, exit 0, or prose as proof when the required tests or review were not run.
- Reporting an uncertain external effect as complete; reconcile the original effect first.

### 6. Verify State Transition (Required)

After each `ace-assign finish --message` or `ace-assign fail`, verify queue state:

```bash
POST_STATUS=$(ace-assign status --assignment "$ASSIGNMENT_TARGET" 2>&1)
echo "$POST_STATUS"
```

Required checks:

- If report succeeded: active step advanced consistently with work performed
- If fail succeeded: assignment is stalled or moved according to retry/add logic
- If output mismatches expected transition: stop and ask user before continuing

### 7. Handle Failures

If a step cannot be completed:

```bash
# Mark step as failed with reason
ace-assign fail --message "Tests failed: test_greet, test_shout" --assignment "$ASSIGNMENT_TARGET"
```

Then decide on next action:

#### Option A: Retry the Failed Step

```bash
ace-assign retry <step-number> --assignment "$ASSIGNMENT_TARGET"
```

Creates a new step linked to the original. Original remains visible as failed.

#### Option B: Add a Fix Step

```bash
ace-assign add "fix-issue" --instructions "Fix the failing tests and verify" --assignment "$ASSIGNMENT_TARGET"
```

New step is inserted after the current active step.

When the failure evidence is E2E-specific (`ace-test-e2e`, scenario IDs, or `.ace-local/test-e2e/` artifacts), prefer:

```bash
ace-assign add "fix-e2e" --instructions "Use /as-e2e-fix for the failing package and scenario IDs from the recorded evidence. If analysis is missing, let /as-e2e-fix generate it via wfi://e2e/analyze-failures before applying fixes. Re-run the targeted failing scenarios before completing this step." --assignment "$ASSIGNMENT_TARGET"
```

#### Option C: Ask the User

If uncertain, ask the user whether to retry, add a fix step, or abort.

### 8. Repeat

Check status again:

- If there is a next step, continue the loop from step 1
- If all steps are `done`, proceed to Completion
- If assignment has failed steps and no fix is planned, report to user

### 9. Pre-Exit Verification (Required)

Before ending the drive session with a final user-facing response, re-run:

```bash
FINAL_STATUS=$(ace-assign status --assignment "$ASSIGNMENT_TARGET" --format json)
echo "$FINAL_STATUS"
```

Required checks:

- If any steps remain `pending` or `active` and no explicit blocker was recorded, resume the loop instead of stopping.
- If the assignment is `paused`, `active_steps` is empty, and `next_step` is present, run:

  ```bash
  ace-assign start --assignment "$ASSIGNMENT_TARGET"
  ```

  then continue the loop.

- Only produce a final completion response when the assignment is actually complete or when this workflow has already reached a documented blocker/failure stop condition.

## Completion

When `ace-assign status` shows all steps as `done`:

```bash
ace-assign status --assignment "$ASSIGNMENT_TARGET"
```

Example output:

```
Assignment: work-on-task-123 (8or5kx)

Step  Status    Name
010    done      onboard
020    done      work-on-task
030    done      finalize

All steps complete!
```

Summarize the assignment results to the user:

- What was accomplished
- Any artifacts created (PRs, commits, etc.)
- Next steps or follow-up actions

If completion requires explicit user action/decision, create an approval HITL event:

```bash
ace-hitl create "Review completed assignment results" --kind approval --question "Please confirm next action for <assignment-id>." --assignment <assignment-id> --step completion --step-name assignment-complete --resume "/as-assign-drive <assignment-id>"
```

## Skill Invocation Pattern

When executing a step with a `skill:` field:

1. **Read step instructions** - Understand context and parameters
2. **Extract parameters** - Get task IDs, PR numbers from instructions
3. **Invoke skill** - Run the referenced skill command
4. **Follow skill workflow** - Complete the skill's process
5. **Report completion** - Use `ace-assign finish --message` with results

### Common Skill References

| Skill | Invocation | Purpose |
|-------|-----------|---------|
| `onboard` | `/as-onboard` | Load project context |
| `ace:task-work` | `/as-task-work <taskref>` | Implement task changes |
| `ace:git-pr-create` | `/as-git-pr-create` | Create pull request |
| `ace:review-pr` | `/as-review-pr [pr#]` | Review code changes |
| `ace:git-commit` | `/as-git-commit` | Generate commit message |
| `ace:git-pr-update` | `/as-git-pr-update` | Update PR description |

## Error Handling

| Scenario | Action |
|----------|--------|
| No active assignment | Create an assignment first via `/as-assign-create` |
| All steps done | Report completion to user |
| Assignment paused with pending work | Run `ace-assign start --assignment "$ASSIGNMENT_TARGET"` and continue driving |
| Step fails | Attempt first, then use `fail` with command/error evidence; decide retry/add/ask |
| Skill not found | Execute instructions directly without skill |
| Unclear instructions | Ask user for clarification |
| Provider/tool unavailable | For fork steps: see Provider-Unavailability Recovery. For inline steps: retry with an alternate model, then fail with evidence |

## Assignment State Reference

### Step Status Values

| Status | Meaning | Next Action |
|--------|---------|-------------|
| `pending` | Step not started | Cannot execute (wait for queue) |
| `active` | Step is active | Execute this step |
| `done` | Step completed | Move to next step |
| `failed` | Step failed | Decide: retry, add fix, or abort |

### Assignment Directory Structure

```
.ace-local/assign/
├── .latest → abc123/             # Auto-updated on any activity
├── .current → def456/            # Explicit user selection (optional)
├── abc123/
│   ├── assignment.yaml           # Assignment metadata
│   ├── steps/                   # Step files (.st.md extension)
│   │   ├── 010-init.st.md       # done
│   │   ├── 020-implement.st.md  # active
│   │   └── 030-test.st.md       # pending
│   └── reports/                  # Report files (.r.md extension)
│       ├── 010-init.r.md        # completed report
│       └── 020-implement.r.md   # active-step report
└── def456/
    ├── assignment.yaml
    ├── steps/
    └── reports/
```

Each step has:

- **Step file** (`steps/NNN-name.st.md`) - Contains step instructions and status
- **Report file** (`reports/NNN-name.r.md`) - Contains completion report (created when step is done)

## Numbering Convention

| Pattern | Purpose | Example |
|---------|---------|---------|
| `010`, `020`, `030` | Main tasks (10-step gaps) | `010-init.st.md` |
| `010.01`, `010.02` | Subtasks | `010.01-setup.st.md` |
| `041`, `042` | Injected after existing | `041-fix.st.md` |

## Exit Codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | General error |
| 2 | No active assignment |
| 3 | File not found (report file) |
| 4 | Invalid step reference |

## Success Criteria

- All steps processed (done or failed)
- Reports written for all completed steps
- Failed steps have clear failure reasons
- No planned step is auto-completed via skip-by-assumption behavior
- User informed of assignment completion state
- Artifacts and next steps clearly communicated

## Example Assignment Flow

```bash
# 0. Pin assignment for this loop
$ ASSIGNMENT_TARGET=8or5kx

# 1. Check status
$ ace-assign status --assignment "$ASSIGNMENT_TARGET"
Next: 010 onboard

# 2. Start the next pending step
$ ace-assign start --assignment "$ASSIGNMENT_TARGET"
[Step 010 becomes active]

# 3. Execute step (has skill: onboard)
$ /as-onboard
[Onboarding workflow runs...]

# 4. Write report
$ ace-assign finish --message onboard-complete.md --assignment "$ASSIGNMENT_TARGET"
[Step 010 marked done]

# 5. Check status again
$ ace-assign status --assignment "$ASSIGNMENT_TARGET"
Next: 020 work-on-task

# 6. Start and execute next step (has skill: as-task-work)
$ ace-assign start --assignment "$ASSIGNMENT_TARGET"
$ /as-task-work 148
[Task workflow runs...]

# 7. Report and continue...
$ ace-assign finish --message task-done.md --assignment "$ASSIGNMENT_TARGET"

# 8. Eventually...
$ ace-assign status --assignment "$ASSIGNMENT_TARGET"
All steps complete!
```
