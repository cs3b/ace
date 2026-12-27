# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `ace-task plan` refuses with exit 1 — before the task is resolved, before the plan cache is read and before any model is selected — when the project model policy declares `llm.policy.planning: inline` (`.ace/llm/config.yml`, read through the configuration cascade from the project root). The refusal names the policy file and tells the caller to plan inline in its own session. `Molecules::TaskPlanPolicy` owns the check; no planning subprocess, no provider request.

### Changed

- Shipped workflow text: `task/work` plans inline (same-agent planning) and no longer runs or retrieves a plan through a planning command; the `Plan Retrieval Guard` is replaced by `Same-Agent Inline Planning` and the workflow's assign sub-steps compose no `plan-task` step. `task/plan` states its inline mode: under the inline-planning policy the executing agent follows it in its own session, writes the plan into the task folder and never invokes a plan generator or another model.

## [0.43.1] - 2026-12-26

### Changed

- [Verify required planning context before choosing a planner](migrations/8zpcuq-task-planning.md).

## [0.43.0] - 2026-12-26

### Added

- Preview task context with `plan REF --preview` and load it with `--context` without delegation. Mapped plans include selected sources and validate cached inputs. See the [preparation tip](migrations/8zpcuq-task-planning.md).

## [0.42.2] - 2026-12-20

### Changed

- Guide authors to draft timestamped tips when projects could benefit.

## [0.42.1] - 2026-12-19

### Added

- Prompt authors to share useful project advice while working on a change.
- Include [Disambiguate task references in automation](migrations/8zimby-baseline.md) in the gem for existing projects.

## [0.42.0] - 2026-12-18

### Added

- Use `ace-task show --require-unique` to reject ambiguous task references, conflicting specification IDs and multiple matching specifications in a task or subtask folder.

## [0.41.1] - 2026-11-10

### Fixed

- Serialize subtask allocation/reparenting across processes and path aliases. Resolve accessible task references without weakening full inventory errors; preserve private ignored-task ownership.

## [0.41.0] - 2026-10-17

### Added

- Detect Git-ignored task paths through Git itself (`git check-ignore` on the
  actual path), from any working directory and with a custom task root, so
  behavior for uncommitted task folders needs no folder-name knowledge.

### Changed

- Remove all folder-name exceptions from `ace-task`: no private/shared scope
  constants, no special `_overseer` create destination, and no special default
  listing. The default `ace-task list` is the ordinary root view; any existing
  special folder stays reachable with `--in FOLDER` or `--in all`.
- Refuse `--git-commit` when the task path is Git-ignored — on create, subtask
  creation, update, and move — instead of rejecting a named folder. The check
  covers the task directory, individual children, the spec file, and the
  destination paths a relocation would create (including archive partitions);
  a rejected create rolls back the task artifacts and a rejected move/update
  leaves the task unchanged.
- Do not auto-archive a completed Git-ignored task (or ignored family), and do
  not report or perform an archive move for it in `ace-task doctor`; a move is
  also skipped when the resulting archive destination is Git-ignored. The
  folder owner decides when to delete obsolete history. No private archive
  folder or retention mechanism is created.
- The canonical lab-flow contract records that the delegation tools
  (`ace-git-worktree create --task`, `ace-assign create --task`) are role- and
  folder-name agnostic: they do not reject management tasks and do not inspect
  `.gitignore`; preparing a correct delegation stays with the caller. The
  tools' own changelogs carry their release scope.
- Resolve the project task root from the project root (not the current
  directory) for `list --in FOLDER` validation and for the plan cache/context
  resolution, so `ace-task list --in _maybe` and `plan` work from a
  subdirectory. `--root` remains an explicit path override resolved from the
  current directory.

### Fixed

- Judge the `--git-commit` preflight against the paths create actually writes:
  the generated ID and title-derived slugs, or the allocated subtask character,
  including the real placement folder. The previous sample-name probes could
  reject a valid root task (for example with a `0-*/` ignore rule) even though
  its generated path is tracked.
- Check the generated destination names of a reparent's whole family. Demoting
  or promoting a task renames its own spec and every descendant spec, so a
  guard using the pre-move names could pass while the new child spec is
  Git-ignored — the commit then lost the child from the repository. The guard
  now previews the actual renamed spec paths before mutating.

## [0.40.0] - 2026-10-16

### Added

- Support exact --root selection in create, show and update so project objective queues can use the configured directory without changing the global _folder convention.

## [0.39.3] - 2026-10-12

### Fixed

- Route `ace-task create --in FOLDER` through the task manager's relocation API
  and remove the newly created task artifacts when destination placement fails.

## [0.39.2] - 2026-10-06

### Fixed

- Keep unresolved descendants from completing or archiving task families, return children correctly after legitimate archival, and prevent doctor from inferring completion from archive location.

## [0.39.1] - 2026-10-04

### Fixed
- The gemspec now requires the provider versions that contain the issue tracking contract (ace-git ~> 0.27, ace-git-github ~> 0.4, ace-git-forgejo ~> 0.5): the published 0.39.0 metadata still allowed resolving the pre-contract providers (ace-git 0.26.0, ace-git-github 0.3.0, ace-git-forgejo 0.4.0), so fresh installs — especially through a lagging CDN index — could pair `ace-task` issue synchronization with providers missing its required operations.

## [0.39.0] - 2026-10-02

### Added
- Named-forge issue links and best-effort issue synchronization for task creation, updates, and pending replay.

### Changed
- Task issue commands and workflow guidance now use forge-neutral `--issue` and `--default-server` options.
- Raised minimum dependencies to the versions providing the issue tracking contract: ace-git ~> 0.26, ace-git-github ~> 0.3, ace-git-forgejo ~> 0.4.

### Fixed
- Issue identity locks serialize by canonical repository identity (provider + normalized web repository + issue number) and are held across task relocations, with parent-before-child ordering that closes the archive deadlock window.
- Definitive-looking provider failures after a tracking comment committed (label/state steps, post-write ownership conflicts) retain the task, link, and pending identity as the cleanup record instead of deleting them; only pre-mutation ownership rejection rolls back.
- Clear intent is persisted before comment reconciliation (with the create guard remembered), pending clears complete after authoritative create absence, and a pending clear's outgoing ID survives reparenting.
- Generic task updates reject all issue-sync control fields, including `issue_sync_reconcile_create`.

## [0.38.1] - 2026-09-29

### Fixed
- The released gemspec now declares `ace-git-github ~> 0.2`, matching the source
  constraint: the previously published 0.38.0 metadata still pinned `~> 0.1.1`,
  which kept published installations resolving ace-git-github 0.1.2 and made
  the released 0.2.0 unreachable through dependency resolution.

## [0.38.0] - 2026-09-28

### Added
- Dependency-aware `--sort=smart` for `ace-task list`: ready tasks (dependencies done or archived, or the task itself done/archived) list first under the existing priority/position ordering; tasks with unmet dependencies follow in a topological tail ordered by fewest dependency hops to readiness; dependency cycles render last with a `↺cycle` marker instead of hiding. Missing dependency references stay unmet and never crash listing; `id`, `priority`, and `created` sorts are unchanged.

## [0.37.6] - 2026-09-27

### Technical
- Stub the GitHub sync adapter during pending replay in tests.

## [0.37.5] - 2026-09-26

### Added
- Best-effort GitHub sync: updates run without `gh`; offline updates flag tasks with `github_sync_pending` frontmatter, and `ace-task github-sync --pending` replays the missed issue syncs once gh is installed and authenticated.
- gh availability gate (`IssueSync.available?` via ace-git-github): ownership validation and post-update issue sync run only when gh is installed and authenticated, restoring full checks when it is.

### Fixed
- Require the declared `ace-git-github` dependency so updates and archive moves of tasks with linked GitHub issues no longer fail with "GitHub issue sync primitives are unavailable".

## [0.37.4] - 2026-09-02

### Technical
- Included in the coordinated all-package patch release preparation for ACE monorepo review.
## [0.37.3] - 2026-08-13
### Technical
- Move task completion to final delivery

## [0.37.2] - 2026-08-12

### Technical
- Raised the `ace-support-core` dependency floor to `~> 0.31` after the principles-first bootstrap guidance release.
## [0.37.1] - 2026-08-12

### Technical
- Aligned gemspec dependency floors with current ACE package minor release lines and safe external minor dependency bumps (no major version jumps).

## [0.37.0] - 2026-06-30

### Added

- Accepted `--title` as an alternate title input for `ace-task create`, with clear conflict handling when both title forms are provided.

## [0.36.7] - 2026-04-25

### Changed

- Removed spike as a first-class task pattern from active ACE task drafting. Drafts must now create real child tasks for each original intention, while `as-task-review` owns the deep analysis, draft reshaping, dependency repair, and skip/split decisions for uncertain families.

## [0.36.6] - 2026-04-24

### Changed

- Redesigned spike-task guidance around evaluation against real parent goals instead of closure mechanics alone. Spike-first parents must now declare `Learning Targets Before Decomposition`, spike subtasks must map those targets explicitly, and spikes rewrite the active in-folder task tree before later review decides lifecycle.
- Restricted spike mutation scope to the task folder. Spikes must no longer edit package docs, handbook files, or other out-of-folder assets directly; they capture those impacts as new subtasks under the same parent instead.

## [0.36.5] - 2026-04-24

### Changed
- Tightened spike-task drafting and review guidance again so spikes must declare explicit outcome tasks whose type matches the completion mode, and so `reopen later if needed` is no longer an acceptable post-spike closure.

### Fixed
- Tightened spike work guidance so a spike cannot be marked done until its declared concrete outcome task exists in addition to the synchronized parent/doc artifacts and rerun parent review.

### Changed
- Tightened spike-task workflow guidance so spike drafts must declare a decision-complete Spike Completion Contract naming completion mode, parent sync target, related artifact sync targets, and the final `as-task-review <parent-ref>` rerun.

### Fixed
- Ensured parent task auto-close for child task closure uses the same `TaskManager#update` flow as explicit task closes, so linked GitHub issues close through one consistent code path.
- Tightened spike work/review guidance so a spike cannot be considered complete until its parent and declared related task/doc artifacts are synchronized and the parent review has been rerun.

## [0.36.4] - 2026-04-24

## [0.36.2] - 2026-04-23


### Changed
- Added layer-ownership triage into task bug-work and planning workflows to reduce cross-package misrouting of root-cause fixes.
- Tightened task planning workflows to improve issue linkage and work-on sequencing with clearer workflow ownership validation.


### Changed
- Added layer-ownership triage to bug analysis/fix and task planning/work workflows so agents identify owner, adapter, and symptom packages before implementing cross-package shared-primitive fixes.
- Tightened the task draft workflow so GitHub issue URL inputs must create the parent or single task with `--github-issue <number>` and sync the linked issue.

### Technical
- Added workflow contract coverage for the layer-ownership triage guidance.
## [0.36.1] - 2026-04-19

### Technical
- Decoupled retained create/list/show and archive E2E goals so task root-state evidence is captured before later archive movement.
- Clarified `TS-TASK-002` plan-path verification so bounded planner timeout diagnostics are accepted as actionable sandbox evidence.

## [0.36.0] - 2026-04-16

### Changed
- Added `ace-task plan --timeout` so path-based plan generation can be bounded explicitly from the public CLI.
- Documented bounded plan generation and timeout troubleshooting in the getting-started and usage guides.

### Fixed
- Converted planner-provider timeout failures into actionable CLI errors instead of surfacing raw timeout backtraces.
- Updated `TS-TASK-002` path-mode verification to accept explicit timeout diagnostics when plan generation cannot complete within the requested bound.

## [0.35.7] - 2026-04-16

### Fixed
- Refined `TS-TASK-001` smoke verification around sandbox-root task trees, archive layout, and invalid-status doctor evidence so retained E2E goals track the current public CLI behavior.

## [0.35.6] - 2026-04-15

### Fixed
- Tightened `TS-TASK-002` plan-path verification to require at least one successful path-mode plan artifact while keeping explicit diagnostics for failed dependency paths.

## [0.35.5] - 2026-04-15

### Changed
- Reworked retained `TS-TASK-001` goal contracts to use deterministic task-ref handoff artifacts across create/show/update/archive smoke journeys.
- Added `TS-TASK-002` auxiliary public CLI journeys for `status` and `plan` command coverage, with explicit sandbox diagnostics for unavailable planning dependencies.
- Updated usage docs with E2E-safe `ace-task plan <ref>` path-mode guidance and `github-sync` precondition examples.
- Tightened spike-task drafting, review, and work-on-task guidance so spikes must declare whether they are design-contract or proof-of-concept work, define explicit follow-up tasks, and stop implementation flow when runtime work materially drifts from the promised spike contract.

## [0.35.4] - 2026-04-13

### Fixed
- Reworked `TS-TASK-001` smoke coverage to validate created and archived tasks from stable task-tree state plus runner observations instead of brittle helper files under `results/`.

## [0.35.3] - 2026-04-13

### Fixed
- Hardened `TS-TASK-001` task-ref capture so create/show/archive smoke coverage derives the persisted short ref from stable list/filesystem evidence instead of brittle prose parsing.

## [0.35.2] - 2026-04-13

### Technical
- Refreshed `TS-TASK-001` archive and doctor smoke scenario contracts to match the current `_archive` layout and isolate the invalid-status validation path.

## [0.35.1] - 2026-04-13

### Fixed
- Accepted subtask IDs in task frontmatter ID validation so doctor frontmatter checks no longer report false invalid-ID errors for valid subtasks.
- Added atomic task-ID reservation during create so concurrent creates treat lock contention as retryable collisions instead of racing through non-atomic prechecks.

### Technical
- Narrowed task ID-existence scans to ID-prefixed glob matches and added regression coverage for subtask ID validation plus reservation-lock collision behavior.

## [0.35.0] - 2026-04-13

### Fixed
- Added duplicate persisted task-ID detection to doctor health checks, including subtask collisions and frontmatter-only doctor validation failures.
- Added bounded retry handling for standalone `ace-task create` ID collisions with clear retry-exhaustion failures and no partial-artifact leakage.

### Technical
- Added regression coverage for duplicate-ID doctor failures, create-time retry semantics, and cleanup guarantees.

## [0.34.3] - 2026-04-13

### Fixed
- Added bounded retry handling for standalone `ace-task create` ID collisions so success is emitted only after a unique persisted task ID exists.
- Added clear retry-exhaustion failure messaging for create-time ID collisions.

### Technical
- Added command and molecule regression coverage for task ID collision retries and partial-artifact cleanup guarantees.

## [0.34.2] - 2026-04-13

### Fixed
- Report duplicate persisted task IDs as explicit doctor health-check errors with file-path context, including top-level and subtask collisions.
- Include duplicate ID detection in `ace-task doctor --check frontmatter` and fail health status when duplicates are present.

### Technical
- Added organism and CLI regression coverage for duplicate top-level/subtask ID failures and frontmatter-only doctor checks.

## [0.34.1] - 2026-04-13

### Changed
- Completed the batch i05 migration follow-through for this package and aligned it with the restarted `fast` / `feat` / `e2e` verification model.

### Technical
- Included in the coordinated assignment-driven patch release for batch i05 package updates.


### Changed
- Expanded canonical `as-task-plan` and `as-task-work` skill metadata so public `plan-task` and `work-on-task` assign-step discovery is skill-owned rather than catalog-owned.

## [0.34.0] - 2026-04-12

### Changed
- Migrated package tests to the restarted `fast` / `feat` / `e2e` model by moving deterministic coverage to `test/fast`, retaining `TS-TASK-001` as workflow-value E2E coverage, and updating package testing guidance.

### Fixed
- Hardened `TS-TASK-001` sandbox bootstrap and doctor error-path runner setup so repeated E2E runs start from a clean healthy baseline before malformed-task injection.

## [0.33.3] - 2026-04-07

### Changed
- Added linked GitHub issue metadata handling as a single ownership model and kept task/task manager sync behavior aligned with linked-task life cycle updates.

### Fixed
- Fixed GitHub sync dispatch and manual sync verification paths by routing through the reusable sync flow and tightening demo-task linkage checks.

### Technical
- Expanded test coverage around GitHub sync assertions, frontmatter ownership validation, and workflow-level linked issue behavior.

## [0.33.2] - 2026-04-07

### Changed
- Updated the live GitHub sync demo tape to declare semantic verification expectations for exported issue/task refs, forbidden error output, and final closed-issue state.

## [0.33.1] - 2026-04-07

### Fixed
- Corrected create-time GitHub sync dispatch so `ace-task` resolves the reusable `sync_task` integration instead of the ownership-validator entrypoint.
- Fixed the live GitHub sync demo tape to recover the created task ref from slugified task filenames during recording.

## [0.33.0] - 2026-04-07

### Fixed
- Hardened linked-issue synchronization by loading `ace/git` on the main runtime path, reconciling previous/current issue ID sets during updates, and treating GitHub sync failures as non-blocking task warnings.
- Surfaced manual `github-sync` failures with per-task error details and an explicit non-zero CLI failure when requested sync work does not complete.
- Updated linked issue sync payloads to use task spec file paths for sticky comment links so GitHub issue references land on `.s.md` source-of-truth files.
- Updated `ace-task create` to print non-blocking GitHub sync warnings (`last_update_note`) so create-time linked-issue sync failures are visible to operators.
- Replaced array-style linked issue metadata with singular `github_issue` ownership and reject duplicate `--github-issue` flags.

### Changed
- Updated ACE-linked GitHub issue lifecycle guidance to treat task metadata and ACE-managed sync as the canonical path, while keeping PR footer closure keywords as optional manual guidance.
- Updated linked GitHub issue storage and task-manager sync hooks to enforce one canonical owning task per GitHub issue.
- Reworked the GitHub sync demo to show live issue creation, task linkage, and automatic issue closure.

### Technical
- Added linked-issue metadata contract checks to task draft/review workflow instructions and aligned related task spec examples for consistency.
- Expanded create/update/frontmatter/manager test coverage for singular `github_issue` ownership and conflict handling.

## [0.32.0] - 2026-04-05

### Added
- Added `ace-task github-sync` command for manual linked-issue synchronization by task reference or `--all`.
- Added `--github-issue` create-time linkage support for storing machine-readable `github_issue` task metadata.
- Added lifecycle sync orchestration through `TaskManager` and `GithubIssueSyncAdapter` for linked task create/update/reparent flows.

### Changed
- Extended task frontmatter defaults to emit structured `github_issue` metadata when linked issues are provided.
- Updated `ace-task` usage documentation with linked issue create flags and manual sync command usage.

### Technical
- Added validation rules for `github` and `github_issue` frontmatter structure and numeric issue IDs.
- Expanded command/organism/validator/defaults test coverage for linked issue metadata and sync behavior.

## [0.31.9] - 2026-03-31

### Changed
- Role-based planning and doctor defaults.

## [0.31.8] - 2026-03-29

### Changed
- Role-based task doctor/planner defaults.


## [0.31.7] - 2026-03-29

### Technical
- Normalized published gem metadata so RubyGems and Ruby Toolbox use current release information instead of the 1980 fallback date.

## [0.31.6] - 2026-03-29

### Fixed
- `task/review` and `task/update`: replaced split same-task promotion examples with a combined `ace-task update <ref> --set status=pending,needs_review=false` pattern and explicitly banned parallel updates against the same task ref.

### Technical
- Added command coverage for combined scalar updates including `needs_review=false`.

## [0.31.5] - 2026-03-29

### Fixed
- **ace-task v0.31.5**: Bumped dependency constraints to currently available `~>` ranges on RubyGems and updated release metadata after dependency synchronization.

## [0.31.4] - 2026-03-26

### Added
- Added optional "Demo Scenario" section to the task draft template for defining demo scenes, commands, and fixtures upfront on user-facing features.

## [0.31.3] - 2026-03-26

### Fixed
- Simplified `TaskDisplayFormatter.format_list` by consolidating the shared stats footer return path for empty and non-empty output.

### Technical
- Strengthened `ace-task list` command coverage to assert empty-state stats footer output includes the zero-total summary.

## [0.31.2] - 2026-03-26

### Fixed
- Tightened empty-list stats rendering to match the corrected support formatter output (`Tasks: • 0 total`) for fully empty roots.

### Technical
- Strengthened task display formatter regression coverage with an exact empty-output assertion.

## [0.31.1] - 2026-03-26

### Fixed
- Updated `ace-task list` empty-result rendering to always append the stats footer, matching non-empty output and `ace-idea` behavior.

## [0.31.0] - 2026-03-24

### Fixed
- Fixed stale `--fix` and `--fix-with-agent` flag references in README to match actual `--auto-fix` and `--auto-fix-with-agent` CLI flags.
- Corrected skill count in handbook reference from 12 to 10 (actual shipped count).
- Aligned README tagline with gemspec summary (removed `(specs)` parenthetical, consistent em-dash).

### Changed
- Reworked demo tape to remove shell piping anti-pattern and add `status` and `doctor` scene coverage.
- Added fixture task seed data for predictable sandbox-based demo recordings.

## [0.30.7] - 2026-03-23

### Changed
- Refreshed package README layout, quick-link navigation, and section flow to align with the current package pattern.

## [0.30.6] - 2026-03-22

### Changed
- Updated the getting-started demo to capture and reuse runtime task IDs instead of hard-coded `001` references for show/update steps.
- Removed unconditional `git-init` setup from the demo flow to align with retrospective guidance for fixture-based sandbox setup.

## [0.30.5] - 2026-03-22

### Added
- Added `docs/demo/ace-task-getting-started.tape.yml` to provide a controlled YAML demo scenario for end-to-end sandboxed recording via `ace-demo`.

### Technical
- Added task demo fixture config at `docs/demo/fixtures/.ace/task/config.yml` for sandbox setup portability in YAML-driven recordings.

## [0.30.4] - 2026-03-22

### Changed
- Added an explicit plan retrieval guard in the task work workflow: prefer path-mode `ace-task plan <ref>`, and use a 3-minute fallback strategy when `--content` stalls.

### Technical
- Documented automation guidance in usage docs to prefer path output over inline `--content` for stable agent execution.

## [0.30.3] - 2026-03-22

### Changed
- Add `create-retro` to the work-on-task fork sub-steps, so each forked task implementation captures a retrospective before completing.

## [0.30.2] - 2026-03-21

### Fixed
- Restored the historical release entries removed during the documentation sweep so the package changelog again preserves prior release traceability.

### Technical
- Removed stale projected provider skill wrappers for retired `as-task-reorganize` and `as-task-improve-coverage` task skills.

## [0.30.1] - 2026-03-21

### Changed
- Consolidated dedicated hierarchy move/reparent workflows in `task/update` and removed the deprecated `task/reorganize` workflow and skill.
- Migrated coverage workflow ownership from task to test by removing `task-improve-coverage` and routing coverage planning to the test domain.

### Technical
- Removed stale references to retired task coverage/reorganize workflows and updated task discovery/update workflow guidance.

## [0.30.0] - 2026-03-21

### Changed
- Added initial `ace-task` TS-format smoke E2E coverage at `test/e2e/TS-TASK-001-core-cli-smoke` with runner/verifier goal contracts for help survey, create/show/list lifecycle, archive updates, and doctor health/error transitions.
- Added an E2E Decision Record documenting ADD/SKIP value-gate outcomes with unit-coverage evidence for `create`, `update`, `doctor`, and `plan` command suites.

## [0.29.2] - 2026-03-18

### Changed
- Updated workflow frontmatter key from `sub-phases` to `sub-steps` in task/work workflow to align with ace-assign step terminology
- Updated prose references from "phase" to "step" in workflow instructions

## [0.29.1] - 2026-03-18

### Changed
- Migrated CLI namespace from `Ace::Core::CLI::*` to `Ace::Support::Cli::*` (ace-support-cli is now the canonical home for CLI infrastructure).

## [0.29.0] - 2026-03-18

### Changed
- Removed legacy backward-compatibility behavior as part of the 0.10 cleanup release.

## [0.28.8] - 2026-03-18

### Changed
- Clarified that task-planning Claude native `--permission-mode plan` configuration is workflow-specific and not equivalent to the shared `ace-llm` `@ro` execution preset.

## [0.28.7] - 2026-03-15

### Changed
- Migrated CLI framework from dry-cli to ace-support-cli

## [0.28.6] - 2026-03-13

### Changed
- Clarified draft task handling in `task/work` workflow for unattended/fork contexts — the assignment creation layer is now responsible for blocking draft tasks before they reach the workflow.

## [0.28.5] - 2026-03-13

### Technical
- Updated canonical task skills to support unified skill + workflow execution patterns.

## [0.28.4] - 2026-03-13

### Changed
- Updated canonical task, bug, docs, retro, idea, and test skills to explicitly run bundled workflows in the current project and execute them end-to-end.

## [0.28.3] - 2026-03-13

### Changed
- Removed the Codex-specific delegated execution metadata from the canonical `as-task-finder` and `as-task-work` skills so provider projections now inherit the canonical skill body unchanged.

## [0.28.2] - 2026-03-12

### Fixed
- Restored the Codex model override on the canonical `as-task-work` skill so the generated Codex projection uses `gpt-5.3-codex-spark` consistently with the other fork-context skills.

## [0.28.1] - 2026-03-12

### Changed
- Updated task and bug workflow guidance to reference bundle-first follow-up workflows and current canonical handbook path examples.

## [0.28.0] - 2026-03-12

### Added
- Added Codex-specific delegated execution metadata to the canonical `as-release-navigator` and `as-task-finder` skills so the generated Codex skills run in fork context on `gpt-5.3-codex-spark`.

## [0.27.1] - 2026-03-12

### Fixed
- Removed the mistaken provider-specific model override from the canonical `as-task-work` skill so task work projections keep their intended shared metadata.

## [0.27.0] - 2026-03-10

### Added
- Added canonical handbook-owned release navigator and task finder skills with package workflows for release/task discovery.

## [0.26.1] - 2026-03-10

### Fixed
- Added missing canonical `# bundle:` and `# agent:` metadata to migrated task workflow skills so they pass the strict `SKILL.md` schema introduced with typed canonical skills.

## [0.26.0] - 2026-03-09

### Added
- Added canonical workflow skills for migrated task-domain capabilities under `handbook/skills/`, including bug/docs/idea/retro/task/test flows (`as-bug-*`, `as-docs-update-*`, `as-idea-*`, `as-retro-*`, `as-task-*`, `as-test-*`).

### Changed
- Expanded `skill://` canonical discovery coverage for `ace-task` from a single seed skill to a broader typed workflow set.

## [0.25.0] - 2026-03-09

### Added
- Marked `as-task-plan` skill as assign-capable with `assign.source` metadata

## [0.24.0] - 2026-03-09

### Added
- Added `skill-sources` gem defaults registration at `.ace-defaults/nav/protocols/skill-sources/ace-task.yml` so `skill://` can discover canonical `handbook/skills` entries from `ace-task`.

## [0.23.0] - 2026-03-09

### Added
- Added canonical workflow skill example at `handbook/skills/as-task-plan/SKILL.md` with execution binding to `wfi://task/plan`.

## [0.22.2] - 2026-03-08

### Technical
- Updated project-management and roadmap handbook references to use the canonical `release/publish` workflow name and `wfi://release/publish` URI.

## [0.22.1] - 2026-03-08

### Fixed
- Removed stale `task.plan.cli_args` provider mapping from `ace-task plan`; model selection now relies on `provider:model@preset` directly.

## [0.22.0] - 2026-03-08

### Changed
- Remove hardcoded `providers.cli_args` config; use ace-llm `@preset` suffixes for provider permission flags

## [0.21.0] - 2026-03-07

### Added
- `task/work` workflow sub-phase sequence now includes `pre-commit-review` between `work-on-task` and `verify-test`, enabling native client review gate in forked subtree assignments.

## [0.20.7] - 2026-03-05

### Fixed
- Fixed incorrect `ace-idea move` command in task/draft workflow; replaced non-existent `ace-idea move <id> --to archive` with correct `ace-idea update <id> --set status=done --move-to archive`

## [0.20.6] - 2026-03-05

### Added
- `create` command now accepts `--status` (`-s`) flag to set initial task status (draft, pending, blocked, etc.) with validation against allowed statuses.
- `create` command now accepts `--estimate` (`-e`) flag to set effort estimate (e.g. TBD, 2h, 1d) in frontmatter.
- `estimate:` parameter threaded through `TaskCreator`, `SubtaskCreator`, `TaskManager`, and `TaskFrontmatterDefaults`.

## [0.20.5] - 2026-03-05

### Fixed
- Fixed task loading by requiring the task model before loading task metadata, which restores task-aware worktree and subtask discovery in mixed fixture formats.

## [0.20.4] - 2026-03-05

### Fixed
- Fixed task loading by explicitly requiring `Ace::Task::Atoms::TaskFilePattern` before lookup, restoring task-aware worktree and subtask discovery in mixed fixture formats.

## [0.20.3] - 2026-03-05

### Fixed
- `update --move-to archive` now handles subtasks safely: it soft-skips direct subtask archive when sibling subtasks are not all terminal, and archives the parent task folder when all subtasks are terminal.
- `doctor --auto-fix` archive moves now use standard archive partition routing and no longer strand subtask folders at archive partition root.
- `doctor --auto-fix` now skips unsafe subtask archive moves when sibling subtasks are not all terminal.

### Changed
- `update` command now prints informational notes for soft-skipped subtask archive requests and automatic parent archive behavior.
- Added regression coverage for subtask archive workflow in `TaskManager`, `update` CLI command, and `TaskDoctorFixer`.

## [0.20.2] - 2026-03-04

### Fixed
- Updated doctor CLI tests to match `provider_cli_args` method signature (`provider_model, cli_args_map, config`), resolving test failure after runtime signature expansion.

## [0.20.1] - 2026-03-04

### Fixed
- Restored backward-compatible `doctor_cli_args` fallback for doctor CLI argument migration from `task.doctor.cli_args`.

### Changed
- Preserved compatibility alias expansion for codex defaults (`full-auto`, `dangerously-bypass-approvals-and-sandbox`) when normalizing provider CLI args.
- Retained `required_cli_args` string compatibility while adding normalized array-oriented handling in `CliProviderAdapter`.

## [0.20.0] - 2026-03-04

### Changed
- Renamed doctor agent CLI argument config from `doctor_cli_args` to nested `doctor.cli_args`.
- Converted provider CLI args in `task.doctor.cli_args` and `task.plan.cli_args` to YAML arrays.
- Updated doctor command reads to use `config.dig("task", "doctor", "cli_args")` and preserved fallback behavior.
- Updated default plan CLI args to nested array format.

## [0.19.1] - 2026-03-04

### Fixed
- Bug workflow instructions corrected to short-name path convention (`.ace-local/task/bug-analysis/` not `.ace-local/ace-task/bug-analysis/`)

## [0.19.0] - 2026-03-04

### Changed
- Default plan cache directory migrated from `.cache/ace-task` to `.ace-local/task`

## [0.18.4] - 2026-03-04

### Fixed
- `TaskPlanGenerator` file-based prompt tests now create a minimal local `project` preset fixture so `ace-bundle` section preset resolution works in temp-directory test environments.
- `Doctor#provider_cli_args` now checks direct provider prefixes (`provider:model`) before parser fallback, restoring expected CLI-arg mapping behavior for provider aliases in tests and runtime.

## [0.18.3] - 2026-03-04

### Added
- Plan config key `task.plan.cli_args` for strict per-provider CLI argument passthrough during `ace-task plan` generation.

### Changed
- `TaskPlanPromptBuilder` now composes system prompts via section-based `ace-bundle` config using `base: tmpl://agent/plan-mode`, `workflow` (`wfi://task/plan`), `project_context` (`presets: [project]`), and repeated `repeat_instruction` guard section.
- `ace-task plan` now resolves provider-specific CLI args from `task.plan.cli_args` and passes them to `ace-llm` query calls.
- Strengthen planning prompt contracts in `tmpl://agent/plan-mode` and `wfi://task/plan` to require structured plan headings and reject permission/status-only output.

## [0.18.2] - 2026-03-04

### Fixed
- Prompt builder now fails fast on `ace-bundle` errors instead of silently degrading
- `fresh_context_files?` now returns true for empty context files, preventing unnecessary plan regeneration
- `build_unique_plan_path` uses current timestamp with collision suffix instead of future timestamps
- Squashed phantom intermediate CHANGELOG versions (0.15.1–0.18.0) into single 0.18.1 entry

## [0.18.1] - 2026-03-04

### Added
- `plan` CLI command: `ace-task plan <ref>` resolves a cached implementation plan or generates one when missing/stale
- `TaskPlanCache` molecule for plan artifact management under `.cache/ace-task/{task-id}/`, with latest-pointer fallback and freshness checks
- `TaskPlanGenerator` molecule for LLM-backed plan generation with `--model` override support
- `TaskPlanPromptBuilder` with file-based debugging and config file generation for prompt introspection
- Cache artifact contract for plan output (`{b36ts}-plan.md`, `latest-plan.md`, `latest-plan.meta.yml`)
- Anchored checklist template with stable step IDs, `path:line` anchors, dependencies, and verification commands
- New defaults key `task.plan.model` in `.ace-defaults/task/config.yml`
- Vertical slicing specs and modernized priority indicators (single glyph for critical)
- Dual-slug naming (folder context slug + file action slug) and short ID resolution
- Colored status symbols and global folder statistics to list output
- Execution Context as required section in plan output

### Changed
- Work workflow rewritten: plan-first execution with sub-phases `onboard-base → onboard → task-load → plan-task → work-on-task`
- Planning workflow transitioned to inline reporting contract (no file writes)
- Default plan model set to claude:opus
- Cache directory renamed from `.cache/task/` to `.cache/ace-task/` for consistency
- Narrowed exception rescue in `TaskPlanGenerator` to specific runtime/IO exceptions
- Extracted shared `PathUtils.relative_path` module from duplicated code
- Plan template verification commands use bare `ace-test`/`ace-lint` (removed `mise exec --` prefix)

### Fixed
- Draft workflow: corrected stale idea archive reference to use `ace-idea move` command
- Work workflow: clarified checkbox tracking with `path:line` anchor mapping to Success Criteria / Deliverables
- Bounded `build_unique_plan_path` loop with MAX_UNIQUE_ATTEMPTS guard to prevent infinite spin

### Removed
- Batch workflow instructions (consolidated into main workflows)

## [0.15.0] - 2026-03-03

### Added
- Short subtask folder names: subtask folders now use `{char}-{slug}` format (e.g., `0-setup-db`) instead of `{full_id}-{slug}` (e.g., `8pp.t.q7w.0-setup-db`), reducing path duplication while preserving full ID in spec filenames
- Backward-compatible dual-format scanning: all scanning code (`SubtaskCreator`, `TaskLoader`, `TaskScanner`, `TaskResolver`, `TaskReparenter`) recognizes both new and legacy subtask folder formats

### Fixed
- `TaskReparenter#convert_to_orchestrator`: fixed hardcoded `.a` subtask char to use `SUBTASK_CHARS[0]` (`"0"`), matching the 0-9 then a-z allocation order

## [0.14.1] - 2026-03-03

### Changed
- Config: replaced `special_folders` map with `special_folder_prefix: "_"` (prefix-based detection replaces hardcoded folder list)

## [0.14.0] - 2026-03-03

### Added
- `SubtaskCreator`: dual-slug naming — folder slug (5 words) and file slug (7 words), matching `TaskCreator` convention
- `TaskResolver`: short subtask ID resolution — `q7w.a` and `t.q7w.a` patterns now resolve to full subtask IDs

### Fixed
- `TaskReparenter` test: corrected expected first subtask char from `.a` to `.0` (base36 sequence starts at 0)
- `TaskManager` tests: corrected expected subtask char assertions to match 0-9 then a-z allocation order

## [0.13.0] - 2026-03-03

### Added
- `TaskCreator`: dual-slug support — folder slug (3-5 words, context) and file slug (4-7 words, action)
- `TaskValidationRules`: `MAX_TITLE_LENGTH = 80` constant
- `TaskFrontmatterValidator`: warning when title exceeds 80 characters
- Draft workflow: task naming convention guidelines (folder vs file slug rules)
- Review workflow: title length, folder slug, file slug, and slug repetition checklist items

### Changed
- `TaskCreator`: replaced `generate_slug` with `generate_folder_slug` (5-word limit) and `generate_file_slug` (7-word limit)
- `TaskCreator`: `generate_llm_slugs` now returns both folder and file slugs
- `SubtaskCreator`: slug generation uses 7-word limit instead of 40-char truncation

## [0.12.3] - 2026-03-03

### Fixed
- Subtask character allocation now follows base36 order (0-9 before a-z) matching Ruby's `to_s(36)`, ensuring correct lexicographic sorting

## [0.12.2] - 2026-03-03

### Changed
- Critical priority uses single `▲` glyph (same as high), distinguished only by red color — consistent column alignment

## [0.12.1] - 2026-03-03

### Changed
- Priority labels replaced: `‼`/`!`/`↓` → `▲▲`/`▲`/`▼` (arrow glyphs); critical is red, low is dimmed
- Subtask indicator changed from `+N` to `›N` and moved right after title (before tags/folder)
- List items: ID, tags, folder, and subtask count are dimmed for visual contrast with title
- `list --help` legend updated with priority and subtask reference

## [0.12.0] - 2026-03-03

### Added
- Colored status symbols in list output: pending (default), draft (cyan), in-progress (yellow), done (green), blocked (red), skipped/cancelled (dim) — TTY-aware, no color when piped
- `last_folder_counts` on `TaskScanner` and `TaskManager`: exposes per-folder item counts from the full scan for use in stats line
- `list --help` status legend with ANSI colors matching list output

### Changed
- `format_list` and `format_stats_line` accept `global_folder_stats:` parameter, always showing folder breakdown in stats line even when viewing a filtered subset (e.g. `--in next`)
- Status legend order in `list --help` reflects lifecycle: draft → pending → in-progress → done

## [0.11.0] - 2026-03-02

### Added
- Smart auto-sort: `list` command now sorts by computed score (priority × 100 + age, with in-progress boost and blocked penalty) by default
- `--sort` option on `list` command: choose sort order — `smart` (default), `id`, `priority`, `created`
- `--position` option on `update` command: pin tasks in sort order using B36TS values — `first`, `last`, `after:<ref>`, `before:<ref>`
- Pinned tasks (with `position` frontmatter field) always sort before auto-sorted tasks
- `status` command up-next section now uses smart sort instead of chronological ID sort
- Remove position pin with `--remove position` to return task to auto-sort

## [0.10.0] - 2026-03-02

### Added
- `--move-to` / `-m` option on `update` command: relocate task to a special folder (archive, maybe, anytime) or back to root (next/root//)
- `--move-as-child-of` option on `update` command: reparent tasks — "none" promotes subtask to standalone, "self" converts to orchestrator, `<ref>` demotes to subtask of another task
- `TaskReparenter` molecule: handles promote, orchestrator conversion, and demote operations with ID reassignment and frontmatter updates
- Auto-archive hook: when all subtasks in a parent directory reach terminal status (done/skipped/blocked), the parent folder auto-moves to archive

### Changed
- `update` command now accepts `--move-to` alone (no `--set` required), replacing the standalone `move` command

### Removed
- Standalone `move` command — use `update --move-to` instead
- `TaskManager#move` method — use `TaskManager#update(move_to:)` instead

## [0.9.0] - 2026-03-02

### Added
- `--git-commit` / `--gc` flag on `create`, `update`, and `move` commands to auto-commit changes via `ace-git-commit`

## [0.8.0] - 2026-03-02

### Added
- `status` CLI command showing up-next tasks, summary stats, and recently completed tasks
- `--up-next-limit` and `--recently-done-limit` options for status command (configurable via config.yml)
- `TaskDisplayFormatter.format_status` and `format_status_line` class methods for status overview rendering
- Config defaults: `status: { up_next_limit: 3, recently_done_limit: 9 }`

## [0.7.0] - 2026-03-02

### Added
- `TaskScanner#last_scan_total` exposes total item count before folder filtering
- `TaskManager#last_list_total` exposes total item count for "X of Y" stats display
- `TaskDisplayFormatter.format_list` and `format_stats_line` accept `total_count:` parameter
- CLI list command passes total count through to formatter for contextual stats

## [0.6.0] - 2026-03-02

### Added
- `TaskDisplayFormatter.format_stats_line` for generating stats summary (e.g., "Tasks: ○ 2 | ▶ 1 | ✓ 5 • 8 total • 63% complete")
- `format_list` now appends a stats summary line after the item list (omitted for empty lists)

## [0.5.0] - 2026-03-02

### Added
- `TaskScanner#scan_in_folder` method with virtual filter support ("next" for root-only, "all" for everything)

### Changed
- `TaskManager#list` defaults to `in_folder: "next"` — shows only root tasks by default (excludes _archive, _maybe, etc.)
- Use `--in all` to see all tasks including special folders (previous default behavior)
- Remove `next: _next` from default config special folder mappings

## [0.4.3] - 2026-03-01

### Changed
- Remove dead --tree conditional branch in show command

## [0.4.2] - 2026-03-01

### Fixed
- Add ace-support-markdown as runtime dependency in gemspec
- TaskDoctorFixer: log exception class and message in rescue blocks instead of silently swallowing
- TaskDoctorFixer: validate backup file extension before deletion in fix_stale_backup

## [0.4.1] - 2026-03-01

### Fixed
- Doctor command: soft-require ace/llm instead of hard top-level require (prevents LoadError without ace-llm)
- TaskDoctorFixer: add missing require_relative for TaskScanner
- Gemspec: include handbook/**/* in spec.files

## [0.4.0] - 2026-03-01

### Added
- `doctor` CLI command with health checks for tasks: structure validation, frontmatter validation, scope/status consistency
- `TaskValidationRules` atom defining valid statuses, terminal statuses, required fields, and scope rules
- `TaskStructureValidator` molecule checking folder naming (`{xxx.t.yyy}-{slug}`), spec files, stale backups, empty directories
- `TaskFrontmatterValidator` molecule validating delimiters, YAML parsing, required fields, field values, recommended fields
- `TaskDoctorReporter` molecule formatting results for terminal, JSON, and summary output with health score
- `TaskDoctorFixer` molecule auto-fixing 15+ issue patterns with dry-run support
- `TaskDoctor` organism orchestrating all checks with configurable check types
- Doctor flags: `--auto-fix`, `--auto-fix-with-agent`, `--check`, `--json`, `--verbose`, `--dry-run`, `--errors-only`, `--quiet`, `--model`, `--no-color`
- Config keys `doctor_agent_model` and `doctor_cli_args` in `.ace-defaults/task/config.yml`

## [0.3.0] - 2026-03-01

### Added
- `list` CLI command with `--status`, `--tags`, `--in`, `--root`, `--filter` options
- `move` CLI command with `--to` option for relocating tasks to special folders or root
- `update` CLI command with `--set`, `--add`, `--remove` for frontmatter field updates (comma-separated for multiple)
- `--priority`, `--tags`, `--child-of`, `--in` options on `create` command
- `--tree` output mode on `show` command
- `show` command now uses `TaskDisplayFormatter` for formatted output with status symbols
- Handbook migration: 17 task workflow instructions, 2 bug workflow instructions, 9 templates, and 3 guides moved from ace-taskflow

### Fixed
- `TaskManager#list` now normalizes folder names (e.g., "maybe" → "_maybe") before filtering

## [0.2.0] - 2026-03-01

### Added
- `TaskDisplayFormatter` molecule for terminal output formatting with status symbols and subtask tree display
- `TaskManager` organism orchestrating all task CRUD operations (create, show, list, update, move, create_subtask)
- `SubtaskCreator` molecule with sequential char allocation (a-z then 0-9, max 36)
- `TaskFilePattern` atom with glob patterns and primary vs subtask file detection
- `TaskFrontmatterDefaults` atom for building default frontmatter hashes

### Changed
- `Task` model expanded with priority, estimate, dependencies, tags, subtasks, parent_id fields
- `TaskScanner` expanded with subtask exclusion from primary scan and `scan_subtasks` method
- `TaskResolver` expanded with subtask reference resolution (`xxx.t.yyy.a`)
- `TaskLoader` expanded with subtask detection, parent_id population, and full field loading
- `TaskCreator` expanded with LLM slug generation, priority/tags/dependencies support

## [0.1.0] - 2026-03-01

### Added
- Initial gem scaffold with B36TS-based task ID format (`xxx.t.yyy`)
- `TaskIdFormatter` atom wrapping `ItemIdFormatter` with `.t.` type marker
- `TaskCreator` molecule for creating tasks with folder and spec file
- `TaskLoader` molecule for loading a single task from directory
- `TaskScanner` molecule wrapping `DirectoryScanner` with task-format ID extractor
- `TaskResolver` molecule wrapping `ShortcutResolver` with `full_id_length: 9`
- `TaskConfigLoader` molecule for configuration cascade
- `Task` model as value object
- Minimal CLI with `create` and `show` commands
