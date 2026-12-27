---
doc-type: user
purpose: CLI reference for ace-task commands and options
ace-docs:
  last-updated: '2026-10-17'
  last-checked: '2026-10-17'
---

# ace-task CLI Reference

Complete command reference for `ace-task`.

## Installation

```bash
gem install ace-task
```

## Global Options

All commands support these flags:

| Flag | Description |
|------|-------------|
| `-q`, `--quiet` | Suppress non-essential output |
| `-v`, `--verbose` | Show verbose output |
| `-d`, `--debug` | Show debug output |
| `--help` | Show help for any command |

## Commands

## Git-ignored task folders

`ace-task` is a universal task tool; it does not know which folders a lab or a
role reserves. A folder such as `.ace-tasks/_overseer/` is prepared by its owner
and listed in `.gitignore`, and `ace-task` handles it like any other existing
special folder. When behavior has to differ for a path that is not committed,
the decision comes from Git's own ignore rules for that path — never from the
folder name.

```bash
ace-task create "Private item" --in _overseer   # folder must already exist
ace-task list --in _overseer
ace-task show q7w
ace-task update q7w --set status=done
ace-task update q7w --move-to next
```

- A custom `--in` destination must already exist under the configured task
  root; the lab (or the role that owns the folder) prepares it.
- The default `ace-task list` is the ordinary root view. `--in FOLDER` narrows
  the list to an existing special folder; `_maybe`, `_archive`, and other
  special folders stay hidden unless their folder or `--in all` is used.
- `show`, `update`, subtasks, dependencies, `status`, and `plan` work for
  ignored tasks like any other task; Git tracking does not change the task
  model.
- `--gc`/`--git-commit` is rejected when the task path is Git-ignored — the
  task folder, its children, its spec file, or a destination a relocation would
  create — on create, subtask creation, and update/move, because Git would not
  stage that path. A rejected create rolls back the created task; a rejected
  move/update leaves the task unchanged. The pre-write check resolves the
  operation's real paths: the generated ID and title-derived slugs (or the next
  subtask character) plus the actual placement folder (including the archive
  partition) for create, and the renamed spec files every moving family member
  receives for a reparent. That also makes `--dry-run` predict the same
  rejection. For create and subtask creation the post-creation check stays
  authoritative for ID-collision retries and concurrent changes (it then rolls
  back and fails the real command); a reparent preview is resolved immediately
  before the move and is not revalidated against a concurrent change to the
  destination family.
- Completing a Git-ignored task (or the last subtask of an ignored family) does
  not trigger automatic archiving (including into an ignored archive
  destination), and `ace-task doctor` neither reports the missing archive nor
  moves such a task with `--auto-fix`. The owner of the
  folder decides when obsolete history is deleted.
- The delegation tools (`ace-git-worktree`, `ace-assign`) are role- and
  folder-name agnostic: they do not reject management tasks and do not inspect
  `.gitignore`. The caller decides which tasks it delegates; a missing task in a
  requested worktree is reported by the executor.
- `next`, `maybe`, `anytime`, `archive`, and existing custom folders keep their
  special-folder meaning for `--in`.

## Linked Issues

Local tasks work without a forge configuration, binary, credentials, or network.
When a task is linked, its frontmatter stores one exact named-server issue
identity. Task status drives the linked issue's open or closed state.

Create a linked task with `--issue NUMBER_OR_URL`. Select a named server with
`--server NAME`, use `--default-server`, or let ACE match the configured Git
remote. A URL must match exactly one configured server and cannot contradict
an explicit selection. Existing links always replay against their stored
server identity, even if the configured default changes.

Example task frontmatter pattern:

```yaml
remote_issue:
  server_name: forgejo-lab
  provider: forgejo
  repository_url: https://forge.example.com/owner/repo
  number: 276
  url: https://forge.example.com/owner/repo/issues/276
issue_sync_pending: true
```

`issue_sync_pending` appears when a linked change or clear has not completed.
For a failed clear, `issue_sync_operation: clear` records the operation so
`issue-sync --pending` resumes cleanup. When a reparent changed the task ID
before synchronization, `issue_sync_previous_id` records the outgoing ID the
remote marker still names; replay proves ownership against both IDs and clears
the field after reconciliation. The exact `remote_issue` identity remains
available for replay.

### ace-task create TITLE

Create a new task with a B36TS-based ID.

The task title can be provided as the positional `TITLE` argument or with
`--title TITLE`. Provide only one title form.

If the generated task ID collides with an existing persisted task, `ace-task create`
automatically retries with a new ID. If it cannot obtain a unique ID within the retry
budget, the command fails cleanly without leaving behind a partial task artifact.

| Option | Alias | Description |
|--------|-------|-------------|
| `--title` | | Task title (alternative to positional `TITLE`) |
| `--priority` | `-p` | Priority: critical, high, medium, low |
| `--tags` | `-T` | Tags (comma-separated) |
| `--status` | `-s` | Initial status: draft, pending, blocked, ... |
| `--estimate` | `-e` | Effort estimate (e.g. TBD, 2h, 1d) |
| `--issue` | | Issue number or URL to link |
| `--server` | | Named forge server for the issue |
| `--default-server` | | Select the configured default forge server |
| `--child-of` | | Parent task reference (creates subtask) |
| `--in` | `-i` | Top-level target: next, maybe, anytime, archive, or an existing custom folder |
| `--dry-run` | `-n` | Preview without writing |
| `--gc` | | Auto-commit changes |

```bash
ace-task create "Fix login bug"
ace-task create --title "Fix login bug"
ace-task create "Fix auth" --priority high --tags auth,security
ace-task create "Setup DB" --child-of q7w
ace-task create "Quick task" --in maybe
ace-task create "Private task" --in _overseer
ace-task create "Ready for later" --in anytime
ace-task create "Draft spec" --status draft --estimate TBD
ace-task create "Track issue" --issue 276 --default-server
ace-task create "Preview only" --dry-run
```

For top-level tasks, `--in FOLDER` reports success only after exactly one
complete task has been placed in the requested folder. If validation or
placement fails, the command returns an actionable error and removes the
incomplete task artifacts. Fix the destination and retry `create`; the failed
attempt leaves nothing behind. With `--child-of`, the child remains in its
parent task and `--in` retains its existing ignored behavior.
Built-in destinations are `next`, `maybe`, `anytime`, and `archive`; a custom
destination must already exist under the configured task root using the
special-folder prefix (for example, `--in backlog` targets `_backlog/`).
`--gc` is rejected when the target path is Git-ignored, because Git would not
stage it.

Concurrent child creation and reparenting into the same parent serialize ID
allocation and spec publication. Path aliases share that exclusion. An interrupted
writer's existing child directory keeps its allocated slot; it is not overwritten.
`--move-as-child-of self` refuses a task that already has children.

### ace-task show REF

Display task details by reference (full ID, short ref, or suffix).

| Option | Description |
|--------|-------------|
| `--path` | Print file path only |
| `--require-unique` | Fail on an ambiguous task, parent or child reference or a conflicting spec ID. Use with `--path` in automation. |
| `--content` | Print raw markdown content |
| `--tree` | Show parent + subtask tree view |

```bash
ace-task show q7w
ace-task show q7w --tree
ace-task show q7w --content
ace-task show q7w --path
```

### ace-task list

List tasks with optional filtering by status, tags, or folder.

**Status legend:** `◇ draft` `○ pending` `▶ in-progress` `✓ done` `✗ blocked` `– skipped` `— cancelled`

**Priority:** `▲ critical` `▲ high` `▼ low` -- Subtasks: `›N`

| Option | Alias | Description |
|--------|-------|-------------|
| `--status` | `-s` | Filter by status (pending, in-progress, done, blocked) |
| `--tags` | `-T` | Filter by tags (comma-separated, any match) |
| `--in` | `-i` | Folder: next (default root view), all, maybe, archive, or an existing special folder |
| `--root` | `-r` | Override root path (subpath within tasks root) |
| `--filter` | `-f` | Generic filter: key:value (repeatable, supports key:a\|b and key:!value) |
| `--sort` | `-S` | Sort: smart (default), id, priority, created |

```bash
ace-task list
ace-task list --status pending
ace-task list --in all
ace-task list --in maybe
ace-task list --in _overseer
ace-task list --tags ux,design
ace-task list --sort priority
ace-task list --filter status:pending --filter tags:ux|design
```

### ace-task update REF

Update task metadata, move to folders, or reparent tasks.

| Option | Alias | Description |
|--------|-------|-------------|
| `--set` | | Set field: key=value (repeatable) |
| `--add` | | Add to array field: key=value (repeatable) |
| `--remove` | | Remove from array field: key=value (repeatable) |
| `--move-to` | `-m` | Move to folder: archive, maybe, anytime, next, or an existing custom folder |
| `--move-as-child-of` | | Reparent: \<ref\>, 'none' (promote), 'self' (orchestrator) |
| `--position` | `-p` | Set position: first, last, after:\<ref\>, before:\<ref\> |
| `--gc` | | Auto-commit changes |

```bash
ace-task update q7w --set status=done
ace-task update q7w --set status=done,priority=high
ace-task update q7w --add tags=shipped --remove tags=pending-review
ace-task update q7w --set status=done --move-to archive
ace-task update q7w --move-as-child-of abc
ace-task update q7w --move-as-child-of none       # Promote to standalone
ace-task update q7w --position first
ace-task update q7w --position after:abc
ace-task update q7w --move-to _review             # Move to a custom folder
```

### ace-task status

Show task status overview with up-next tasks, summary stats, and recently completed.

| Option | Description |
|--------|-------------|
| `--up-next-limit` | Max up-next tasks to show |
| `--recently-done-limit` | Max recently-done tasks to show |

```bash
ace-task status
ace-task status --up-next-limit 5
ace-task status --recently-done-limit 3
```

### ace-task plan REF

Resolve or generate a task implementation plan. Reuses fresh cached plans when available.

| Option | Description |
|--------|-------------|
| `--preview` | Explain mapped selection without executing section commands, generating a plan or updating the cache |
| `--context` | Render the selected project packet for local planning, including trusted map commands |
| `--refresh` | Force plan regeneration |
| `--content` | Print full plan content instead of path |
| `--model` | Provider:model override for plan generation |
| `--timeout` | LLM request timeout in seconds for plan generation |

```bash
ace-task plan q7w
ace-task plan q7w --refresh
ace-task plan q7w --content
ace-task plan q7w --timeout 30
ace-task plan q7w --model gemini:flash-latest
```

Under `llm.policy.planning: inline`, every mode below is refused, including preview and context. Use the authorized packet or [project context map](../../ace-bundle/docs/usage.md#project-context-map) in the same session and verify required files separately.

When project policy permits this command, read the task separately and run `ace-task plan q7w --preview` followed by `ace-task plan q7w --context` as needed. Both options stand alone. Neither calls a model nor expands the task's own bundle. Inspect explicit presets, files and commands separately. The lead chooses inline or delegated planning subject to project rules.

With `.ace/bundle/context.yml`, a task starts with the map's core and navigation. All fields below are optional. Use concrete project-relative paths, including proposed changes. Paths guide selection without loading those files directly. Modules and views use the same names as `ace-bundle`. Required files must exist inside the project.

```yaml
plan_context:
  paths: [web/src/example.ts]
  modules: [web]
  view: architecture
  required: [docs/api.md]
```

A delegated plan receives the task with its explicit bundle plus the mapped packet. Use `bundle.presets: [project]` only for deliberate platform-wide context. With no map, the original project preset remains the default and declaring `plan_context` is an error. Check each task during preparation, including previously approved pending tasks, before expanding old presets. Mapped planning rejects a mismatch between the task project root and the enclosing repository root before running commands. Existing task files are never rewritten automatically.

Mapped cache checks cover the spec, map, selected file contents and selection preview. Command output and exploratory reads are not replayed for freshness. Use `--refresh` if they change.

By default, `ace-task plan` uses `role:planner`. Override with `--model` when you need a specific provider/model.

**Model policy refusal.** When the project declares `llm.policy.planning: inline`
in `.ace/llm/config.yml` (see [ace-llm](../../ace-llm)), the command refuses
with exit 1 before the task is resolved, before the plan cache is read and
before any model is selected — no planner subprocess, no provider request:

```
ace-task plan refused: <project>/.ace/llm/config.yml declares llm.policy.planning: inline —
same-agent planning; no external planner, no ace-task plan, no model call. ...
```

Agents then plan inline in their own session (the shipped `task/work` and
coworker role workflows say so) and read the approved plan the task names.

For automation, prefer `ace-task plan <ref>` (path output) and read the plan file directly.
For E2E validation, path mode is the recommended contract because it verifies
real plan artifact creation without depending on inline LLM output rendering.
Use `--content` only when inline output is needed. If `--content` appears stalled for ~3 minutes, cancel and rerun path mode.

### ace-task issue-link REF

Link one existing task to an authoritative issue or clear its current link.
Explicit linking checks that the issue is reachable and not owned by another
ACE task before changing local metadata. Repeating the same link succeeds;
replacing it requires a successful clear first. Clear removes ACE tracking
content and label without changing the issue state. If cleanup fails, the link
and pending flag remain for recovery.

```bash
ace-task issue-link q7w --issue 42 --server forgejo-lab
# Linked 8pp.t.q7w to https://forge.example.com/owner/repo/issues/42
ace-task issue-link q7w --clear
# Cleared issue link for 8pp.t.q7w
```

### ace-task issue-sync REF|--all|--pending

Synchronize the stored exact issue identity. `--all` and `--pending` cannot
combine with each other or a reference. Bulk sync continues independent tasks;
any failure or unresolved pending result returns nonzero with per-task identity
and error. An empty pending set succeeds with zero counts.

| Option | Description |
|--------|-------------|
| `--all` | Sync every linked task |
| `--pending` | Replay tasks with deferred synchronization |

```bash
ace-task issue-sync q7w
# Issue sync: synced 1, failed 0, pending 0, skipped 0
ace-task issue-sync --pending
# Issue sync: synced 0, failed 0, pending 0, skipped 0
```

If sync reports a changed server identity, restore the original server
configuration or explicitly clear the link after remote cleanup succeeds.
ACE never switches to the new default as a fallback.

### ace-task doctor

Run health checks on tasks. Validates frontmatter, file structure, and scope/status consistency.

Duplicate persisted task IDs are reported as errors, including subtask collisions.
`ace-task doctor --check frontmatter` also fails when duplicate IDs are present in
task frontmatter.

| Option | Alias | Description |
|--------|-------|-------------|
| `--auto-fix` | `-f` | Auto-fix safe issues |
| `--auto-fix-with-agent` | | Auto-fix then launch agent for remaining |
| `--model` | | Provider:model for agent session |
| `--check` | | Run specific check: frontmatter, structure, scope |
| `--dry-run` | `-n` | Preview fixes without applying |
| `--json` | | Output in JSON format |
| `--errors-only` | | Show only errors, not warnings |
| `--no-color` | | Disable colored output |

```bash
ace-task doctor
ace-task doctor --auto-fix
ace-task doctor --auto-fix --dry-run
ace-task doctor --auto-fix-with-agent
ace-task doctor --check frontmatter
ace-task doctor --json
```

## Common Commands

Quick reference for everyday use:

| Command | What it does |
|---------|-------------|
| `ace-task create "..."` | Create a new task |
| `ace-task show <ref> --tree` | View task with subtask tree |
| `ace-task list --status pending` | Filter tasks by status |
| `ace-task update <ref> --set status=done` | Mark a task done |
| `ace-task update <ref> --move-to archive` | Archive a completed task |
| `ace-task status` | Dashboard: up-next + recent completions |
| `ace-task plan <ref>` | Generate implementation plan |
| `ace-task doctor` | Run health checks |

## Runtime Help

```bash
ace-task --help
ace-task <command> --help
```
