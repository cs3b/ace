# Step 020 verification — 8zip7r (task 8zi.t.m4v, Captain policy process enforcement)

Candidate: seven commits on top of `785ae18c6` (canonical Forgejo main `a78ecbc0c` + the
task spec; the worktree was rebased from the lab-local line onto `origin/main` first, as the
launch hold required). This record is committed on top of the candidate; the gate is re-run
on that head and its SHA is the tested HEAD reported in the step reports, the worker report
and the pull request.

| Commit | Content |
|---|---|
| `3e8cae7e9` | policy(ace-config): `.ace/llm/config.yml` declares `llm.policy` (`model: pi:zai/glm-5.4`, `planning: inline`) and documents every owner that refuses; `.ace/README.md` enforcement table |
| `ab01fd05e` | feat(ace-llm): `Models::Policy`, `Molecules::ModelPolicy` (`verify_query!`, `verify_selector!`, `verify_launch!`, `verify_project!`, `launch_arguments`), `PolicyViolation`, `QueryInterface.query` refuses before any client; gem defaults document `policy` undeclared; usage docs; test helper makes simplecov optional |
| `709c4ddda` | feat(ace-task): `ace-task plan` refuses under inline planning before task resolution, cache or model (`TaskPlanPolicy`); `task/work` and `task/plan` workflows plan inline, no `plan-task` sub-step; README/getting-started/usage |
| `0e3285019` | feat(ace-assign): `ForkPolicy` — `fork-run` and `ForkSessionLauncher` refuse non-policy providers, enabled fallback and planner subtrees before any session and before `mark_active`; usage docs |
| `d20ed1217` | feat(ace-overseer): `CoworkerLauncher` verifies the target worktree's policy on first launch, dead resume, terminal replacement, live reuse, resume prompting and managed recovery; `SessionEnvironment#with_environment(verify:)` before any credential directory; explicit `--model`; usage docs |
| `85aaba315` | docs(ace-coworker): worker/reviewer/integrator/bootstrap-worker/bootstrap-verifier workflows instruct same-agent inline planning; no role workflow names the plan command |
| `96e6d3275` | test(ace-monorepo-e2e): enforcement contract; root CHANGELOG |

## Runtime (installed toolchain, preserved throughout)

- `ACE_TOOLCHAIN=installed`; installed `ace-test` (ace-test-runner 0.28.3), installed
  `ace-assign`, `ace-coworker`, `ace-git-commit`, `ace-hitl`; no project binstub, no
  `bundle exec`, no path gems for the runtime. Project context via
  `ace-bundle project --compressor-mode exact` → `.ace-local/bundle/project.md`.
- Installed release `/opt/ace/releases/f9686f8e2e37dd3d41270be1205c55f3c24d6ce4/bundle/ruby/3.4.0`:
  ace-llm 0.42.0, ace-task 0.41.1, ace-assign 0.73.5, ace-overseer 0.31.6, ace-coworker 0.10.1.
  Interpreter `/usr/bin/ruby` 3.4.13.
- One-launch host guard (host 8zime9; `/etc/lab/ace-lab/m4v-only.bash`, Landlock execute
  allow-list): every command of this session runs under it. It denies `exec` of any binary
  outside the list, so tests that spawn `bin/ace-bundle`, `bin/ace-overseer`, temp-dir
  binstubs, `node` by bare name, `python3`, `gem` or `ace-overseer` fail with
  `Errno::EACCES` / exit 126 **for the guard, not the code**; that class is marked
  "guard" below and is identical at baseline and candidate. The guard does not reach
  Ruby in-process behaviour: every policy regression below runs in-process and is green.

## Baseline preflight (8zhurt) — before any product edit

Two baselines: the task worktree at `785ae18c6` before edits (same tree as `a78ecbc0c`
plus the spec) and a detached worktree `.ace-local/m4v/baseline-a78ecbc0c` at canonical
main `a78ecbc0c`.

| Tree | Command | Report | Result |
|---|---|---|---|
| `785ae18c6` | `ace-test ace-task all` | `77d23945-f76e-491b-a4e2-f31c71a154ab` | atoms 58 ✓; molecules 231 tests, 4 errors (`Errno::EACCES … /bin/ace-bundle` in `TaskPlanPromptBuilder` tests — guard); stopped |
| `a78ecbc0c` | `ace-test ace-task commands` | `6729c683-ef42-4c29-98f8-fc8fdcfc4399` | 130 tests: 7 passed, 42 failed, 81 errors — installed-hermeticity class (`Toolchain: installed toolchain loaded source code outside its gem closure: …/ace-task/lib/ace/task/version.rb`, 83 of 123) — pre-existing (2bl class) |
| `785ae18c6` | `ace-test ace-coworker all` | `1bdd6d49-1bb3-4016-9111-733b0c7b1600` | atoms 112 ✓; molecules 136 tests, 5 failures, 17 errors — installed-hermeticity class (2bl scope); stopped |
| `785ae18c6` | `ace-test ace-assign atoms/molecules/organisms/commands` | `8e3b6705…`, `330fb0b3…`, `2a20afae…` | atoms 233/1F (`verify-test-suite` catalog step lacks description — upstream defect); molecules 133/15F/1E; organisms 73/1F/2E; commands 137/0F/2E (skill/workflow resolution against the installed gem) |
| `785ae18c6` | `ace-test ace-overseer fast` + `organisms` | `eb2e291f…`, `f2a8e927…` | atoms 82 ✓; molecules 279/6F/7E (guard: `EACCES …/gems/bin/ace-nav`, `…/bin/ace-overseer`); organisms 232/0F/3E (guard: `EACCES node`) |
| `a78ecbc0c` | `ace-test ace-overseer commands` | `f2a53a06-751a-4e2c-a966-ff3f724af2e1` | 58/1F (`test_real_bare_cli_waits_in_current_cwd_without_any_herdr_call_or_environment`) |
| `785ae18c6` | `ace-test ace-monorepo-e2e fast` | `f09629da-0d8f-41b2-8c7c-4a978406527a` | 150 tests, 8 failures, 13 errors, 27 skipped — all 21 failures guard (`EACCES python3/gem/ace-overseer`, exit 126); the 11 policy tests of PR #109 pass |
| `785ae18c6` / `a78ecbc0c` | `ace-test ace-llm atoms` | `a7a38ccb…`, `e984d11e…` | **0 tests, load abort**: `cannot load such file -- simplecov` — the installed closure ships no simplecov; the whole ace-llm suite is unloadable on the installed runtime at baseline |

Attribution: nothing in the commissioned scope fixes the installed-hermeticity class (2bl owns
ace-lab/ace-coworker; ace-task commands is the same class), the catalog-description defect, the
ace-assign skill-resolution fixtures or the guard artifacts; no upstream fixture was touched.
The one baseline readiness gap inside the commissioned scope — ace-llm unloadable — is
repaired in the package's own test helper (`ab01fd05e`, coverage optional), because the
package that owns the policy must be testable on the installed runtime.

## Required checks on the candidate (changed packages; `.ace/` is configuration)

Every command run from the package directory with the installed `ace-test`; report ids under
`<worktree>/ace-*/.ace-local/test/reports/<package>/<id>/`.

| Package | Command | Report | Result |
|---|---|---|---|
| ace-llm | `ace-test all` | `dc160879-01d6-45fb-a935-ebfc03b765f0` | **atoms 67, molecules 94, models 56, organisms 129 — 346 tests, 936 assertions, 0 failures, 0 errors**; `commands` target unloadable (`webmock/minitest` not in the installed closure — pre-existing, unrelated: the CLI tests) |
| ace-llm | `ace-test fast_tests test/fast/molecules/model_policy_test.rb test/fast/query_interface_policy_test.rb` | `25c669ae-b7be-4084-8d70-d0d9171c4209` | **25 tests, 158 assertions, 0 failures** (17 + 8 new) |
| ace-task | `ace-test all` | `3eb8f5ee-2e41-4bdf-975c-52299cfc0158` | atoms 58 ✓; molecules 237 (+6 new, all green), 4 errors — the same four guard `EACCES …/bin/ace-bundle` errors as baseline; stopped |
| ace-task | `ace-test fast_tests test/fast/molecules/task_plan_policy_test.rb` | `6556e596-dd24-4cd5-9258-3caeb97c35d8` | **6 tests, 22 assertions, 0 failures** |
| ace-task | `ace-test fast_tests test/fast/commands/plan_test.rb` | `ed0dea39-cb1c-4508-ae8b-72f9c964b0f6` | 16 tests: the 3 new refusal tests **pass**; 13 pre-existing generation-path tests fail with the baseline hermeticity error (CLI runner closure guard; `run_cli` path) |
| ace-task | diagnostic, `ACE_TOOLCHAIN=auto ruby -Ilib -Itest test/fast/commands/plan_test.rb` | — | **16 tests, 0 failures** (not the gate: shows the 13 are toolchain-mode artifacts) |
| ace-assign | `ace-test all` | `ab275075-bc6b-49bf-87a0-a6202f3f57c6` | atoms 233/1F — the baseline catalog-description failure; stopped |
| ace-assign | `ace-test molecules` / `organisms` / `commands` | `60440402…`, `b7bde51c…`, `cba61519…` | molecules 151 (+18 new, all green)/15F/1E; organisms 73/1F/2E; commands 140 (+3 new, all green)/0F/2E — failure sets identical to baseline |
| ace-assign | `ace-test fast_tests test/fast/molecules/fork_policy_test.rb test/fast/molecules/fork_session_launcher_test.rb test/fast/commands/fork_run_command_test.rb` | `da6692b7-fb0a-45c6-a037-6122713e4531` | **76 tests, 303 assertions, 0 failures** (12 + 6 + 3 new) |
| ace-overseer | `ace-test all` | `9850ca1b-9628-4235-932e-84e0b220fd59` | atoms 82 ✓; molecules 294 (+15 new, all green), 6F/7E — the same 13 guard failures as baseline (by name); stopped |
| ace-overseer | `ace-test organisms` / `commands` | `8c9f7421…`, `50b3f764…` | organisms 232/0F/3E (guard `node`); commands 58/1F (baseline failure) — identical to baseline |
| ace-overseer | `ace-test fast_tests test/fast/molecules/coworker_launcher_test.rb test/fast/molecules/session_environment_test.rb` | `21f5f7ee-affb-406b-a769-e8221d4342c5` | **61 tests, 405 assertions, 0 failures** (12 + 3 new) |
| ace-coworker | `ace-test all` (+ organisms, commands) | `4a2f3d6e-a64f-4f39-893a-010fff8a2218`, `383767bd…`, `32a15bfc…` | atoms 112 ✓; molecules 136/5F/17E, organisms 95/4F/46E, commands 89/14F/28E — **identical counts to baseline** (installed-hermeticity class, 2bl scope); only workflow text changed in this package |
| ace-monorepo-e2e | `ace-test all` | `08bd21be-8cac-4884-8317-09577ce30936` | fast 160 (+10 new, all green), 8 failures, 13 errors, 27 skipped — **the 21-name failure set is identical to the baseline's** (guard); stopped |
| ace-monorepo-e2e | `ace-test fast_tests test/fast/model_policy_enforcement_test.rb test/fast/project_model_policy_test.rb` | `cd09cb98-2e4f-446b-a7b3-e3571a309537` | **21 tests, 677 assertions, 0 failures** (10 new + PR #109's 11) |

No new failure in any package: every non-green target at the candidate carries exactly the
baseline's failure set (verified by name for ace-overseer molecules and ace-monorepo-e2e;
by count and class elsewhere). Whole-monorepo `ace-test-suite` is not required for this
change and several unrelated packages are not green on the installed runtime for
pre-existing reasons.

## Isolated regressions — refusal BEFORE any model call, per path, with the message

| Path | Regression (all green under the installed toolchain) | Proves |
|---|---|---|
| ace-llm query (every `ace-llm`/`ace-review`/`ace-task doctor`/`ace-git-commit` call) | `QueryInterfacePolicyTest`: `test_another_model_of_the_policy_provider_is_refused_before_any_client`, `…another_provider…`, `…a_role_whose_chain_keeps_another_model…`, `…the_model_kwarg_override…`, `…fallback_enabled_by_configuration_environment_or_per_call…` | `PolicyViolation` raised with the policy file and the resolved target while the intercepting registry's `get_client` was **never called** (no provider request, no subprocess); `test_the_policy_model_runs_and_the_client_is_obtained_once` and `test_the_refusal_is_an_ace_llm_error_that_holds_only_the_call` show the compliant `role:planner` / `pi:zai/glm-5.4` query still runs and the next compliant call succeeds after a refusal |
| `ace-task plan` | `TaskPlanPolicyTest` (6) + `TaskPlanCommandTest` refusal tests (3) | exit 1 with `ace-task plan refused: <root>/.ace/llm/config.yml declares llm.policy.planning: inline — same-agent planning; …` before the task is resolved (an unknown ref yields the refusal, not "not found"), before the cache dir exists, before `TaskPlanGenerator` is built (nil), and with a tripwire proving `QueryInterface.query` is never reached; `--model`/`--refresh`/`--timeout` change nothing; external/absent policy keeps generating |
| ace-assign `fork-run` / re-fork / `fork_session` (headless, tmux, herdr) | `ForkPolicyTest` (12), `ForkSessionLauncherTest` policy tests (6), `ForkRunCommandTest` policy tests (3) | `ace-assign fork-run refused: model policy <file> (llm.policy): …` for a non-policy provider (`"claude:sonnet" resolves to "claude:…"`), a second role candidate, an enabled fallback (config or `ACE_LLM_FALLBACK_ENABLED`), and a planner subtree (`… declares llm.policy.planning: inline — … Forked subtree 010 contains planner step(s) 010.01 plan-task. Plan inline in the driving session.`); the query double and the interactive builder are **never called**, the root step stays `pending`, no `sessions/` metadata is written; the compliant `pi:zai/glm-5.4:medium@yolo` fork still launches; no declared policy keeps the configured provider |
| ace-overseer first launch (worker, reviewer, integrator, bootstrap-worker, bootstrap-verifier) | `CoworkerLauncherTest` policy tests against the real cascade and this repository's own `.ace/llm/config.yml` | `executor launch refused: model policy <worktree>/.ace/llm/config.yml -> … (llm.policy): no model policy is declared for <worktree>; …` (prior branch), `role 'review-default' selects "pi:zai/glm-5.3:high@ro"`, `llm.fallback.enabled must be false`, `llm.providers.active must be [pi]`, `llm.policy.planning must be inline (got "external")`, and `the resolved launch model is pi zai/glm-5.3; every session must start on pi:zai/glm-5.4` — in every case **no agent start, no prompt, no credential directory, no execution receipt**; `test_every_role_verifies_the_policy_model_including_nested_and_bootstrap_roles` covers all five roles; `test_compliant_worktree_launches_the_policy_model_explicitly` starts `--model zai/glm-5.4` with the runtime model `{zai, glm-5.4}` verified first |
| ace-overseer resumption paths | `test_dead_executor_resume_refuses_a_worktree_that_no_longer_carries_the_policy`, `test_a_live_executor_receipt_is_not_reused…`, `test_managed_recovery_refuses…` | dead-executor resume (prior credentials untouched, no replacement start, no resume prompt), live-receipt reuse (no input reaches the executor) and managed recovery after retirement (no replacement executor) all refuse once the worktree's policy is gone — no grandfathering of resumed assignments |
| ace-overseer environment seam | `SessionEnvironmentTest` policy tests (3) | `verify` receives the runtime's provider/model **before** any credential directory or environment file exists; a refusing verify leaves nothing behind and never runs the owner's block; the development branch resolves no model (the launcher supplies `--model zai/glm-5.4`) |
| shipped text | `ModelPolicyEnforcementTest` (10) | the policy file shape; every executor role workflow present, states same-agent planning, forbids an external planner and names neither the plan command nor the planner workflow; `task/work` plans inline and composes no `plan-task`; `task/plan` states its inline mode; gem defaults ship `policy: {}`; README readback; coworker sequences compose no planner step |

Mutation evidence (diagnostic, not the gate): with the policy section removed from a worktree
the launcher refuses (`… no model policy is declared …`); with one role pointing at glm-5.3
it refuses naming that role; with a glm-5.3 runtime it refuses naming the model — the three
refusal classes cannot be told apart by a grandfathering rule because each is tested on its own.

## Readback (installed cascade, this worktree)

- `llm.policy` = `{model: pi:zai/glm-5.4, planning: inline}`; `ModelPolicy.load(root).verify_project!`
  passes on this repository's own file through the real cascade
  (`test_this_projects_versioned_policy_verifies_and_a_prior_branch_does_not`); the same
  document without the `policy` key declares nothing and is refused.
- The 26 `llm.roles` are unchanged from PR #109 (single `pi:zai/glm-5.4:medium` candidates);
  `providers.active=[pi]`, `fallback.enabled=false`.
- Live consistency: this worker session itself runs `PI_PROVIDER=zai`/`PI_MODEL=glm-5.4` from
  the installed manifest (`session_runtime: zai/glm-5.4`), the model every path above accepts.

## Scope boundaries kept

- No host configuration, no credentials, no installed-runtime change. The lab-local
  `.ace/hitl/config.yml` routing of this worktree (pane `w2:p25`) is preserved as an
  **uncommitted** working-tree file so this worker's own reports route correctly; it is
  never committed (path-scoped commits only) and is not part of the candidate.
- `.ace/overseer/config.yml`, `.ace/herdr/config.yml`, `.ace/lab/config.yml` follow canonical
  main after the rebase (the lab-local pins stay on the lab line).
- ace-assign's generic `work-on-task` preset still composes `plan-task` for projects without
  the policy; under the inline policy such a fork refuses (`ForkPolicy`), and the shipped
  coworker sequences never composed it. ace-llm's `commands`/`cli` targets stay unloadable on
  the installed closure (`webmock`), pre-existing and outside this change.

## Not run

- `ace-test-suite` (whole monorepo): not required for this change; unrelated packages are not
  green on the installed runtime for pre-existing reasons.
- `ace-lint` is not in the installed gemset.

## Update with canonical main `fe850c21e` (merge, non-forced)

After PR #113 was opened at `45f8087ee` the forge reported merge conflicts: canonical
main had advanced to `fe850c21e` ("Sync GitHub ACE through #413 while retaining Forgejo
#109": migration tips, releases ace-llm/ace-task 0.42.1, ace-assign 0.74.2, …). Per the
commission ("canonical main a78ecbc0c or newer") and the PR #109 precedent the branch was
updated by a merge (`d1ec91548`, parents `45f8087ee` + `fe850c21e`; the published head
stays an ancestor, so the fork branch is updated by a non-forced push). Conflicts only in
the four CHANGELOGs this branch adds `[Unreleased]` entries to — both sides kept, this
branch's entries above upstream's released sections; `task/work.wf.md` merged cleanly with
#413's "When changing an ACE gem" section and this branch's Same-Agent Inline Planning both
present. One follow-up (`62fb5572f`): the command-level positive-path plan test was dropped
as redundant with `task_plan_policy_test.rb` (it could only run the pre-existing
hermeticity-class generation path on the installed runtime).

Baseline re-measured at `fe850c21e` in the detached worktree (now `.ace-local/m4v/baseline-*`
at that commit) and the gates re-run on the merged head:

| Package | Baseline `fe850c21e` | Merged head | Name-set comparison |
|---|---|---|---|
| ace-llm `all` | unloadable (simplecov) | atoms 67, molecules 94, models 56, organisms 129 — 346 tests, 0 failures, 0 errors; `commands` unloadable (webmock) | — |
| ace-task `all` | atoms 58 ✓; molecules 289/4E (guard) | atoms 58 ✓; molecules 295 (+6 new green)/4E (guard) | identical (4 names) |
| ace-task `commands` | 130: 42F/81E | 133: 42F/81E — the 3 refusal tests green | identical (123 names) |
| ace-assign `all` / molecules / organisms / commands | 233/1F; 133/15F/1E; 73/1F/2E; 137/0F/2E | 233/1F; 151 (+18 new green)/15F/1E; 73/1F/2E; 140 (+3 new green)/0F/2E | identical (19 names) |
| ace-overseer `all` / organisms / commands | 361: 6F/7E; 232/0F/3E; 58/1F | 376 (+15 new green): 6F/7E; 232/0F/3E; 58/1F | identical (17 names) |
| ace-coworker `all` | 248: 5F/17E | 248: 5F/17E | identical (22 names) |
| ace-monorepo-e2e `all` | 150: 8F/13E/27S | 160 (+10 new green): 8F/13E/27S | identical (21 names) |

Every new test (80: ace-llm 25, ace-task 9, ace-assign 21, ace-overseer 15, ace-monorepo-e2e 10)
is green under the installed toolchain; no new failure anywhere.

## Publication head

Fork branch `lab-builder/ace:m4v-captain-policy-process-enforcement-refuse`, pushed
non-forced (new branch, fast-forward updates only), **PR #113** on `forgejo-lab` (cs3b/ace):
https://forgejo.tail6c0887.ts.net/cs3b/ace/pulls/113 — open, non-draft, base `main`
(canonical `a78ecbc0c` at creation, updated to `fe850c21e` by merge), head repository
`lab-builder/ace`, created by `lab-builder` with `ace-git pr create --server forgejo-lab …
--no-draft`, re-read from the forge and reconciled to each new head.
This record is the last commit of the candidate; the policy gates were re-run at that
exact head and the PR reconciled to it. The tested HEAD is the head reported in the step
reports, the worker report and the PR body. No merge, no approval, no other public write.
