---
doc-type: user
title: ace-assign Usage Guide
purpose: Command reference for local assignment plans, hierarchy, and fork execution.
ace-docs:
  last-updated: 2026-10-17
  last-checked: 2026-10-17
---

# ace-assign Usage Guide

> **State owner:** `.ace-local/assign/` -- assignment plans and step state owned
> by `ace-assign`. There is no second queue; steps are never copied into the
> private overseer list or coworker configuration. See
> [docs/lab-flow.md](../../docs/lab-flow.md).

## Testing contract

- `bin/ace-test ace-assign` - default deterministic package loop (`test/fast`)
- `bin/ace-test ace-assign feat` - deterministic feature/contract coverage
- `bin/ace-test ace-assign all` - full package deterministic coverage
- `bin/ace-test-e2e ace-assign` - scenario workflows under `test/e2e`

## Core lifecycle

An assignment is a numbered plan stored under `.ace-local/assign/`. Step state
moves `pending` → `in_progress` → `done` or `failed`. Commands without
`--assignment` act on the selected (active) assignment.

```bash
ace-assign create --task abc123 --preset work-on-task
ace-assign list
ace-assign status
ace-assign step
ace-assign start
ace-assign finish --message report.md
```

`finish` accepts report content as a string, a file path, or stdin. Without
report content it fails instead of completing the step silently.

## Hierarchical steps

Steps are numbered `010`, `020`, `100`, and children use dots:
`010.01`, `010.01.01`.

- A parent completes only when all of its children are done.
- Traversal prioritizes pending children before siblings.
- Inserting siblings in an occupied range renumbers the following steps.
- `--child` inserts a step as a child of `--after`.

## Commands

### `ace-assign create`

Create an assignment from a preset or a YAML definition.

| Option | Purpose |
|--------|---------|
| `--yaml` | Path to a job YAML file |
| `--task`, `-t` | Task reference(s); repeatable and comma-separated |
| `--preset`, `-p` | Assignment preset name (task mode only) |
| `--quiet`, `--debug` | Output control |

```bash
ace-assign create --yaml job.yaml
ace-assign create --task t.xyz
ace-assign create --task t.100,t.101 --preset work-on-task
```

When `--task` refs expand through the `work-on-task` preset, terminal tasks are
filtered before the assignment's own step expansion:

- Terminal refs (`done`, `skipped`, `cancelled`) are skipped before queue expansion.
- Mixed sets continue with remaining non-terminal refs and report skipped terminal refs.
- All requested tasks are already terminal (done/skipped/cancelled): <refs>

The last case creates no assignment and returns that message instead.

`ace-assign` is role- and folder-name-agnostic: it delegates any non-terminal
task the caller names. The caller decides which tasks are appropriate; the
assignment tool does not classify management tasks or inspect `.gitignore`.

### `ace-assign status`

Show plan progress.

| Option | Purpose |
|--------|---------|
| `--mode` | Text mode: `compact` (default), `progress`, `full` |
| `--format` | `table` (default) or `json` |
| `--flat` | Flat list (full mode only) |
| `--assignment` | Show one assignment ID |
| `--all`, `-a` | Include completed assignments |

### `ace-assign step [STEP]`

Show instructions for the active, next, or explicit step.

### `ace-assign start [STEP]`

Start the next workable pending step, or an explicit step number.

Use `ace-assign start 020 --assignment abc123` to start an exact step in a
selected assignment. Scoped targets (`abc123@010`) still reject steps outside
that subtree.

### `ace-assign finish [STEP] --message VALUE`

Complete the active step with report content.

```bash
ace-assign finish --message "done"
ace-assign finish --message report.md
cat report.md | ace-assign finish
```

### `ace-assign fail --message TEXT`

Mark the current step failed. The error message is required.

### `ace-assign add`

Add step(s) to the plan dynamically.

| Option | Purpose |
|--------|---------|
| `--yaml` | YAML file with a top-level `steps:` array |
| `--step` | Preset step name(s), comma-separated |
| `--task` | Task reference expanded from a preset child template |
| `--preset` | Preset name (required only for `--step`/`--task`) |
| `--after`, `-a` | Insert after this step number (e.g. `010`) |
| `--child`, `-c` | Insert as a child of `--after` |
| `--assignment` | Target a specific assignment |

```bash
ace-assign add --task t.xyz
ace-assign add --step update-docs --after 020
ace-assign add --step review-pr --after 100 --child
ace-assign add --yaml add-task.yml --after 010 --child
```

### `ace-assign retry STEP_REF`

Retry a failed step by creating a new linked step (a pending sibling linked by
`added_by: retry_of:NNN`; the failed original is preserved). If that attempt
also fails, retry its number. Each failed step can have only one direct retry.
The final report resolves the whole chain only when every link matches its
parent scope, name, instructions and chronological order.

```bash
ace-assign retry 040
```

### `ace-assign fork-run`

Prepare fork execution for an entire subtree.

| Option | Purpose |
|--------|---------|
| `--root` | Fork subtree root step number (e.g. `010.01`) |
| `--provider` | LLM provider:model override |
| `--cli-args` | Extra CLI args for the provider process |
| `--timeout` | Execution timeout in seconds |
| `--launch-mode` | `auto`, `headless`, `tmux`, or `herdr` |
| `--callback` | Capture the origin pane and receive a final callback there |

```bash
ace-assign fork-run --root 010.01
ace-assign fork-run --root 010.01 --provider codex:gpt-5 --timeout 900
```

**Model policy refusal.** Under a declared project model policy
(`llm.policy` in `.ace/llm/config.yml`; see [ace-llm](../../ace-llm))
`fork-run` refuses with exit 1 before any session starts and before the
subtree is marked active: a provider (step `fork.provider`, `--provider`,
`execution.provider` or the default) that is not the policy model, an enabled
fallback, and — under `planning: inline` — a subtree containing a planner step
(`as-task-plan`, `wfi://task/plan`, a `plan-task` step):

```
ace-assign fork-run refused: model policy <project>/.ace/llm/config.yml (llm.policy): declares llm.policy.planning: inline — same-agent planning; no external planner, no planner subprocess. Forked subtree 010 contains planner step(s) 010.01 plan-task. Plan inline in the driving session.
```

The same refusal guards `ForkSessionLauncher` for every launch mode.

### `ace-assign list`

List assignments. `--all` includes completed ones, `--task` filters by task
ref, `--tree` shows the hierarchy, `--format json` exports.

### `ace-assign select [ID]`

Select the active assignment. `--clear` reverts to `.latest`.

## Workflow patterns

### Scoped subtree execution

If several assignments are open, scope every command to the exact assignment
(and optionally a subtree):

```bash
ace-assign status --assignment abc123
ace-assign finish 020 --message report.md --assignment abc123
```

### Resume an assignment

Confirm the original assignment and worktree. Pin the ID including any scope, either explicitly or via `ACE_ASSIGN_DEFAULT_TARGET`. Both reads below reject implicit latest selection.

```bash
ace-assign status --assignment "$ASSIGNMENT_TARGET" --mode resume
ace-assign status --assignment "$ASSIGNMENT_TARGET" --mode resume --format json
ace-assign step 010 --report --assignment "$ASSIGNMENT_TARGET"
```

The summary shows progress, what to inspect first, active or upcoming work, unresolved failures, interruptions and the latest completed step. Scoped reads omit the parent task. Load `wfi://assign/drive-forks` when indicated. The summary leaves instructions and report bodies out of the response. It never expands task context or runs project commands.

If the action is `blocked_by_assignment_recovery`, stop and notify the assignment owner. Even active work must wait. Recheck the same scope after recovery. For failed steps without a report, read the reason with `ace-assign status --mode full --assignment "$ASSIGNMENT_TARGET"`.

Use the explicit step number to read the validated report body without frontmatter, even during an interrupted finish. A missing report, invalid attempt or step outside the selected scope fails the read. The queue stays unchanged.

Check ownership, revision, test receipts and remote outcomes before continuing. A valid report alone cannot prove that a PR still exists or checks still apply. Resolve uncertainty before repeating an action. For authorized task work, confirm the step's task. Under `llm.policy.planning: inline`, keep planning in the same session and use the authorized packet or `ace-bundle --preview` for mapped inputs. Check required files separately. Only when planning commands are allowed, use `ace-task plan REF --preview` to identify missing required context. Preserve explicit bundles and protected access boundaries.

### Recover an interrupted finish

Use the original assignment ID and exact step number. Check worker ownership,
the step, its report and any linked attempts. Verify the last effect at its
source, such as a remote object and revision. A timeout, report or stale PID
alone cannot tell you whether an external action succeeded. If another worker
may be running or the outcome is uncertain, stop before taking over. A live
fork supervisor also blocks recovery until its session ends.

- A report is published before its step becomes done. If interrupted between
  writes, status identifies the unfinished step and withholds new instructions.
  After verification, repeat only the local completion with the original report
  body, for example `ace-assign finish 020 --assignment abc123 --message report.md`.
  Use the original message or body file without generated YAML. The command
  checks the exact attempt and preserves the report. Never repeat the external
  action to reconstruct a lost reply.
- If the step is done and its parent still awaits automatic completion, repeat
  that same child finish. Only ancestors whose children are resolved can close.
  A second identical finish leaves completed records unchanged.
- Missing, unreadable or mismatched evidence stops the scan. Inspect the
  original files and recover trustworthy evidence before proceeding. A new
  assignment or a retry would conceal the ambiguity. A damaged assignment stays
  visible as stalled with unknown progress and a `read_error` in list JSON.
  Healthy assignments remain accessible. Programmatic `scan_captured` callers
  must supply the matching step and report bytes from the same assignment.
  Captured reads perform the same checks without reopening the queue files.
- Older completed pairs have neither digest. The scanner checks their
  number, name and completion times. The old writer could stamp the step one
  second after its report. Renumbering binds a verified pair to the original
  report bytes before moving it. If older moves already lost the publication
  number and the pair cannot be verified, inspect the original records.
- A completed queue can contain failures. In `status --format json`, check
  `interrupted_steps` and `unresolved_failures` alongside the assignment state.
  A successful linked retry clears the unresolved failure and preserves the
  failed attempt. Verify the actual result separately. If a retry already
  exists, inspect it instead of creating a second attempt for the same failure.

A terminal assignment with unresolved failures reports `failed` and remains
visible in `list`. An interrupted finish reports `stalled` until its evidence
has been verified. A duplicate retry target or missing failed predecessor
blocks the scan. A retry runs in the original failed step's position, after earlier prerequisites.
Once a failed step has a pending linked retry
and every other pending step sorts strictly after the first pending linked
retry in step-sequence order (canonical `StepSorter` order), the assignment
is recovery-eligible (`status --format json` exposes `assignment.recovery`)
and the overseer may re-enter it as an explicit managed recovery on the SAME
assignment — downstream steps (e.g. a publish-approval gate) gated behind the
retried work do not defeat eligibility, while pending work that is not a
linked retry sorting at or before the retry point still does. When all steps are
terminal and every failed step has a verified retry chain, the aggregate reports `completed`
again (recovered success — the failed rows stay `failed` for history) and
`status --format json` steps carry `added_by` for linkage verification. Under
`--scope`, `state` and `recovery` reflect the scoped subtree, matching the
endpoint's scoped semantics.

### Multi-assignment management

Use `ace-assign list --all` and `ace-assign select` to switch between open
plans. Each plan keeps its own history.

## Exit codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | General error (invalid step reference, rejected report, unhandled error) |
| 2 | Assignment error (no active/known assignment) |
| 3 | Configuration not found |
| 4 | Step not found |
| 5 | Lifecycle conflict or busy maintenance exclusion (conflicting identity or busy/expired maintenance; the operation is refused, not retried in a loop) |
| 130 | Interrupted (SIGINT) |

## Planned waves

> **L3 status:** `ace-coworker` starts from `.ace-local/coworker/`, drives
> the assignment through this gem's CLI, records results in the task folder,
> and reports through `ace-hitl`. Resume after interruption is the remaining
> L3 leaf.
>
> **Planned (L5.5):** role rules, independent review rounds, and forge
> delivery workflow -- not available yet.

The old protected/attempt-evidence and installation paths are removed from the
local flow. No journal, admission service, or second queue is required to
create, read, or drive an assignment.


### Reading assignments from another project in Ruby

Use the installed owner's explicit-root inventory when observing a worktree:

```ruby
Ace::Assign::Molecules::AssignmentDiscoverer
  .for_project(project_root: worktree_path)
  .find_all(include_completed: true)
```

The call resolves that directory's configuration cascade without changing cwd or
`Ace::Assign.config`. Relative `cache_dir` and `CACHE_BASE` values resolve against
the supplied root; absolute values remain absolute. An explicit root takes
precedence over `PROJECT_ROOT_PATH`. CLI commands retain their existing cwd-based
cache resolution, including relative `CACHE_BASE`. The API reads current owner
records on every invocation; it creates no observation cache.
