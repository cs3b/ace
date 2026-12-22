# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Check the configured protected issuer endpoint for worker handoff, including the fixed systemd socket for NoNewPrivileges launchers.
- Project model policy on every executor launch and resumption path (`CoworkerLauncher`: first launch, dead-executor resume, terminal replacement, reuse of a live receipt and resume prompting; worker, reviewer, integrator, bootstrap and nested roles). The target worktree's own versioned `llm` configuration must be exactly the declared policy — `llm.policy` present with inline planning, every role a single policy-model candidate, only the policy provider active, no fallback — and the resolved launch model must be the policy model (`SessionEnvironment#with_environment` hands the model to a `verify` hook before any credential directory or environment exists; development launches start with explicit policy-model arguments). A checkout that predates the policy is refused, never grandfathered; the refusal precedes any credential, environment, agent start or prompt. Requires ace-llm 0.43.0 or later at release.

### Fixed

- Mount the frozen operational bundle for isolated executors while keeping development bundles independent. Initialize fresh worker checkouts with the public bot identity.
- Preserve the protected manager command line when publishing the Pi foreground name after Herdr registration. Worker delegation and report cleanup retain their exact launcher checks.
- The isolated manager relay forwards bounded Eyes digests and supports exact receipt lookup and settlement while preserving its target checks.
- Require the protected Forgejo issuer for installed worker handoff. Bind issuance to the active manager commission and refuse legacy administrator profiles.
- Managed worker handoff requires an ACE Lab runtime with explicit Forgejo deletion evidence. Incompatible providers cannot issue or retire workers, and legacy unverified cleanup cannot release a role.
- Run the installed isolation launcher unconditionally on executable entry, including on Node versions without import.meta.main.

- The package test suite passes on the installed toolchain (`ace-test ace-overseer all`, 660 tests, no skips): tests of the project-bundle (auto) branch select it explicitly instead of inheriting the installed runner's `ACE_TOOLCHAIN=installed` surface, the installed-consumer probe runs on the installed toolchain (packaged executables skip `bundler/setup`, the loaded closure guard runs in the probe), the project-bundle fixture binstub names its Bundler library where the interpreter ships none, CLI children run this checkout's `exe/` entries from source instead of requiring a development bundle, and the linked-worktree owner assertions run instead of skipping on a `.git` directory test a linked worktree's `.git` file never satisfies. No assertion changed; the installed branch keeps its explicit tests.

## [0.31.6] - 2026-11-26

### Fixed

- Eyes readiness for binding-only sessions (ace-wake 0.6.0) is provable during an open turn. `work-on` and `process-reports` were refused with "delegation requires the coordinator's active eyes" whenever the coordinator evaluated them inside its own turn, because the checkpoint synthesized as the session's trailing eyes entry was held to the persisted-row rule (a completed assistant turn after the latest user message). The trailing checkpoint now proves live observation once the bound process completed a turn after its binding, by the ordinary freshness window (`observedAt` within cadence + timeoutMs of now) alone: no observation after the latest user message is required, because `ace_eyes status` and `work-on` never acquire one. A session whose only turn is still open, an assistant `error`, a dead runner, degraded sources or stale evidence still fails closed, and legacy persisted rows keep the completed-turn rule.

## [0.31.5] - 2026-11-17

### Changed

- Read Eyes readiness from the canonical ace-watch actor checkpoint and verify its live runner and Pi binding. Retain read compatibility for existing Pi sessions until host cutover; an invalid new binding never falls back to stale session evidence.

## [0.31.4] - 2026-11-17

### Fixed

- Eyes readiness no longer permanently refuses a coordinator session when a wake (or any queued user turn) is injected before the first assistant completion: the branch scan continues past an intervening user turn and readiness then requires a later completed assistant turn plus a binding-known healthy snapshot (recovery semantics); without that later proof the scan stays fail-closed and assistant errors during initialization are still rejected.

## [0.31.3] - 2026-11-16

### Fixed

- Managed recovery re-entry for an honestly-failed delegation leg whose blocker was resolved: a leg in the `failed` state whose assignment carries a pending linked retry is selected as an explicit recovery (verdict flag `recovery`) and routed through the launcher's recovery mode — same assignment, same start config, same manager binding, full seeded session environment, failed history preserved. Failed legs without a recorded retry keep the investigate refusal, no duplicate executor can start, and a recovery verdict on the window transport is refused (recovery requires the herdr launcher). A recovered aggregate (all terminal, every failed step holding a done linked retry) reports `completed` and re-enters the ordinary lifecycle. Requires ace-assign >= 0.73.4 and ace-coworker >= 0.10.1.

## [0.31.2] - 2026-11-15

### Fixed

- Recover a refused executor launch through the same assignment after closing its exact orphan shell and confirming the OS session ended. Preserve uncertainty and existing session evidence.

## [0.31.1] - 2026-11-15

### Fixed

- Read long-lived Pi sessions incrementally and retain only readiness evidence instead of rejecting histories above 64 MiB.

## [0.31.0] - 2026-11-12

### Changed

- Bind manager roles before dispatch, process exact report receipts, automatically arm scoped eyes, and close completed coordination through state owners.
- Require explicit commissions, scope lab observations to its recipients, validate duplicate reports and expose processing stage timings.

### Fixed

- Accept both `idle` and `done` agent statuses when resuming an interrupted executor session or recovering a replacement terminal.
- Unwrap the `HitlEvent` from `HitlManager#show` in `ReportProcessor#pending_decision` when checking if an advisor's decision case is already answered.
- Prepare project eyes with linked-worktree scope so executor reports reach their configured owner; require current revision/owner readback instead of stale key interpretations before acknowledgement.
- Keep completed private coordination families in their ignored owner folder and restore misplaced records through the existing task move operation, preserving status and report identities.
- Record the recommendation/decision lesson before closing HITL; retain an explicit owning-task gap when an earlier terminal case missed its lesson.
- Keep between-step paused/running transitions silent for the exact live native executor, including role-specific commissions; preserve actual readable states, failure, completion and missing-session signals.
- Specify the existing private allocation fields for advisor report acceptance and retirement, keeping the human-decision step open; unmatched reports cannot be replaced by a manual acceptance note.
- Defer project setup when Overseer provisions an executor checkout, including stale-worktree recovery. Reject Git-ignored coordination tasks before dispatch and distinguish the advisor's executable task from its private decision manager.
- Emit a stable, session-bound project readiness confirmation after the first turn and active eyes, so lab supervision can finish reconciliation without waking again for inconclusive transcript samples or ordinary project turns.
- Treat retained panels with zero live project agents as absent, allowing one fresh coordinator after a crash without deleting diagnostic panels. Multiple live owners still block start.
- Name the exact private coordination record and missing field when report acceptance lacks allocation metadata; include the commissioned role in the guide command.
- Preserve native terminal context for foreground Pi so Herdr receives session identity and readiness hooks; delegated launches still obtain their destination context from Herdr.


## [0.30.2] - 2026-11-12

### Fixed

- Resume a failed executor in a fresh pane after native terminal identity replacement, preserving assignment/session and reconciling uncertain dispatch without duplicates.
- Retry failed session resumption only after native proof that the original terminal contains only its shell.
- Retrying work-on resumes a positively dead executor's existing Pi transcript and running assignment in its original terminal with fresh role credentials; uncertain start or prompt outcomes cannot duplicate execution.
- Project-session observation recognizes one live replacement when a dead predecessor panel remains after restart, matching managed start ownership checks.
- Judge recovery progress from changed owner artifacts against the recorded baseline, rather than an unchanged native state-transition counter or missing final report.
- Distinguish same-session continuation after provider failure from duplicate startup dispatch; reconcile current owners before acknowledging completion and bound recovery with the existing eyes deadline.
- Observe native worker turn completions even when provider failures leave a live panel without an assignment report; unchanged completion sequences remain silent.
- Preserve native worker launch receipts while Pi publishes its session identity; resume the same verified idle executor without duplicating a process or an uncertain prompt.
- Direct Forgejo sessions to their configured client before treating anonymous API refusal as missing access or requesting temporary credentials.
- Namespace native overseer agent names by canonical root so lab and project sessions coexist on one Herdr server.
- Consume configured project reports from the lab, bind all outcomes to their project, and resolve completion and continuation in the project checkout while retaining the lab task owner.
- Specify the supported bootstrap workflow command and refuse substituting checkout instructions in installed mode.

## [0.30.1] - 2026-11-11

### Fixed

- Resolve newly created native Herdr workspace identities and name the canonical eyes configuration in the first-turn prompt.

## [0.30.0] - 2026-11-11

### Added

- Select installed toolchain from overseer configuration without shell setup; derive child Herdr socket from the configured session runtime.

## [0.29.0] - 2026-11-10

### Added

- Start real workers from work-on/handoff, persist native executor identities on existing commissions, and require active observation before delegation. Accept reports before retirement and continuation through worker, reviewer and integrator roles; refuse duplicate or uncertain starts. Build explicit installed environments, select per-project observation credentials, and observe issue bodies/labels plus project sessions. Verify first-turn/eyes evidence on Linux and macOS; delegate configuration and diagnosis in packaged instructions.

## [0.28.1] - 2026-10-31

### Fixed

- Transfer terminal runtime setup through a private script and require its
  acknowledgement before launch, preventing canonical-input PATH truncation.

- Bind unassigned readiness only to explicit planner allocations; reject missing
  report identities and conflicting task/role references. Persist bootstrap
  assignment and receipt identities in task metadata, using resolved task paths.
  Check real completed assignment and role ownership before accepting success;
  leave confirm-start continuation to the coordinator without worker dispatch.

- Preserve concrete child startup failures reported before project scope is
  established, while continuing to reject unscoped or wrong-scope success.

- Delegate bootstrap diagnosis and reproduction to workers as well as repair;
  a known symptom is enough to commission work. Reconcile project startup only
  after accepted worker completion and independent verification.

## [0.28.0] - 2026-10-31

### Fixed

- Delegate lab bootstrap to workers and independent verification; distinguish
  preparation/printed briefs from running agents and confirmed first turns.
- Preserve installed operational runtime across project starts.
- Normalize local observation identities for the eyes wire contract.

## [0.28.0.pre.3] - 2026-10-31

### Fixed

- Child project bundles no longer inherit a forced Lab `ACE_TOOLCHAIN` mode;
  project-selected path/source dependencies and explicit child policies remain
  authoritative. The Lab role may perform routine project startup setup without
  taking over project deliverables.
- `ace-overseer start` bootstraps missing start settings and becomes the Lab
  coordinator in the current terminal without Herdr preflight. Explicit
  `start --reconcile` manages project children after agent initialization. The coordinator can configure itself using the packaged guide.
- Lab and project workspaces use `overseer` and topology ids such as `ace`,
  independently of session ownership labels. Project startup executes each
  project's own Gemfile/lock and binstub in a separate process; project panes
  use their own bundle instead of inheriting the Lab's gem runtime.

## [0.27.0] - 2026-10-30

### Fixed (review rounds 3/3b)

- Start hardening: herdr failures surface as blocked reports on project and
  lab paths; the first prompt is a separate step (a prompt failure never
  strands a started agent); installed toolchain resolution never falls back
  to the checkout; the lab space is `lab-overseer` (no basename collision);
  nested lab scopes are refused; malformed observe.remote entries degrade
  to per-source health markers.

### Added

- Remote PR observation (task 8xs.t.pu0.4): `observe.remote.pull_requests`
  configuration projects configured PRs through the existing forge provider
  adapters — lifecycle rows (new HEAD, merge/close/reopen) and activity rows
  (review/approval/comment identity sets) with semantic revisions, wake
  payloads (forge, number/title, event kind, author, link), and per-source
  degradation on API failures with one wake per failure class.

- `ace-overseer observe` projects the six local source classes (task
  8xs.t.pu0.3): project and `_overseer` tasks, worktrees, coworker
  availability and assignment progress alongside HITL events — every row
  read from its state owner with stable key/revision semantics, per-source
  health (`ok`/`degraded`), and degraded-source markers that wake once per
  failure class while healthy sources keep projecting.

- `ace-overseer start [--dry-run] [--format table|json]` (task 8xs.t.pu0.1):
  starts or reuses the project overseer session from an explicit `start`
  section (scope/profile/instructions) in the `.ace/overseer/config.yml`
  cascade. Canonical project-root resolution (subdirectory, symlink, and
  worktree share one owner), Herdr-backed session identity
  (`overseer-<project>` label) with reuse/conflict/dead-replacement
  semantics, guide resolution through the handbook chain, and the packaged
  project-overseer start guide (`wfi://overseer/start`).

### Fixed

- Lab scope starts the lab's OWN overseer session (review 8xte508e): `lab_start`
  previously created the `overseer-lab` space and only started project sessions,
  so the lab-start guide reached no agent (`pane` stayed nil). The lab session
  now boots or is reused in the lab space with the same identity rules as a
  project session (label from the lab root, cwd at the lab root, live owner
  reused, foreign owner refused, empty configured list still runs the lab
  overseer).
- The lab starts each project in its OWN herdr space (review 8xte508b /
  readiness F2): the lab space hosts only the lab overseer session; each
  configured project gets a space titled by its session label
  (`overseer-<project>`), created/reused by title and passed into the nested
  start through an explicit workspace factory seam. Project sessions are
  isolated from each other and from the lab overseer, never re-resolve the
  caller's ambient workspace (a plain terminal without a herdr pane works),
  and a live session found in another workspace is reused and reports that
  workspace without leaving an empty space behind.
- Installed toolchain isolation for start instructions (readiness F4): the
  `wfi://` guide resolution now selects the `ace-nav` executable through
  `Ace::Support::Cli::Toolchain` — under `ACE_TOOLCHAIN=installed` the
  installed gem launcher is always used, never the checkout's `bin/`
  binstubs even when the project contains an executable ACE checkout; auto
  mode is unchanged. An unavailable installed executable is a blocked
  start, never a fallback to source.
- Lab-level failures keep their lab context (review 8xte508k): a raise
  during lab start (e.g. herdr unavailable while resolving the lab space)
  previously collapsed into the generic project-style blocked report with
  `scope: nil`; `lab_start` now maps it to `status: blocked` with the lab
  `scope`/`root`/`label` intact and a "lab start failed: …" message. A
  herdr workspace entry that carries the title but no id is treated as the
  space itself (reused by title) instead of falling through to
  `workspace_create`, which would duplicate the `overseer-lab` space.
- `start` sends the first prompt after `herdr agent start` (review F3):
  `agent start` success only means the interactive agent is ready for input, so
  a session booted without a prompt sat idle (no state read, no `/eyes`
  arming). `boot_session` now submits a first-turn prompt (the standing
  instructions' "First turn after start" contract) right after the agent
  starts; a reused session is never prompted again. The prompt is a separate
  step from the boot (review 8xtiatf0): a delivery failure after a started
  agent stays `started` with `prompt_failed: true` and a repairable warning —
  a live idle agent is never reported as a failed start.
- herdr failures surface as blocked starts, never raw exceptions (reviews
  8xth38bw/8xtiatez): the project path's rescue now covers every
  `Ace::Herdr::ExecutorError` (pane list, agent probe, session boot) with a
  "herdr failed while preparing the overseer session: …" message, and the
  lab-level rescue covers `CommandError` from workspace/pane calls with the
  lab context intact ("lab start failed: …"). Dry-run probes no herdr state.
- Readiness requires a CONFIRMED first turn, and a failed delivery is
  repaired on restart (re-review R7): the first-turn prompt is submitted
  through herdr's activity gate (`agent prompt --wait` — new `wait:`/
  `timeout_ms:` options on `HerdrExecutor#agent_prompt`), so success proves
  observed working activity rather than a mere submission. A lab is `ready`
  only when every session (lab overseer included) has its first turn
  confirmed; an unconfirmed delivery keeps `prompt_failed: true` with a
  visible reason instead of a ready declaration. On a repeated start, a live
  reused agent is distinguished from a completed start through the existing
  herdr session state: working/blocked = mid-conversation (never
  interrupted); idle/done = the first-turn prompt is re-delivered through
  the existing session, repairing missing initialization without restarting
  anything; an unclassifiable state stays visibly unconfirmed.
- The lab space title is namespaced to `lab-overseer` (review 8xtiatf4): a
  project rooted at a directory literally named `lab` owns the session/space
  title `overseer-lab`; the old lab space title collided with it. Session
  labels (`overseer-<root>`) are unchanged.
- Workspace ids dig with exactly ace-herdr's canonical keys
  (`workspace_id`/`workspaceId`, review 8xtiatf2) — no broader key guessing.
- Auto-mode binstub use is again root-guarded (review 8xtiatf3): `start`
  passes `prefer_project: !Process.uid.zero?` to the toolchain executable
  resolver, so root never executes a project-owned `bin/` binstub (installed
  mode ignores the flag).
- A project cascade declaring `scope: lab` is refused per-project (review
  8xthrjsm) — a nested lab start never recurses. The topology read rescue is
  narrowed to `Ace::Lab::InvalidConfigurationError` (review 8xthrjsn) so
  programming errors surface instead of becoming "topology could not be
  read" blocks.

## [0.26.1] - 2026-10-25

### Changed

- Add the semantic wake contract for pending delivery answers to the overseer workflow (PR74): scoped watch, end-of-turn wait, wake reconciliation.

## [0.26.0] - 2026-10-23

### Added

- Expose canonical report observation and adoption filtering for event-driven continuation without creating another state owner.

## [0.25.1] - 2026-10-20

### Fixed
- Preserve installed toolchain selection in next-role handoff commands.


## [0.25.0] - 2026-10-20

### Added

- Add the derived attention section to `ace-overseer status` (L7.4): blockers, failures and missing data in one view, clearly distinguished from healthy progress. The one-shot table (and `--format json`) now opens with `-- attention`, and the JSON payload gains `attention: {blockers:, failures:, missing_data:}` — computed live from the already-collected status sources plus the read-only `Molecules::HitlInbox`, no new fetchers and nothing persisted (new organism `Organisms::StatusAttention`). BLOCKER rows list startable tasks (`pending` in the project or `_overseer` tree) whose dependencies are unsatisfied, plus tasks explicitly `blocked`, each with the concrete per-dependency reason from `Atoms::DependencyReadiness` (predecessor status, missing/cyclic dependency) and a next action. FAILURE rows cover source errors (with origin), `failed`/`stalled` assignments, per-worktree executor probe errors, and escalations (pending ace-hitl questions awaiting an answer). MISSING DATA rows make gaps explicit — disabled sources, unknown `status_sources` keys, unreadable task trees (dependency readiness unverified), unrecognized task statuses, unknown executor states (the worktree is not free), an unreachable hitl inbox — because absence of data never confirms a free worktree or a finished task. When nothing needs attention the section states that explicitly.

- Add configurable status sources to `ace-overseer status` (L7.2): the command aggregates every source configured under `status_sources` (defaults: `worktrees`, `forge` (default OFF), `project_tasks`, `overseer_tree`, `herdr`, `coworkers`) into one live, read-only view — ongoing steps, finished work, dependencies, and available resources. Each source is a thin adapter over its owner's interface (ace-git-worktree WorktreeManager, ace-git forge Providers `recent_pull_requests`, ace-task TaskManager for `.ace-tasks/` and `.ace-tasks/_overseer/`, ace-herdr ControlSurface + StatusComposer read-only, ace-coworker WorktreeExecutorProbe + ActiveExecutorRule). A disabled source is marked `disabled`; a failing source is marked `error` with its origin, rendered NEXT TO the healthy results — missing data never reads as a free worktree or a finished task (an unknown or unparseable coworker commission reports `active: true` with state `unknown`/`unparseable`). `--format json` emits the per-source contract `{sources: {<name>: {status: ok|disabled|error, origin:, data:|error:}}}` for the next role/tool; nothing is persisted (new organism `Organisms::StatusSources`, `StatusCollector#collect_sources`).

- Add `ace-overseer process-reports` (L6.5): interpret every incoming ace-hitl event against the private `_overseer` task tree, record the outcome through the existing `ace-task update` surface, and continue the queue by reusing the existing gates. Matching uses the assignment reference recorded on a step (or the managing task's `project_task` with exactly one non-terminal step); a success report records `processed_report`/`report_result` on the step and advances it to `done`, then continues with the next unblocked step — via `ace-overseer handoff` when the family records a worktree (next role in the SAME worktree) or the work-on gate otherwise. A repeated delivery of a processed report is detected from the recorded `processed_report` and re-runs nothing, and so is a success report under a NEW id whose only assignment match is a terminal step (no reopen path: it resolves to the recorded result instead of re-advancing the done step); ambiguous cross-manager matches stay unmatched instead of silently picking one; an error report or a question never advances a step (questions surface the `ace-hitl update <id> --answer` path); a report matching no open allocation stays for clarification. Continuation refusals (dependency gate, handoff gate) surface as blocked with reasons, never as success (new pure atom `Atoms::ReportInterpretation`, molecule `Molecules::HitlInbox`, organism `Organisms::ReportProcessor`; new runtime dependency `ace-hitl`).
- Add `ace-overseer handoff --task <ref>` (L6.4): hand the SAME task worktree to the next role in the prepared role sequence. The gate reads only real state — the worktree's role-sequence assignments (ace-assign files, composition order) with their current states, the per-leg start configs from `ace-coworker prepare`, and the worktree's executor truth via the coworker `ActiveExecutorRule` (new runtime dependency `ace-coworker`) — so two active executors are impossible: a failed, in-flight, stalled, or unknown-state predecessor refuses the handoff with reasons (unknown state is never a free resource), and a busy worktree never gets a second executor. On success it opens the next executor's window in the same worktree and prints `ace-coworker start --config .ace-local/coworker/prepare/<role>.yml`; nothing is re-prepared and no worktree is ever created (new pure atom `Atoms::HandoffReadiness`, molecule `Molecules::HandoffProbe`, organism `Organisms::HandoffOrchestrator`).
- Gate `work-on` starts on dependency readiness (L6.3): a step starts only when every recorded `dependencies` predecessor has status `done` (accepted and integrated result). A finished worker or open PR does not unlock a dependent step; cancelled, skipped, missing, or cyclic predecessors block the start with explicit reasons before any worktree/assignment side effect (new pure atom `Atoms::DependencyReadiness`, wired into `WorkOnOrchestrator`).

### Removed

- Remove the installed `ordinary` CLI command and `OrdinaryWorkOn` launcher: the `/as-assign-drive --ordinary` handoff is invalid after the local file-based rework.
- Remove installed journal/attempt dependencies from local prune and status: `WorktreeContextCollector` no longer reads attempt recovery state, and `PruneSafetyChecker`/`AssignmentPruneSafetyChecker` classify candidates from local assignment records (completed state, no active/pending steps), task state, worktree cleanliness, and executed Git preservation proofs only.

### Changed

- Prune-safety and status guidance no longer refer to attempt baselines or terminal attempts; use assignment status and unresolved-work evidence instead.
- Rename the prune candidate safety field from `attempts_terminal` to `work_terminal` (local assignment work, not attempts).
- Patch-range preservation proofs derive their creation baseline from Git: the declared source base must equal the fork point of the candidate head and the accepted base tip. A declared base newer than the fork point blocks because it could hide candidate work.

### Fixed

- Recover the preparation readiness crash cut (PR393 final audit finding #4): after preparation became `done` with its readiness report recorded (`processed_report` persisted) but the continuation never dispatched (crash between persist and handoff), the re-delivered assignment-less readiness report fell out `unmatched` — worker dispatch never resumed. Matching now checks the already-recorded report identity BEFORE filtering new matches to non-terminal steps, so the exact re-delivered event resolves to the recorded duplicate and the existing duplicate-with-recorded-success path re-evaluates the continuation from current state; a distinct unknown event id still fits no open allocation (no task-only fallback restored).
- Root the status sources' descendant re-scan at the task manager's actual `root_dir` instead of a hardcoded CWD-relative `.ace-tasks` literal (review fix): `TreeRows.linked_descendants` built its `TaskScanner` from `".ace-tasks"`, disconnected from the manager that produced the tree — a tree rooted elsewhere (e.g. `--root`/configured `root_dir`) was scanned relative to the process CWD. The scanner root now travels from the manager (`TaskManager#root_dir`) through `TreeRows.flatten`, so descendants of any rooted tree resolve against their own root.
- Restrict report matching to its actual allocation (PR393 P1): an explicit assignment that matches no step is `unmatched` — the previous task-only fallback let any `success` report complete the sole non-terminal step even when it belonged to a different assignment (e.g. a stale planner readiness report completing pending integration). Assignment-less reports (planner readiness) now bind only to the preparation role: the sole non-terminal step whose own assignment is blank; absence of an assignment is never evidence that whichever role remains finished.
- Recover the queue continuation after a failed or interrupted dispatch (PR393 P2): the report result/ID is persisted BEFORE the continuation, so a handoff failure (or a process death between the write and the dispatch) previously left a recorded duplicate that suppressed the next role forever. A duplicate whose recorded result is success now re-checks the continuation from current task/assignment state through the same gates; duplicate starts stay impossible because the gates read real allocation state (work-on reuses an active assignment, handoff refuses a busy worktree).
- `process-reports` handoff outcomes no longer claim the worktree "was handed to the next role" when only the window was ensured: per `queue.wf.md` section 4 the overseer agent runs the printed command, so the outcome message now carries the actionable start command (`ace-coworker start --config .ace-local/coworker/prepare/<role>.yml`, exactly what the Handoff CLI prints) instead of asserting the handoff already happened.
- Flatten the full descendant task tree in the status sources (PR393 P2): `project_tasks` and `overseer_tree` serialized only the root rows of what `TaskManager.list` returns, hiding blocked lifecycle steps and dropping dependencies that name subtasks. Rows now cover every descendant (attached subtasks, plus deeper levels re-read through the owner's own TaskScanner/TaskLoader), and `overseer_tree` rows carry the step's recorded `processed_report`.
- Stop labeling processed reports as permanently unprocessed in attention (PR393 P2): `StatusAttention` flagged every inbox report `unprocessed_report` without checking that `ReportProcessor` had already recorded it on a step. Processed state is now derived from the existing owner (the `processed_report` metadata carried by the `overseer_tree` source) — no second registry.
- The `forge` status source now covers issues, not pull requests only (spec `.6.1` "PR/issues GitHub or Forgejo"): the source lists issues through the provider's own `recent_issues` API when it exposes one, and otherwise renders an explicit per-source `issues: UNAVAILABLE` marker (with the reason) instead of silently substituting PR-only data; `format_forge_rows` renders both sections distinctly.
- Preserve the `main` location label in the new sources-table worktrees section: `context_to_h`/`context_from_h` now round-trip `location_type` (and `tmux_window`), so a main checkout with assignments renders with its dimmed `main` row and sorts last again, like the legacy dashboard.
- Warn on unknown keys under `status_sources` instead of silently ignoring them: a typo'd source name (`herder:`) renders `-- herder: unknown source (ignored)` and a typo'd option (`enabeld: false`) renders `-- forge.enabeld: unknown option (ignored)`; both also appear as `unknown_keys` in the JSON payload next to `sources`.
- Forward an injected `config` to the default `StatusCollector` in the `status` CLI command, so source configuration no longer falls back to the global config when a config is injected.
- Validate the forge source `limit` config: `Integer()` parsing with a fallback to the default (typos, missing values), explicit `0` lists nothing, and negative values clamp to `0`.
- Restore `ace-overseer prune --preservation` patch-range proofs after the attempt/journal removal: squash/cherry-pick transfers into a destination that also carries unrelated content can be proven and cleaned up again without any attempt-recorded baseline.

