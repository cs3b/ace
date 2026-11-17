# Step 010/020 worker record — 8yfv79, task 8yf.t.286, candidate HEAD 093e34e17

Implemented and verified on the installed runtime (ACE_TOOLCHAIN=installed; installed ace-test /
ace-test-suite 0.28.2 from release 63c3a4be418b9cae07decdad1ad4334640645a19). Product fix commit:
**093e34e17** (`fix(ace-test-runner): restore installed runtime surface in fixture env`).

## Defect (reproduced on baseline before any change)

Hermetic subprocess test children on the installed runtime die before the first test runs:
`Activating bundler (~> 2.6) failed: Could not find 'bundler' (~> 2.6) among 54 total gem(s)`
with `GEM_PATH=<fixture home>/.local/share/gem/ruby/3.4.0:/usr/lib/ruby/gems/3.4.0`.

Reproduced here on the untouched baseline:

- `ace-test ace-test-runner fast` (installed) — atoms target: 8/8 files all F, 0 tests executed
  (report `ace-test-runner/.ace-local/test/reports/test-runner/7ba6463f-…`).
- `ace-test-suite -c .ace-local/t286/suite-repro.yml` (ace-b36ts worker) — 0 tests, worker evidence
  `ace-b36ts/.ace-local/test/completions/2b7e006c-…json` carries the identical bundler-activation
  error; matches the 8yf224 signature.

Root cause chain (confirmed by direct reproduction of the child environment):

1. The hermetic contract correctly strips ambient `GEM_*`/`BUNDLE_*` from children (rejection of
   ambient preservation stands; explicit per-fixture overrides are allowed after sanitization per
   the host factual correction).
2. On the installed runtime the runner itself resolves gems through the release dependency home.
   Its children lost that surface entirely.
3. Package workers wrapped test children in `bundle exec` (CommandBuilder sees `bundle` on the
   preserved PATH). The release `bundle` binstub hijacks `BUNDLE_GEMFILE` to its own
   install-relative Gemfile and demands its pinned bundler version — impossible hermetically.

## Fix (candidate HEAD 093e34e17)

- `Molecules::FixtureEnvironment` — on an installed toolchain the published subprocess builder now
  restores the selected runtime surface (`ACE_TOOLCHAIN=installed`, `GEM_HOME`, `GEM_PATH`,
  runtime-leading `PATH`) as explicit overrides applied after sanitization; per-fixture
  configuration overrides stay more specific and win. Ambient preservation stays rejected.
- `Suite::ProcessMonitor#build_command` — installed-mode suite workers launch the installed
  RubyGems launcher (`Toolchain.executable("ace-test")`) instead of `ruby -rbundler/setup`, whose
  checkout-lockfile bundler pin cannot resolve hermetically. Development mode keeps Bundler's exec
  entry point.
- `Organisms::TestOrchestrator` — installed-mode subprocess test children run the interpreter
  directly (`bundler: false` CommandBuilder); their dependency surface is the restored runtime
  gem path. Development mode keeps the bundler bootstrap.

## Required checks executed (candidate HEAD 093e34e17, installed runtime)

1. `ace-test ace-test-runner test/feat/installed_runtime_subprocess_test.rb --direct` — GREEN.
   New end-to-end proof: loads this checkout's fixture contract, builds the hermetic environment
   in installed mode, and spawns a real subprocess test child (plain minitest). Child runs green,
   resolves `ace/support/cli/toolchain` from the restored `GEM_PATH`, stays on the installed
   toolchain, keeps fixture-owned HOME, and receives none of the poisoned ambient keys
   (`LAB_*`, `ACE_RUNTIME_*`, `ANTHROPIC_*`, `HTTP_PROXY`, `BUNDLE_GEMFILE`). This is the live
   subprocess evidence of the fix on this runtime; booting the candidate runner itself as ACE is
   refused by the installed toolchain's source guard (`Runner.verify_loaded!`), so full suite-level
   clearance stays release-train-bound (below).
2. Focused units for the changed behavior — GREEN:
   - `ace-test ace-test-runner test/fast/molecules/fixture_environment_test.rb
     test/fast/models/environment_policy_test.rb --direct` — 24 tests, 71 assertions,
     0 failures, 3 skipped. Skips are honest: in direct mode the booted published runner's
     definitions win (Ruby feature matching), so surface assertions target the checkout only where
     its definition is live; they run fully on development toolchains and in subprocess children.
   - `ace-test ace-test-runner test/feat/suite/process_monitor_test.rb --direct` — 7 tests,
     0 failures, 3 skipped (same definition-liveness gate). Includes the new installed-launcher
     command assertion.
3. No-regression comparison, feat target, `--direct`, reports under `/tmp/t286-reports-{base,cand}`:
   baseline (stashed worktree) 28 failures — candidate 28 failures — **sets identical, zero new
   failures**. All 28 are pre-existing installed-runtime baseline failures (fixture infrastructure
   needs `bundle install`/bundler in clean environments; absent on this runtime). This is the
   baseline-failure surface the commission directs to handle separately; it predates this task and
   upstream already carries the test-infrastructure counterpart (`cbc5b888a`) on origin/main.
4. Fast targets, `--direct` — atoms 47 ✓, models 23 ✓, organisms 5 ✓, commands 5 ✓, cli "no test
   files" (baseline-identical), molecules + fast_tests blocked by the pre-existing baseline
   `cannot load such file -- rake` (rake is a development dependency, not converged into the
   installed runtime) — baseline-identical, not caused by this change.
5. No-diff control (unrelated package): `ace-test ace-b36ts fast --direct` — 279 tests,
  1027 assertions, 0 failures — identical to the pre-change baseline run.
6. Suite startup signature: `ace-test-suite -c .ace-local/t286/suite-repro.yml` — unchanged from
   baseline (same bundler-activation worker evidence). Expected: the suite's package-worker
   machinery on this runtime is the published 0.28.2 gem; the candidate fix reaches that machinery
   only when the release train ships and installs it. "Suite no longer shows the bundler-activation
   startup failures" is therefore satisfied at source level (worker command + child surface) and
   verified here by the subprocess proof in (1); live suite clearance follows publication, per the
   standard PR/approval/integrator gates.

## Notes for reviewer/integrator

- This branch is based on the lab worktree main line, which predates origin/main's
  `acb22a288` (suite-worker runtime preservation, released in 0.28.2) and `cbc5b888a`
  (feat fixture dependency cache). This change re-implements the suite-worker runtime preservation
  in the sanctioned override shape and does not conflict with those commits' intent; reconcile at
  merge. Upstream's `test_installed_suite_worker_uses_selected_runtime_without_loading_project_gemfile`
  asserts that an inner fixture environment has NO `GEM_HOME` — the corrected contract
  (host factual correction on 8yf.t.1al) supersedes that assertion for children on installed
  runtimes and will need the same reconciliation there.
- Version bump intentionally left to the release train (CHANGELOG entry under [Unreleased]).
