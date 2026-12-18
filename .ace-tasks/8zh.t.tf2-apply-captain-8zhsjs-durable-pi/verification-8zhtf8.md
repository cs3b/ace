# Step 020 verification — 8zhtf8 (task 8zh.t.tf2)

Candidate: `692b8dc4026063a0455cfaef88b3c1e3dd77e9d4` (four commits on the task branch:
c16883541 policy, 3d506fc96 scenario-contract guard, 908b4529e regression test, 692b8dc40
changelog). The committed tree carries one unrelated local edit, `.ace/hitl/config.yml`
(overseer pane rebinding, not part of this change, never staged).

## Runtime (installed toolchain, preserved throughout)

- `ACE_TOOLCHAIN=installed`; no `bin/ace-*`, no `bundle exec`, no path gems, no workflow
  override. Worktree `.ace-wt/ace-t.tf2`.
- Installed CLI/bin: `/opt/ace/releases/f9686f8e2e37dd3d41270be1205c55f3c24d6ce4/bundle/ruby/3.4.0/bin/`
  (`ace-test` ace-test-runner 0.28.3, `ace-assign` 0.73.5, `ace-coworker` 0.10.1,
  `ace-git-commit` 0.26.7); gems ace-llm 0.42.0, ace-review 0.62.3, ace-overseer 0.31.6,
  ace-support-config 0.18.4, ace-llm-providers-cli 0.36.3 from the same release.
- Interpreter `/usr/bin/ruby` 3.4. Project context: `ace-bundle project --compressor-mode exact`
  → `.ace-local/bundle/project.md`.

## Required checks (changed package: `ace-monorepo-e2e`; `.ace/` is configuration, not a package)

`ace-test ace-monorepo-e2e all` on the committed candidate, executed three times:

| Run | Report | Result |
|---|---|---|
| 1 | `5a160618-6bc0-4750-9915-8d6c2b6ffee8` | 143 tests, 927 assertions, 0 failures, 0 errors, 27 skipped |
| 2 | `b9028b8c-d5c9-45d9-b934-07aa5511a23a` | 143 tests, 927 assertions, 0 failures, 0 errors, 27 skipped |
| 3 (exit code captured) | `e457c408-fdb8-405f-8c4a-1810b88962a4` | 143 tests, 927 assertions, 0 failures, 0 errors, 27 skipped, exit 0 |

Reports under `ace-monorepo-e2e/.ace-local/test/reports/monorepo-e2e/<id>/`. The 27 skips are the
25 lab-vm tooling skips (pre-existing) and the 2 scenario-loader checks that skip without
`ace-test-runner-e2e` (commit 3d506fc96).

The new regression file alone: `ace-test ace-monorepo-e2e fast_tests test/fast/project_model_policy_test.rb`
→ 11 tests, 457 assertions, 0 failures (report `e69c28d3-45cf-412c-ac90-f679ad661753`).

Baseline before the change (same worktree, installed): the package's fast target aborted at load —
`Failed to load ./test/fast/scenario_contract_test.rb: cannot load such file -- ace/test/end_to_end_runner`
(report `f2c27f44-68b6-48d0-8bcd-0753ffc50580`); without that file the remaining fast tests were
green (`de29dd3d-8ddf-4926-9bb5-ea3fc881cca6`). Against the pre-change `.ace/llm` configuration the
regression file fails 8 of 11 tests (nested `review-default` → glm-5.3, multi-candidate chains,
non-Pi active providers, direct e2e/tmux pins); verified by temporarily restoring the HEAD~4 files
and then restoring the policy (tree re-verified byte-identical to the committed files).

## Readback (independent of the tests; installed gems, this worktree)

- `role:*` → `pi:zai/glm-5.4:medium[@ro|@yolo]`, `fallbacks=[]` for all 26 role keys; active
  providers `pi`; fallback `enabled=false providers=[] chains={}`.
- Nested review: `code-valid`/`code-fit`/`code-shine`/`docs`/`spec` → `role:review-default` →
  `pi:zai/glm-5.4:medium@ro`; feedback synthesis → `pi:zai/glm-5.4:medium@ro`.
- Startup: overseer profile `pi --model zai/glm-5.4 --thinking medium`; assign
  `role:assign-executor` → `pi:zai/glm-5.4:medium@yolo`; Pi provider file in effect is the
  project `.ace/llm/providers/pi.yml` (user tier replaced).
- Built Pi argv for the nested call (QueryInterface + PiClient, installed):
  `pi -p --no-session --mode json --no-skills … --provider zai --model glm-5.4 --tools read,grep,find,ls --no-extensions --thinking medium`.
- Canonical checkout `/lab/ace` before the change: `role:review-default` →
  `pi:zai/glm-5.3:high@ro` with fallbacks `[agy:gemini-3.8-flash-medium@ro, claude:claude-sonnet-4-6:medium@ro]`
  (host evidence 8zhtdh reproduced).

## Not required / not run

- `ace-lint` is not part of the installed gemset; markdown/YAML were validated by loading
  every changed YAML file (`YAML.safe_load_file`, aliases on) and by the regression test.
- Whole-monorepo `ace-test-suite` is not required for this task; on the lab-local line several
  unrelated packages fail on the installed runtime for pre-existing reasons (ace-llm `simplecov`,
  ace-review, ace-assign catalog, ace-coworker) — none touched by this change.

## Publication head

This record is committed on top of the candidate; the gate is re-run on that head and its SHA is
the tested HEAD reported in step 020/030 and the pull request (see the step reports). The task
branch sits on the lab-local main line; publication cherry-picks the commits onto `origin/main`
(cs3b/ace) per the 8yq.t.5eg/ka6 convention and re-runs the gate there before pushing.
