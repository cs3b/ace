---
id: 8zs.t.f1x.c
title: Adopt local checks in Nervus
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:37"
estimate: TBD
dependencies: [8zs.t.f1x.b]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/docs/usage.md, ace-test-runner/lib/ace/test_runner/models/environment_policy.rb]
tags: [ace-test, selective-testing, nervus]
parent: 8zs.t.f1x
needs_review: false
---

# Adopt local checks in Nervus

## Objective

Let a Nervus developer verify one edit through installed ACE without remembering which app, CLI, script or browser command owns it. Nine historical ACE completions selected zero files and reported success.

## Behavioral specification

Start from the Nervus feedback selector merged in PR #331 (`46e1424c`). Compare it with the current main checkout before adoption. Bare ACE runs the declared global Fast set even on a clean tree. The broader change selector can require server fixtures and browsers, so its automatic mode is unsuitable as the default. Keep expensive obligations visible in the plan.

## Interface contract

From the Nervus root use `mise exec -- bundle exec ace-test`. Add `fast --module goals` for client behavior and shared contracts, `feat --module goals` for explicit server coverage, or `--plan --affected` to inspect consumers without executing them. Keep browser cases under explicit `e2e`. Apply the [shared contract](../contract.md) to all results.

## Success criteria

- [x] Replace the empty default selection with maintained package and module targets in `.ace/test-runner/config.yml`. Reuse the Nervus selector and its verification lock. Record the consumer change, locked ACE candidate, matched native results and a tested way back to the previous commands.
- [x] The locked runner on Node 22 recognizes separate app and CLI installations. The three historical CLI script tests ending in `.test.mjs` use Vitest with `NERVUS_DISABLE_PROJECT=1`. Actual Node tests use `node:test`. Correct the extension-only routing in `scripts/delivery-preparation.mjs` and prove that the local command and delivery preparation agree.
- [x] Compare exact file and case inventories on a pinned revision, including duplicate titles, new files, renames and removed importers. The historical Goals Fast example combined 16 client and 162 contract cases. Recompute current expectations.
- [x] Keep the project’s PostgreSQL guard active during Fast discovery and execution. A Goals Fast check must work without the optional CLI installation. Selecting a CLI scope with missing dependencies must fail visibly. Explicit feature and browser checks honor the project lock, isolated databases, cleanup and retry policy.
- [x] Use at least 20 comparable observations for each of the two cheap local scenarios. Compare p95 with proposed targets of 60 seconds global and 10 seconds for a warm small edit. Report misses without trimming coverage.

## Vertical slice and resolved questions

**Large subtask.** Deliver an independently usable local path through Nervus's own change process. Keep existing guidance and PR gates until parity and separate operator approval. Demonstrate reverting the runner selection without losing earlier results.

## Verification plan

- Unit-check ownership of the same extension in different packages and shared `app/e2e/lib.ts` consumers.
- In an owned checkout run `mise exec -- bundle exec ace-test fast --module goals`. Compare with `npm run feedback -- fast goals` on the same inputs. Seed one isolated failure, repair it and confirm `--failed <run> --issue F01` then `--affected`.
- Reject an unknown module and a missing DB prerequisite with exit 2. Verify no wider run or successful evidence.

## Scope and references

Read Nervus `guide://nervus/technical-architecture`, `docs/ops/development.md`, `scripts/delivery-preparation.mjs` and `scripts/feedback-scope.mjs`. Protected execution belongs to `8zs.t.f1x.e`.

[Usage scenarios](ux/usage.md)

## Installed candidate evidence

The Nervus worktree started from `1dbd6dd5d4d58ca55bd45b80eb0f628bd0bd3fe2`.
Bundler locked the package built from this slice at `0.29.0.pre.f1x2`.
Its SHA-256 is `5b7b9e709280bbb7eeb1c2d4faea397fe495a80d55b521dacc6692e290413cae`.
The candidate was installed in a separate gem directory without changing the
shared Ruby installation. Node reported 22.22.3.

- Goals Fast worked before CLI dependencies were installed. It selected 11
  files and 178 cases (16 Goals, 162 shared contracts). The native feedback
  reports matched the full title/filename multiset, including three duplicate
  title occurrences. The previous command actually executed and its
  verification reports remained alongside the ACE reports.
- Missing CLI dependencies refused the CLI target with exit 2. After
  installation, the three CLI `.test.mjs` files produced nine passing cases
  in the local Vitest runner. An unknown Fast module refused with exit 2.
- Goals Feat passed 227 cases using independent collection and execution
  Postgres clones. The fixture summary recorded removal of the template and
  both clones. The first isolated macOS attempt discovered the missing Docker
  Compose plugin in the fixture HOME, and the launcher now finds the
  installed standalone launcher when the Docker CLI plugin is unavailable.
- A controlled fail in one Goals test produced one F01 out of two cases.
  After restoring the test, issue replay executed only the failure and listed
  the sibling as filtered in the programmatic report.
- Consumer commit `852655e1fd5cb2dbcdd8aef419e39bea4533b8a1` selects
  2,759 real global Fast cases (1,933 app, 784 CLI, 42 root scripts).
  The first full passing observation used 104.66 seconds. A random
  UUID in the workspace navigation test title previously prevented
  identity reconciliation. The test now creates random data inside its
  body and uses a stable scenario label.
- Explicit Goals E2E passed all four Chromium cases. The cloned fixture
  and template were removed. The reference Mac's first 20 warm one-file
  observations produced wall-clock p95 of 9.373 seconds.
- A controlled rename returned both old and new paths in the affected plan.
  The plan kept browser obligations deferred. A missing database prerequisite
  for explicit Goals Feat exited 2 before test execution.

The final consumer pin is `0.29.0.pre.f1x10` in commit `03fe7d52`.
On that pin Goals Feat passed 227 cases again. Goals E2E passed all four
Chromium cases with the installed browser cache supplied through the
documented `PLAYWRIGHT_BROWSERS_PATH` fixture setting. Without the browser
cache path the isolated launch refused with exit 2.

The first global Fast observation on the final pin passed all 2,763 cases
in 236.919 seconds. The complete series is recorded below.

On the final pin, installed suite run `dda9076e` passed all nine cases
from the three declared CLI `.test.mjs` files through Vitest on Node
22.22.3. The separate `nervus-workspace` run `8fffd40e` passed the
ten `node:test` delivery-preparation cases. Those cases check that a
root `.test.mjs` invocation uses Node and a listed CLI `.test.mjs`
invocation uses the package's Vitest command. The focused run took
147.86 seconds while queued behind an existing invocation. It is
excluded from the controlled warm-edit timing series.

A disposable checkout of `03fe7d52` exercised a removed Goals importer,
a surviving consumer and a new test file. Native graph discovery retained
the removed import edges from the committed fixture. Affected plan
`b19d2e31` listed the new test and surviving consumer under Fast and
deferred feature and browser checks. A focused native collection matched
both project, file and title identities in installed ACE run `d708417e`.
Both cases passed. The native collection recorded no database attempt.

The final installed artifact has SHA-256
`009448deac08b79dde7ccf9d9fdb7ca7a05980e70acc7cce6ff18ba5540f5beb`.
On that pin, the installed Goals run `0863d015` and the previous native
command's run `d537da48` matched all 178 cases across 11 files, including
duplicate title occurrences. The CLI installation was absent. An explicit
CLI selection refused with exit 2 before creating a report.

Fast refused controlled PostgreSQL attempts during collection and during
execution in runs `f74d1e60` and `834439f0`. Both exited 2 with zero
passing cases. Collection refused before the test body ran. The final-pin
Feat run `3cc8024f` removed two independent clones and the template.
E2E run `e99855bc` completed all four Chromium cases with zero retries
and removed its clone and template.

## Phase timing sample

The instrumented `lens.test.tsx` run `95c1aec9` passed two cases
on the final pin. The project lock took 50 ms. Vitest preparation took
1,081 ms, collection 1,397 ms, execution 768 ms and cleanup 9 ms.
Fingerprinting inputs before and after the run took 2,426 ms combined
out of 6,211 ms. The compact formatter emitted 198 bytes. A separate
trace of the same file observed five processes and 714,752 KiB peak
summed RSS. These traces are separate from the comparable p95 series.

Across the first seven ordinary global samples, the app phase took a
median of 192.222 seconds, CLI took 43.794 seconds and root scripts
took 5.089 seconds. In the seventh sample, the app phase took 202.420
seconds. The measured case durations summed to 46.387 seconds across
195 files. The app phase accounts for most of the global wall time.

The twelfth global run `01f7ec82` passed all 2,763 cases in 442.4 seconds
of wall time. While the shared verification lock was occupied, 111 seconds
elapsed between the CLI launcher and its adapter, and 79 seconds between
the root scripts launcher and its adapter. The other workstream recorded
corresponding lock holds of 112.813 and 79.900 seconds. Keep the full
observed wall time in the series and report the contention alongside it.

The thirteenth run `7ba9f8a9` passed the same 2,763 cases in 341.434
seconds. Two more lock windows from the other workstream fell across
the CLI and root scripts stages. The complete app, CLI and scripts
durations were 202.017, 68.539 and 63.768 seconds. The wall time stays
in the series, with the lock windows recorded separately.

The fourteenth run `74f5d058` passed 2,763 cases in 398.788 seconds of
wall time. Its CLI and scripts stages took 150.084 and 30.843 seconds.
The Forgejo workstream recorded lock holds of 109.840 and 26.979 seconds
during those stages while verifying its draft review fix. Keep those
durations alongside the wall time.

## Final timing and delivery evidence

The installed runner `0.29.0.pre.f1x10` on Node 22.22.3 completed both
20-observation series on the reference Mac at Nervus revision `03fe7d52`.
All runs had distinct reports and a passing terminal result. P95 uses
nearest rank on measured wall time.

| Scenario | Runs | Cases per run | Median | P95 | Target | Peak RSS | Peak processes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Global Fast | 20 | 2,763 | 247.828 s | 398.788 s | 60 s | 1,009,232 KiB | 9 |
| Warm Goals file | 20 | 2 | 4.629 s | 4.656 s | 10 s | 738,240 KiB | 5 |

The global minimum was 236.518 s. Global Fast exceeded the target even on
its shortest run. The app phase accounted for most time in the first
seven ordinary observations. The serial CLI and workspace groups also
waited for the shared lock in runs 12–14. All 20 wall times remain in the
calculation. The warm command selected
`nervus-app fast src/mini-apps/goals/lens.test.tsx` and met the target.

The Nervus draft is [PR #334](https://github.com/cs3b/st-nervus-chat/pull/334),
at `1283bfb0f57d0c0a7a4b28d50a46d2731d8d03cc`. The diff after the measured
revision updates two guides and removes trailing blank lines from three
pilot scripts. Documentation coverage and syntax passed. The installed
pilot adapter test passed four cases in run `341ae304`. The previous
Goals Fast route remains available and its result is recorded above.

## Consumer integration

The Nervus workstream included the exact adapter head `1283bfb0` in
[PR #333](https://github.com/cs3b/st-nervus-chat/pull/333). GitHub
published the combined tree on main at `b3ead9df` and closed #334
as delivered through #333. The reviewed and published trees match.
The installed runner remains pinned at `0.29.0.pre.f1x10`. The
separate Linux attempt and its incomplete result are recorded in
[slice e](../e-verify-nervus-on-protected-forgejo/8zs.t.f1x.e-verify-nervus-on-protected-forgejo-main.s.md).
