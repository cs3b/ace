# Step 020 verification — 8zi21g (task 8zh.t.waf, PR #109 reconciliation)

Candidate: `a192da42e` — four waf commits on top of the update-branch merge `c988b6f53`
(canonical Forgejo main `59a8db3b1` merged into the published head `d2f97ba68`, which stays
an ancestor so the fork branch is published by a non-forced push). This record is committed
on top of the candidate; the gate is re-run on that head and its SHA is the tested HEAD
reported in the step reports, the worker report and the pull request.

Series (publication worktree `/tmp/tf2-pub`, fork branch `tf2-model-policy-glm54-692b8dc4`):

| Commit | Content | Reconciles |
|---|---|---|
| `c988b6f53` | update branch with canonical main `59a8db3b1` (clean `merge-tree`; only `CHANGELOG.md` touched by both sides, different lines) | Captain 8zhzbr ("this or newer canonical main before acceptance") |
| `fb7e0a762` | scenario-contract guard skips only when the runner entry file itself is absent; hermetic regression | reviewer delta `e85a5975a` + `eec39e781` (file byte-identical to `eec39e781`); supersedes the guard variant in `f6f07e39d` |
| `a98a949df` | project tier carries only the model policy: no `runtime`/`toolchain`/`start.scope`; README and llm comments | owner series `c86067705`, `c9747a0b9`, `41a8196f6` (three files byte-identical to `41a8196f6`); decision 8zhvql32; supersedes `035e98ddd`/`ca409900f` (documented the removed pins) |
| `07730e37f` | policy assertions derived from the installed config; role coverage strengthened | owner commits `f6f07e39d` + `5bb47cc31` (file byte-identical to `41a8196f6`) |
| `a192da42e` | `start.profile: overseer-default` so a conflicting named user profile cannot redirect the startup selection; isolated installed-CLI regression; README; CHANGELOG | host 8zhwek (required before publication) |

## Runtime (installed toolchain, preserved throughout)

- `ACE_TOOLCHAIN=installed`; no `bin/ace-*`, no `bundle exec`, no path gems, no workflow override.
- Installed release `/opt/ace/releases/f9686f8e2e37dd3d41270be1205c55f3c24d6ce4/bundle/ruby/3.4.0`:
  `ace-test` (ace-test-runner 0.28.3), ace-overseer 0.31.6 (the launcher the new regression executes:
  `bundle/ruby/3.4.0/bin/ace-overseer`), ace-llm 0.42.0, ace-llm-providers-cli 0.36.3, ace-review 0.62.3,
  ace-support-config 0.18.4. Interpreter `/usr/bin/ruby` 3.4.13.
- Project context: `ace-bundle project --compressor-mode exact` → `.ace-local/bundle/project.md`.

## Baseline preflight (8zhurt) — before any product edit

| Tree | Command | Report | Result |
|---|---|---|---|
| canonical main `59a8db3b1` (and `21aca61b0`) | `ace-test ace-monorepo-e2e all` | `9e20c298-d30e-48fd-b122-d85a066318d5` (`fdbcc38f-4460-46b6-a058-e1e0335b8b54`) | fast target aborts at load: `cannot load such file -- ace/test/end_to_end_runner`; 0 tests, exit 1 — pre-existing on canonical main (installed toolchain ships no ace-test-runner-e2e); PR #109's 37464d1e9 is the only change addressing it |
| published head `d2f97ba68` | `ace-test ace-monorepo-e2e all` | `71f13abe-dc79-4763-878a-308c58e2fb03` | 143 tests, 927 assertions, 0 failures, 0 errors, 27 skipped |
| merge `c988b6f53` (main + published head) | `ace-test ace-monorepo-e2e all` | `7d2f3159-6ee4-44ef-85a2-5837e1ec8cd4` | 143 tests, 927 assertions, 0 failures, 0 errors, 27 skipped |
| owner draft `41a8196f6` | `ace-test ace-monorepo-e2e fast_tests test/fast/project_model_policy_test.rb` | `6c084c59-3d3b-4232-8c0b-43b8093aed6e` | 11 tests, 466 assertions, 0 failures |

Attribution: upstream `e682bd567..59a8db3b1` changed nothing under `ace-monorepo-e2e/` and only
`.ace/nav/protocols/task.yml` under `.ace/`; the 27 skips are the 25 pre-existing lab-vm tooling skips
plus the 2 scenario-loader checks that legitimately skip without `ace-test-runner-e2e`. Nothing in the
commissioned scope needed an upstream-fixture fix; no upstream fixture was touched.

## Required checks on the candidate `a192da42e` (changed package: `ace-monorepo-e2e`; `.ace/` is configuration)

| Command | Report | Result |
|---|---|---|
| `ace-test ace-monorepo-e2e all` | `c7f9555c-330b-473c-8aa4-0722eabcec2b` | **150 tests, 975 assertions, 0 failures, 0 errors, 27 skipped** (was 143/927) |
| `ace-test ace-monorepo-e2e fast_tests test/fast/startup_profile_policy_test.rb` | `24a72566-de87-43e2-807f-5d605a6b565b` | 6 tests, 35 assertions, 0 failures, 0 skips |
| `ace-test ace-monorepo-e2e fast_tests test/fast/startup_profile_policy_test.rb test/fast/project_model_policy_test.rb` | `67159344-e87e-4a18-8bfc-c6581083d6ed` | 17 tests, 501 assertions, 0 failures, 0 skips |
| `ace-test ace-overseer all` (runtime owner of the startup contract; sanity) | `c36b26e9-5c95-4637-9bf4-033b9e87bab5` | 676 tests, 3239 assertions, 0 failures, 0 errors |

Reports live under `<worktree>/ace-*/.ace-local/test/reports/<package>/<id>/`. The 27 skips are the
same 25 lab-vm tooling skips and the same 2 genuine runner-absent skips as the baseline; the
narrowed guard adds one executing regression (`test_availability_guard_raises_for_transitive_load_failures`)
and the new file adds six executing checks. No stub, no skip hides a failure:

- Mutation proof of the regression (not part of the gate): with the `41a8196f6` config (no
  `start.profile`) 4 of the 6 startup checks fail (`1c9cd88c-0c2c-4d28-96d8-99de75cb92bc`: the user
  tier's `user-local` wins, the foreground argv carries `test/other`, the project shape fails, the
  no-scope start bootstraps instead of refusing); with a `toolchain: installed` pin added 2 fail
  (`c53f2c49-0c9f-4f45-be5a-59e10513df89`: the pin is detected and the host's `auto` no longer passes through).
- Reproduction of host 8zhwek on the `41a8196f6` config with the installed CLI (isolated git
  checkout, synthetic `HOME`): `ace-overseer start --scope project --dry-run --format json` →
  `"profile": "user-local"`, exit 0. With the candidate config the same invocation →
  `"profile": "overseer-default"`, exit 0; without a host tier → `start section key 'scope' is
  required`, exit 1, `status: blocked`, no profile selected.

## Startup model policy (8zhwek / decision 8zhvql32) — what the candidate guarantees

- `.ace/overseer/config.yml` sets `start.profile: overseer-default` and the profile
  (`pi`, `zai/glm-5.4`, `medium`) and nothing else: no `start.scope`, `start.instructions`, `runtime`
  or `toolchain` (host-owned; the lab line keeps them in its own `.ace/overseer/config.yml`).
- Under a user tier that conflicts in every way a user tier can (names `user-local`/`test/other`,
  edits `overseer-default`, chooses `runtime: tmux`/`toolchain: auto`) the installed start selects
  `overseer-default` → `pi zai/glm-5.4 medium`; the foreground plan's argv is
  `pi --model zai/glm-5.4 … --thinking medium`; the host's runtime/toolchain pass through untouched.
- Installed ace-overseer 0.31.6 treats any `start` key as an explicit start configuration, so
  `start.scope`/`start.instructions` come from the host tier; a start from a checkout whose host
  declares no scope refuses explicitly (`start section key 'scope' is required`) and a `--scope`
  disagreeing with the host tier is refused by name. Both refusals select nothing — the safe
  outcome 8zhwek allows. Follow-up (outside this change): per-key bootstrap in ace-overseer would
  let `--scope` fill a missing host scope while the project keeps naming its profile.

## Readback (independent of the tests; installed gems, publication worktree)

- All 26 `llm.roles` → `pi:zai/glm-5.4:medium` (`@ro` review/planning, `@yolo` execution), `fallbacks=[]`;
  `active=["pi"]`, `fallback=false`; `code-valid` → `role:review-default` → `pi:zai/glm-5.4:medium@ro`.
- `StartContract.normalize(config_at("."))` under the conflicting user tier → `overseer-default`,
  `{"harness"=>"pi","model"=>"zai/glm-5.4","thinking"=>"medium"}`.

## Byte-identity between the PR head and the task worktree (`.ace-wt/ace-t.waf`, lab line)

All 21 files the PR changes relative to canonical main `59a8db3b1` (17 `.ace*` configuration/evidence
files incl. the two deletions, three test files, `CHANGELOG.md`) were compared by blob id between the
candidate and the task worktree head: 20 are byte-identical (`scenario_contract_test.rb` =
`eec39e781`'s blob `6dd0d1c7f`; `project_model_policy_test.rb` after `07730e37f` = `41a8196f6`'s blob
`49ebf579e` until `a192da42e` extends its startup case). `CHANGELOG.md` cannot be byte-identical: the
lab line and canonical main diverge (the lab line lacks the `ace-overseer 0.31.6` and `ace-wake 0.6.0`
entries; canonical main carries the newer #409/#410/#411/#412 entries). The waf-authored entry line is
identical on both sides; `git diff <task-head> <candidate> -- CHANGELOG.md` shows only that
pre-existing base divergence and no waf-authored difference.

## Not required / not run

- Whole-monorepo `ace-test-suite` is not required for this change (no package code changed); on the
  canonical line several unrelated packages are not green on the installed runtime for pre-existing
  reasons.
- `ace-lint` is not part of the installed gemset; the changed YAML was loaded with
  `YAML.safe_load_file` (aliases on) by the regression tests and the README tables were read back.

## Publication head

The fork branch `tf2-model-policy-glm54-692b8dc4` is pushed non-forced (fast-forward from
`d2f97ba68`) to the commit carrying this record; PR #109 (cs3b/ace, base `main`) updates in place.
No merge, no approval, no other public write.
