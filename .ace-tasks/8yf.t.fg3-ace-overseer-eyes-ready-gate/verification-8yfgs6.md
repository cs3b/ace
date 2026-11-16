# Verification — 8yf.t.fg3 (worker, assignment 8yfgs6)

Tested HEAD: `8ac5c8c7f` (fix commit; branch tip = tested content, clean tree).
Parent: `59904a1b9` merge(origin/main) — brought the eyes feature source (ace-overseer 0.31.3) onto the task branch; the original bookkeeping base predated the feature and lacked `eyes_evidence.rb` entirely.

Toolchain: `ACE_TOOLCHAIN=installed` — installed `ace-test` only; no checkout binstubs, no `bundle exec`.

## Commands executed and results

1. `ace-test ace-overseer test/fast/molecules/eyes_evidence_test.rb`
   → ✅ 14 tests, 29 assertions, 0 failures, 0 errors.
   Includes the new commissioned regressions:
   - `test_a_wake_injected_before_the_first_assistant_completion_still_passes_with_recovery` (task reproduction: wake before first stop + later completed turn + current-binding healthy snapshots → ready)
   - `test_a_wake_before_the_first_completion_refuses_without_a_later_completed_turn` (fail-closed without the later completed turn; assistant error after the wake stays refused)
   - `test_an_intervening_user_turn_requires_a_later_completed_turn_and_current_binding_snapshot`
   - retained: `test_a_user_turn_before_initial_eyes_evidence_is_not_initialization_proof` (still refutes)

2. `ace-test ace-overseer fast --direct`
   → 345 tests: 340 pass, 2 failures + 3 errors.

3. `ace-test ace-overseer feat --direct`
   → ✅ 10 tests, 67 assertions, 0 failures, 0 errors.

## Required-scope note (pre-existing environment defect, not this change)

The default batch mode `ace-test ace-overseer all` (subprocess workers) cannot execute on this host: the hermetic fixture strips `GEM_*`/`BUNDLE_*`, children resolve the operational `bundle` binstub, and bundler activation fails before any test runs (0 tests executed). This is the known generic runner defect commissioned separately as **8yf.t.286** (queued, not dispatched; its record notes "per-target `--direct` runs are green where the fixture is applied in-process" as the interim). Reproduced identically on the clean baseline worktree `ace-t.3ew` (no-diff control): same startup failure.

Baseline equivalence (no-new-regression, per 8yf.t.1al precedent): `fast --direct` on clean `ace-t.3ew` = 342 tests, 337 pass, 2F+3E; candidate `8ac5c8c7f` = 345 tests (+3 from this change's suite), 340 pass, 2F+3E. The failing/erroring set is IDENTICAL on both heads, all in the bundler-activation family:

- `InstalledWorkflowResolutionTest#test_clean_consumer_resolves_overseer_workflow_from_installed_package` (failure)
- `InstalledWorkflowResolutionTest#test_consumer_without_package_registration_fails_both_probes_despite_retained_workflow` (failure)
- `ProjectBundleTest#test_auto_mode_preserves_project_path_dependencies` (error)
- `ProjectBundleTest#test_child_binstub_can_choose_its_own_explicit_toolchain_policy` (error)
- `ProjectBundleTest#test_projects_execute_their_own_locked_installed_gems_in_separate_processes` (error)

All five spawn children that require `bundler/setup` and fail on fixture `GEM_PATH`; none touch eyes readiness. Zero new regressions from this change; all eyes-related suites green.

## Acceptance mapping

- Reproduction: session branch with wake-before-first-stop — fixed validator accepts with a later completed turn + current-binding healthy snapshot (test 1), still refuses without one (test 2). ✔
- Regression: clean first turn and wake-after-completed-turn shapes keep passing (pre-existing tests green); assistant-error rejection retained; fail-closed retained. ✔
- Full 3/2/10 + formal approval: downstream reviewer/integrator commissions (not the worker step).
