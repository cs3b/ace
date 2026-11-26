# 8yp.t.isu — worker verification (assignment 8ypkha)

Worker: direct Herdr brief (Captain goal 8xd.t.w9b.7 bounded recovery), role login `ace/worker`.
Worktree: `/lab/ace/.ace-wt/ace-t.isu`, branch
`isu-ace-overseer-eyes-readiness-gate-refuses-delegation-during-an-active-pi-turn-with-binding-only-ace-wake-060-sessions`
(base: canonical `origin/main 12baedeb`). Operational runtime: `ACE_TOOLCHAIN=installed`, release
`12baedeb` (ace-overseer 0.31.5, ace-wake 0.6.0, ace-assign 0.73.5, ace-coworker 0.10.1, ace-git 0.33.0).

PR number, URL and the exact pushed head SHA are recorded in the worker's completion receipt
(ace-coworker report / HITL work-done report), not in this file (overseer handoff decision).

## Commits

| SHA | Scope |
|-----|-------|
| `ca68496d2` | fix(overseer): prove eyes readiness during an active turn for binding-only sessions — `eyes_evidence.rb`, `eyes_session_evidence.rb`, both Eyes test files, `ace-overseer/CHANGELOG.md` (Unreleased/Fixed), `ace-overseer/docs/usage.md` |
| `3cb11ff6d` | spec(8yp.t.isu): task record synced with local main's acceptance note and recorded worker brief (content of main `54303287d` / `1b055dd98`; the recovery-authorization section is kept) |
| this commit | docs(isu): verification record and success-criteria evidence; no package code |

Code head under test for every run below: `3cb11ff6df8109849015bc9757a407c470e6c47a` (the
task-record commits on top of `ca68496d2` change no package code).

## Rule implemented

`EyesEvidence.ready?(…, checkpoint_entry: false)`:

- A persisted eyes row keeps the completed-turn rule (a completed assistant turn after the latest
  user message, fg3 recovery semantics) — unchanged.
- The trailing entry marked as the wake owner's live checkpoint (binding-only adapters persist no
  eyes rows) proves observation during an open turn once the bound process completed an assistant
  turn after its binding (`initialized`) and the scan met no assistant `error`/`aborted`.
- Freshness is the existing window only: `observedAt` within cadence + `timeoutMs` of now. No
  observation after the latest user message is required (Captain/host acceptance note).
- `EyesSessionEvidence#ready?` passes `checkpoint_entry: !checkpoint.nil?`, set exactly when
  `core_branch` synthesized the entry; every other gate (live runner, foreground process identity,
  private state path, binding/process match, sources, breaker, config, still-current guard) is
  unchanged.

## 1. Reproduction on the unmodified 0.31.5 source (installed `ace-test`, before the fix)

`PROJECT_ROOT_PATH=$PWD ace-test ./ace-overseer test/fast/molecules/eyes_session_evidence_test.rb`
with the new tests and the pristine lib: `❌ 19 tests, 45 assertions, 2 failures` —
`eyes_session_evidence_test.rb:119` (`test_binding_only_session_proves_readiness_during_an_active_turn`,
`assert ready?` → false) and `:129`
(`test_binding_only_session_refuses_a_stale_checkpoint_during_an_active_turn`, window boundary
`assert ready?` → false). The fail-closed cases (b)–(e) already held on the old source.
After the evaluator tests were added, the same control (lib path-stashed): `39 tests, 2 failures,
6 errors` — the six `checkpoint_entry` contracts raise `ArgumentError: unknown keyword` on 0.31.5.

## 2. Exact-head baseline vs candidate — shared isolated dev bundle (host-provided test context)

Environment, identical for both sides: `env -u ACE_TOOLCHAIN -u GEM_HOME -u GEM_PATH -u RUBYOPT
-u RUBYLIB PATH=/home/mo/.local/share/mise/installs/ruby/3.4.8/bin:/usr/local/bin:/usr/bin:/bin
BUNDLE_APP_CONFIG=/var/lib/ace-lab/sessions/mo/isu-dev-bundle-wEJINzk0/.probe-bundle-config
BUNDLE_FROZEN=true BUNDLE_PATH=/var/lib/ace-lab/sessions/mo/isu-dev-bundle-wEJINzk0/.ace-local/vendor/bundle
./bin/ace-test ./ace-overseer <target> --direct --no-color`, with `PROJECT_ROOT_PATH=<checkout>`.
Every invocation is one shell command that `cd`s into the checkout and prints `pwd` and
`git rev-parse HEAD`. Test context only; operational commands stayed on the installed runtime.

| Target | Candidate `/lab/ace/.ace-wt/ace-t.isu @ 3cb11ff6d` | Baseline `/lab/ace/.ace-wt/ace-t.isu/.ace-local/baseline-12baedeb @ 12baedeb` | Identity |
|---|---|---|---|
| `all --direct` (segmented runner stops after organisms) | 593 tests, 2734 assertions, 1 failure, 0 errors, 1 skip; exit 1; `.ace-local/test/reports/overseer/6859e8e6-0fc7-4038-8dc2-06e9e3a224e3/` | 581 tests, 2701 assertions, 1 failure, 0 errors, 1 skip; exit 1; `.ace-local/test/reports/overseer/e00aead3-8f68-48da-8668-94f73483d096/` | same failure, same skip |
| atoms | 82 tests, 0 failures | 82 tests, 0 failures | ✓ |
| molecules | 279 tests, 0 failures (+12 = the added Eyes tests) | 267 tests, 0 failures | ✓ |
| organisms | 232 tests, 1 failure | 232 tests, 1 failure | same name + payload |
| `models --direct` | 12 tests, 0 failures; exit 0; `…/731baba6-d66a-4f2d-b045-b73ee6360e3d/` | 12 tests, 0 failures; exit 0; `…/b5b81116-f552-49c3-b8a6-f4d6f588ac0e/` | ✓ |
| `feat --direct` | 10 tests, 0 failures; exit 0; `…/6c386b6f-2e7d-4cc3-9a34-5eaadf7babc6/` | 10 tests, 0 failures; exit 0; `…/23fe6ea2-2628-4f00-93f6-47e618bbe97b/` | ✓ |
| commands + integration (9 files) | 61 tests, 209 assertions, 4 failures, 2 errors; exit 1; `…/379b7896-1f8b-4b78-8838-0daa67ef57c6/` | 61 tests, 209 assertions, 4 failures, 2 errors; exit 1; `…/780c1637-076e-4fdb-9ef8-48d5eefc4962/` | 6 = 6 identical names |
| Eyes regression files (3) | 40 tests, 98 assertions, 0 failures; exit 0; `…/b2afd30b-696f-45ae-b804-e97620d6b876/` | baseline lib + candidate tests: 40 tests, 2 failures, 6 errors; exit 1; `…/503b121a-e6e4-4024-ae7a-2d3702398f2d/` (overlay restored, baseline clean) | red on baseline only |

Pre-existing failures, identical on both sides, out of scope for this lane (host ruling: matched
baseline evidence, not full green):

- organisms — `Organisms::LabStartTest#test_projects_without_start_yaml_use_the_project_bootstrap`
  (`lab_start_test.rb:190`: "start instructions 'wfi://overseer/start' do not resolve through
  ace-nav for project 'alpha'/'beta'" → status `partial`); skip
  `Organisms::StartOrchestratorTest#test_subdirectory_and_worktree_resolve_to_the_same_owner`
  ("git worktree unavailable").
- commands + integration — `QueueCycleIntegrationTest#test_initial_readiness_crash_cut_resumes_worker`,
  `#test_one_real_prepare_execute_report_next_role_resume_cycle`,
  `#test_real_incomplete_assignment_and_wrong_role_never_accept_success` ("prepare failed:
  …/ruby/3.4.8/…" child spawn), `StartCommandTest#test_real_bare_cli_waits_in_current_cwd_without_any_herdr_call_or_environment`
  (uninitialized constant), `#test_default_launcher_waits_for_real_child_then_cleans_credentials_and_returns`,
  `#test_foreground_child_retains_native_terminal_context_but_not_unrelated_environment` (TypeError).

Independent host cross-check with the same rule: candidate 593 tests / 591 pass / 1 failure /
1 skip; baseline 581 / 579 / the same 1 failure / the same skip (reports
`/var/lib/ace-lab/sessions/mo/isu-exact-review-mtAqdhib`, `…/isu-exact-baseline-gNWn1qa3`).

## 3. Installed runtime (operational, `ACE_TOOLCHAIN=installed`)

- Eyes regression files at the candidate:
  `PROJECT_ROOT_PATH=$PWD ace-test ./ace-overseer test/fast/molecules/eyes_evidence_test.rb test/fast/molecules/eyes_session_evidence_test.rb test/fast/molecules/eyes_readiness_test.rb --no-color`
  → `✅ 40 tests, 98 assertions, 0 failures, 0 errors`, exit 0, report
  `.ace-local/test/reports/overseer/012ecb98-0d23-4ce0-a47a-4e47adda671c/`.
- Full suite through the installed runner shows the known host environmental family on both sides
  (clean `/usr/bin/ruby` 3.4.12 cannot `require "bundler/setup"`; `ACE_TOOLCHAIN=installed`
  source-closure verification of spawned children), identical on the baseline control (pristine lib
  via path-scoped stash) and the candidate, no eyes test among them: `fast --direct` atoms +
  molecules 361 tests, 8 failures + 4 errors — the same 12 names
  (`InstalledWorkflowResolutionTest` ×2, `Molecules::ProjectBundleTest` ×10; candidate report
  `…/ac5b01f9-fe84-465a-8d74-dd81ea6e1179/`); `organisms --direct` 232 tests, 34 failures +
  21 errors — 55 identical names (candidate `…/77a5ae90-cd39-45e6-bdbf-73fe7cd2af7b/`, baseline
  `…/35e4a064-b165-414b-8d61-9cac297f010d/`).
- `git diff --check` over the product commits: exit 0.

## 4. Disclosures

- Two early full-suite invocations were launched without the `cd` anchor and ran in the main
  checkout (`/lab/ace @ 1b055dd9`); they are not evidence. Footprint in `/lab/ace`: two gitignored
  report dirs (`.ace-local/test/reports/overseer/f764c581-580b-4ef8-8b5e-635e984b84d9/`,
  `…/49d0e982-7b51-43d9-a41f-9574be014d2b/`); no tracked file changed. Every later invocation is
  a single command that `cd`s and prints `pwd` and the SHA.
- The installed `ace-test` cannot run under the mise Ruby 3.4.8 (the installed closure's native
  extensions are built for 3.4.12), so the dev-bundle comparison uses the project's `./bin/ace-test`
  as instructed, for test evidence only.
- `.ace/hitl/config.yml` differs from HEAD in this worktree by the overseer's design (report
  routing); it was never committed.
- Temporary baseline checkout `.ace-local/baseline-12baedeb` (detached worktree at 12baedeb,
  gitignored) was removed after the comparison; the reviewer re-creates an exact-head baseline.
