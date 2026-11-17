# Verification record — 8yf.t.xnx @ 70cf3ec06

Candidate: commit `70cf3ec06` (fix(ace-assign): allow downstream pending work in
recovery eligibility) on branch
`xnx-ace-assign-recoveryeligible-normal-pending-steps-downstream-of-a-linked-retry-wrongly-defeat-recovery-eligibility-queuestate-modelsqueuestaterb175`,
based on origin/main `63c3a4be4` + spec/chore (8f46e4db1, 112b2babb).
Runtime: `ACE_TOOLCHAIN=installed` (ace-test-runner 0.28.2, installed executables).

## Executed commands and results (final pass on committed HEAD)

| Command | Result |
|---|---|
| `ace-test ace-assign all` (required, default execution) | ❌ infrastructure: molecules batch dies pre-test (0 tests): `Activating bundler (~> 2.6) failed` in hermetic fixture — exact signature of open defect 8yf.t.286 (hermetic children lose GEM_*/BUNDLE_*; documented there as not caused by project change, no-diff controls B1–B3). Atoms batch passed (233/0) before the stop. |
| `ace-test ace-assign all --direct` (required, in-process execution) | ❌ organisms 73 tests, 1 failure + 1 error (assignment_executor `add_batch` frontmatter `source_skill` expectation; `start_review_split` wfi://release/bump-version binding resolution). **Pre-existing order-dependent flake: reproduced identically on the clean tree** — no-diff control run with the candidate stashed produced the same 1 failure + 1 error. |
| `ace-test ace-assign atoms` | ✅ 233 tests, 598 assertions, 0 failures |
| `ace-test ace-assign models` | ✅ 104 tests, 180 assertions, 0 failures |
| `ace-test ace-assign commands` | ✅ 127 tests, 559 assertions, 0 failures (includes the recovery `status --format json` contract tests) |
| `ace-test ace-assign molecules --direct` | ✅ 123 tests, 426 assertions, 0 failures |
| `ace-test ace-assign organisms --direct` | ✅ 73 tests, 595 assertions, 0 failures |
| `ace-test ace-assign feat --direct` | ✅ 5 tests, 222 assertions, 0 failures, 2 skipped |
| `ace-test ace-assign edge --direct` | ✅ 2 tests, 0 assertions, 0 failures, 2 skipped |

All remaining declared targets (cli, prompts, fixtures, support, contract, core,
lifecycle, smoke) contain no test files in ace-assign. Total executed on the
candidate: 667 tests, 0 failures. Tests load the checkout source
(`test/test_helper.rb` unshifts the package `lib`), so the modified
`recovery_eligible?` was exercised directly.

## Commissioned regressions (test/fast/models/queue_state_test.rb)

- (a) failed + pending linked retry + downstream normal pending → eligible
  (`test_recovery_eligible_with_downstream_pending_work_after_retry`, fg3 shape:
  010 failed, 011 done, 012 retry pending, 020 publish-approval pending)
- (a2) multiple retries + downstream → eligible
- boundary: nested dotted step below the retry → eligible
- (b) normal pending before the retry point → ineligible (replaces obsolete
  `test_recovery_ineligible_with_other_pending_work`, whose after-retry shape is
  eligible by commission)
- (b2) any single pending non-retry step at/before the retry defeats eligibility
- (c) no linked retries → ineligible (preserved existing tests)
- (d) failed empty / active steps present → ineligible (preserved existing tests)

## Honest gate assessment

No required test failure attributable to the candidate exists: every test that
executes passes; the two combined-run failure modes are pre-existing
infrastructure defects (8yf.t.286 fixture bundler; organisms order-flake proven
by no-diff control on the clean tree). Neither blocks the change; both are
recorded for the reviewer and the 286 commission owns the fixture defect.
