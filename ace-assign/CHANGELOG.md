# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Project model policy at fork execution (`Molecules::ForkPolicy`, reading `llm.policy` through ace-llm `ModelPolicy`): `fork-run` and `ForkSessionLauncher` refuse, before any query or interactive command is built and before the subtree is marked active, a provider that is not the policy model (including role fallback candidates) or an enabled fallback, and — under `planning: inline` — a planner subtree (`as-task-plan`, `wfi://task/plan`, a `plan-task` step). Without a declared policy nothing is enforced.

## [0.75.0] - 2026-12-26

### Added

- [Resume from a pinned assignment and inspect reports on demand](migrations/8zpved-resume-evidence.md) with `status --mode resume` and `step NUMBER --report`. The driver loads parallel work instructions separately.

## [0.74.6] - 2026-12-26

### Changed

- [Check selective context across assignment steps](migrations/8zppay-selective-context.md).

## [0.74.5] - 2026-12-26

### Changed

- Inspect mapped pending tasks before expanding legacy presets. Preserve protected access and explicit project context.

## [0.74.4] - 2026-12-20

### Changed

- Ship timestamped advice while preserving existing review history.

## [0.74.3] - 2026-12-19

### Changed

- Use `ace-bundle ~> 0.47.0` so projects can review a proposed context map alongside their existing assignments. Named presets and running steps keep their behavior.

## [0.74.2] - 2026-12-19

### Technical

- Include [Recover interrupted assignment steps](migrations/8zimby-baseline.md) in the gem for existing projects.

## [0.74.1] - 2026-12-18

### Changed

- Require `ace-bundle ~> 0.46.0` so assignments can use the project map through the updated onboarding workflow. Existing named presets remain available.

## [0.74.0] - 2026-12-18

### Fixed

- Publish the report before completing a step. Repeating a verified finish for the same assignment, step and report body preserves its evidence and completes only eligible ancestors.
- Block redispatch on interrupted or unverifiable evidence. Keep unreadable assignments visible as stalled during discovery without blocking healthy assignments.
- Retry the most recent failed attempt within the same parent. A verified final report resolves the chain in status and fork completion while preserving each failure.
- Keep unnumbered pending scratch files visible in status and exclude them from dispatch. Interrupted finishes block managed recovery.

### Added

- Status JSON exposes `interrupted_steps`, `unresolved_failures` and per-step `retry_of`. List JSON identifies unreadable assignments with `read_error`.

## [0.73.5] - 2026-11-17

### Fixed

- Managed-recovery eligibility (`QueueState#recovery_eligible?` and the `recovery` field of `ace-assign status --format json`) no longer requires every pending step to be a linked retry: a failed assignment with a pending linked retry stays recovery-eligible when every other pending step sorts strictly after the first pending linked retry in step-sequence order — downstream steps (e.g. a publish-approval gate) are legitimately gated behind the retried work and do not defeat recovery. Pending work that is not a linked retry — including an unlinked retry of a done step — sorting at or before the retry point still defeats eligibility, and failed history, active-step exclusion, and the required pending linked retry are unchanged. That step-sequence ordering uses the canonical `Atoms::StepSorter` numeric order — the same order the queue scanner establishes — so verbatim unpadded job.yaml numbers (e.g. `"10"`) compare correctly against padded retry numbers (e.g. `"040"`) instead of raw String ordering misclassifying earlier work as downstream.
- `QueueState#recovery_eligible?` and the `recovery` field of `ace-assign status --format json` no longer crash with `NoMethodError` when a pending step has no step number (operator-created unnumbered `*.st.md` strays scan in with `number: nil`; review finding 8yfzdwqm): unorderable steps are excluded from the retry-boundary comparison — they neither establish nor defeat eligibility, the first-retry anchor is chosen among numbered linked retries only, a failed assignment with a pending linked retry stays recovery-eligible with a stray present, and pending non-retry work at or before the retry point still defeats eligibility.

## [0.73.4] - 2026-11-16

### Fixed

- A terminal aggregate containing failed steps now reports the `failed` assignment state instead of `completed`, so an unsuccessful leg can never masquerade as a finished predecessor (terminal-failed assignments therefore reappear in `ace-assign list`, which hides completed work, and stay fail-closed non-prunable — `assignment still failed` — until recovered). Expose managed-recovery eligibility (failed state whose only pending steps are linked retries of failed steps — recovery is per-retry, so a second unresolved failure keeps the aggregate `failed` after one recovery run until it too is retried) through `QueueState#recovery_eligible?` and the `recovery` field of `ace-assign status --format json`; the compact status preview shows the failed history of a terminal failed aggregate. A recovered aggregate — every step terminal and every failed step holding a done linked retry — truthfully reports `completed` again (recovered-success exit; failed step rows stay failed), and `status --format json` steps now carry `added_by` for linkage verification. Under `status --scope`, the reported `state` and `recovery` reflect the scoped subtree (the endpoint's pre-existing scoped semantics). Retrying a retry is refused with the original step named, keeping retry linkage one-level by construction.

## [0.73.3] - 2026-11-12

### Fixed

- Allow exact step numbers with explicit assignment selection in start and finish, preserving subtree checks and avoiding accidental completion of another active step.

## [0.73.2] - 2026-11-10

### Fixed

- Expose assignment discovery through its owner API with per-project configuration and typed read errors.

## [0.73.1] - 2026-10-20

### Fixed
- Honor `ACE_TOOLCHAIN=installed` for published-gem execution and context propagation without source-runtime fallback; retain default auto development behavior.


## [0.73.0] - 2026-10-20

### Changed
- Drive workflow now requires re-reading active assignment state immediately before every `finish`/`fail` report, so reports cannot land on auto-advanced child steps in long-running forked subtrees.
- Verify-test-suite workflow documents the hermetic environment rule for forked drive sessions: verification must go through `ace-test`/`ace-test-suite`, whose environment policy drops ambient `ACE_*`/`LAB_*` fork-runtime configuration; manual env scrubbing and raw rake/bundle invocation inside forked subtrees are prohibited.

