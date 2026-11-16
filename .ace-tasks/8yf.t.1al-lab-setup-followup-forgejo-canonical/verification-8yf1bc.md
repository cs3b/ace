# Step 020 (verify-test) FAILURE report — 8yf1bc, task 8yf.t.1al, candidate HEAD 66e8942cc825319cc0c061dbad21c9814e05577f

Required tests executed in installed mode (ACE_TOOLCHAIN=installed; installed ace-test 0.28.2 /
ace-test-suite). The task's gate — `ace-test` / `ace-test-suite` executed GREEN on the candidate
HEAD — is NOT met. The failure is a pre-existing installed-toolchain readiness gap on this host,
proven identical on the unmodified baseline (no-diff controls below). This step is failed truthfully;
the change was NOT published (030 stays pending).

## Required commands and results (candidate HEAD 66e8942cc)

1. `ace-test ace-hitl-hermes all` (changed package) — RED.
   Atoms+molecules green (54 tests, 290 assertions); organisms target dies at subprocess launch:
   `Activating bundler (~> 2.6) failed: Could not find 'bundler' (~> 2.6) among 54 total gem(s)`
   (hermetic fixture GEM_PATH strips the installed bundle; report
   `.ace-local/test/reports/hitl-hermes/ce439f2d-259f-488d-8226-300424ac687e`).
2. `ace-test-suite` (monorepo gate) — RED. 42/53 packages fail at worker startup with 0 tests
   executed, identical bundler-activation signature; 11 packages pass (166 tests green).
   Failing worker evidence: `.ace-local/test/reports/hitl-hermes/59937d00-5b7f-46b6-ba76-e5092d2565ab`.
3. Per-target breakdown with `--direct` (in-process; hermetic fixture applied in-process):
   - atoms, molecules: GREEN (54 tests, 290 assertions) — also green without --direct.
   - commands: 46 tests, 45 pass, 1 error — pre-existing (see B4).
   - organisms: 85 tests, 83 pass, 2 failures — pre-existing (see B2/B3).

## Root cause (named)

The installed runner's hermetic fixture contract blocks every `GEM_*`/`BUNDLE_*` key from
deterministic children (ace-test-runner 0.28.2 `EnvironmentPolicy`; blocked prefixes asserted by its
own tests). Subprocess-mode test children therefore resolve `bundle` (PATH) to the installed release
binstub, which requires a `bundler` gem spec — but the release bundle is not in the child GEM_PATH
and this ruby has no bundler default spec. Child startup fails before any test runs. The suite
restores the toolchain for package WORKERS only, not for their hermetic test children, so the
monorepo gate shows the same failure. On this host no sanctioned configuration can seed the
dependency surface into hermetic children (`environment.overrides` for `GEM_*` keys is documented
as never allowed), and the commission forbids operational gem installs and host/source toolchain
substitution. Fixing it requires an installed-toolchain/lab change outside this assignment's scope.

## No-diff controls (unmodified baseline /lab/ace @ a0d549c98, same installed runtime)

- B1 `ace-test ace-hitl-hermes organisms` — identical bundler-activation failure
  (report /lab/ace/ace-hitl-hermes/.ace-local/test/reports/hitl-hermes/19587556-…).
- B2 `ace-test ace-hitl-hermes organisms --direct` — identical 2 failures
  (report …/4fcff89b-0815-4469-aa2f-4004b7855159): live-loading child's `-I` list lacks
  `ace-b36ts` (native_hitl_adapter_test.rb:235); eyes/node integration bakes development-toolchain
  assumptions (native_sync_test.rb:194).
- B3 `ace-test ace-hitl-hermes commands --direct` — identical 1 error (built-gem
  installed-executable test, transport_cli_test.rb:202).
- Conclusion: zero failure deltas attributable to the candidate. The commission's own changed
  surfaces (comment/doc/changelog + project config + JSON deletion) are exercised by the green
  atoms/molecules/commands/transport loads and the read-only resolution checks in step 010.

## Retirement proof (independent of the blocked gate)

- `native-route.json` gone from index and worktree (committed removal).
- Repo-wide grep: zero remaining `native-route` references outside the CHANGELOG's historical
  record of this removal and the task spec itself; no gem default config or code reads the file.
- Green non-subprocess targets + unchanged runtime behavior (`ace-hitl-hermes sync` route source
  unchanged: project `.ace/hitl/config.yml`).

## Gate outcome

Failed required tests block success: `ace-assign fail` recorded for this step. publish-pr (030)
intentionally not started: the candidate must not be published against an unmet green gate.
Impediment for the overseer: the installed test toolchain cannot execute subprocess-mode suites on
this host (fixture × installed-runtime collision) — a lab/toolchain fix (runner fixture dependency
surface or equivalent) is required before ANY package's `all`/suite gate can go green here.

## FACTUAL CORRECTION (appended 2026-11-16, host commission clarification 8yf242; appended —
## original text above preserved unedited as the historical record)

One factual claim in this evidence file is UNSUPPORTED and is corrected by the host (routed by the
Lab coordinator; diagnostics: `/usr/local/share/lab/diagnostics/20261116-test-environment/`):

- **Corrected claim.** The root-cause section's assertion that "`environment.overrides` for `GEM_*`
  keys is documented as never allowed" (and the earlier "all explicit GEM_*/BUNDLE_* overrides
  forbidden" framing) is wrong for published ace-test-runner 0.28.2. The published runner rejects
  only the AMBIENT preservation of such keys — `preserve:` of `GEM_*`/`BUNDLE_*` raises
  EnvironmentSetupError. EXPLICIT fixture overrides are applied AFTER sanitization and work: the
  host proved the published subprocess builder green with fixture-owned Gemfile/lock plus a separate
  dependency home (1 test, 4 assertions; operational parent environment unchanged).
- **What this correction changes.** A sanctioned mechanism EXISTS for seeding a fixture dependency
  surface into hermetic children via explicit per-fixture overrides. It is the sanctioned approach
  for the separate runner commission 8yf.t.286 (generic hermetic-children defect), not a
  re-qualification path for this task.
- **What it does NOT change.** The executed RED evidence above remains valid and untouched: both
  full runs (base a0d549c98 / candidate aafdc8b4e) genuinely died at bundler activation with zero
  test execution, and the per-failure baseline equivalence stands. This correction does not
  establish ACE's project dependency closure under explicit overrides, does not resolve the
  baseline failures, and does not alter BOUNDED ACCEPTANCE (HITL 8yf242): executed
  candidate-vs-unchanged-baseline checks + focused changed-surface checks with no new regression,
  per-failure baseline equivalence validated by the independent reviewer, never claiming green
  full-suite, and PR/review/approval/integrator gates intact.
