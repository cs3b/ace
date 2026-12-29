---
id: 8zs.t.f1x.d
title: Adopt local checks in PlayaGo
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:38"
estimate: TBD
dependencies: [8zs.t.f1x.b]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/docs/usage.md, ace-test-runner/lib/ace/test_runner/molecules/package_resolver.rb]
tags: [ace-test, selective-testing, playago]
parent: 8zs.t.f1x
needs_review: false
---

# Adopt local checks in PlayaGo

## Objective

Let a PlayaGo.travel developer select a workspace, file or failing case and see actual JavaScript outcomes. At `44971de7` a single Ruby assertion represented the entire Node target with 5,108 active registrations.

## Behavioral specification

Use the project's Vitest ownership, environment annotations and impact rules. Expose all three ordinary projects, SQL and separate coverage obligations. Keep application and independent checks distinct. Establish a measured Fast selection across eligible workspaces. Preserve the entire former Node target under explicit `node`. In this project `node` is a Vitest project, distinct from the `node:test` engine. Show the user which affected work remains outside Fast.

## Interface contract

Run `mise exec -- bundle exec ace-test` for global Fast. Append `@playago/admin frontend` for UI behavior, `@playago/print feat` for integration tests or `--plan --affected` for the local impact report. Preserve the [shared contract](../contract.md). Workspace alone always requests Fast. Plan success supplies no execution evidence.

## Success criteria

- [x] Wire the installed candidate into PlayaGo’s project configuration. After parity replace `test/javascript` adapters and their `.ace/test-runner/config.yml` bindings. Retire the `next` adapter only once `--affected --plan` also preserves its next action, queue and audit diagnostics. Record the consumer change, locked version and tested fallback.
- [x] The locked runner on Node 24 identifies actual Vitest cases, including dataseed. Compare exact identities against the current native inventory. Historical Admin counts were 301 Node, 538 frontend and 59 integration. Print had 139 integrations and zero Fast cases.
- [x] A filtered behavioral pass never satisfies global V8 coverage. Ordinary SQL skips never count as database passes. Real SQL runs retain cluster isolation and cleanup.
- [x] Diagnostic case selection remains distinct from independent reuse. Respect shared hooks, clean-checkout requirements and original execution owners. Re-evaluate outside-package inputs before reuse. Prove that a shared edit requiring a manual refresh with native `--modules` cannot silently reuse stale results through ACE. Preserve the queue and audit holds.
- [x] Use at least 20 comparable observations for each of the two cheap local scenarios. Compare p95 with proposed targets of 60 seconds global and 10 seconds for a small warm edit. Report misses and preserve every full-suite obligation.

## Vertical slice and resolved questions

**Large subtask.** Follow PlayaGo's sequential assignment, dedicated worktree and PR rules. Compare both paths before retiring Ruby command adapters. Change guidance only after parity and separate operator approval. Demonstrate restoration of the previous selection and preserve audit records.

## Verification plan

- Unit-check overlapping annotations, SQL registrations and invalidation after a shared dependency edit.
- Run `mise exec -- bundle exec ace-test @playago/admin frontend --plan`. For a failed editor row without proof of independence, `frontend --failed <run>` must identify the row and refuse with exit 2. Verify a separately requested file or `@playago/admin frontend --resume <run>` with shared setup and a changed dependency.
- With a clean eligible fixture for `packages/print/src/tropical.test.ts`, demonstrate `mise exec -- bundle exec ace-test @playago/print feat --failed <run> --issue F01` executing one independently repeatable case. Add a shared suite hook and confirm that the same request is refused. Compare the former `next` plan and ACE diagnostics for a held audit.
- Confirm Print without a target exits 2 and starts no renderer. A missing parameter identity must never broaden selection.

## Scope and references

Read PlayaGo.travel `vitest.inventory.ts`, `docs/delivery-process.md`, `docs/runbooks/verification-next.md`, `scripts/verification/application-gate.ts` and `scripts/verification/vitest-resume/module-profile.ts`. Forgejo belongs to `8zs.t.f1x.f`.

[Usage scenarios](ux/usage.md)

## Installed scope evidence

The PlayaGo local task is `8zs.t.ij1`, pinned at
`c0baea8e36538223b271b47aa6bd0c7f8b93e016` with dataseed
`dfce5b19cbb87cd9a14ff1a6c7c46481a6ac768c`.
Native ownership found 828 ordinary files across the three Vitest projects;
70 files also require the separately supervised PostgreSQL mode. The normal
skip policy binds 363 case identities to their source bytes.

The installed pre-release candidate on Node 24.22.3 ran the selected Admin
frontend file with 20 passing cases. A bare Print request refused with exit
2 and pointed to `feat`. The first observed global Fast run passed 61 cases
from nine declared scopes in 49.36 seconds. The affected plan retained the
native baseline, queue and the existing full-required audit hold.

All 828 ordinary file owners and environments matched the generated ACE
scopes. Native collection counted 8,334 registrations, including 363
environment-gated skips. The SQL inventory independently found the same
363 database cases across 70 files. The installed ACE adapter's complete
collection matched all 8,334 native identities across 828 files, with no
missing or extra registrations.
Native counts were 301 Node, 538 frontend and 59 integration for Admin,
139 integration for Print and 423 integration for dataseed. Fast was
verified to ignore a local dotenv sentinel, and a shared-source edit
forced a fresh group on resume. A representative PostgreSQL application
test passed with a separate native receipt and fixture cleanup confirmed.
The reference Mac's 20 warm one-file observations produced a wall-clock
p95 of 4.016 seconds.

An isolated Tropical fixture produced one failing `color / classic`,
`2 mm bleed` row out of 98 real cases. After restoring the source,
`--failed <run> --issue F01` passed that row and filtered the other 97.
The same replay request with a shared suite hook exited 2 before
executing any case.

A controlled Admin frontend run reported the exact failing
`experience / media` row. Independent replay refused with exit 2
and supplied the explicit file selection. It started no case.

## Final candidate timings

Consumer commit `9907cd075` pins `0.29.0.pre.f1x10`. On the reference
MacBookPro18,2 (arm64, 64 GiB), 20 global Fast observations passed all
61 cases with nearest-rank wall-clock p95 of 35.299 seconds, median
29.677 seconds and maximum 36.155 seconds. In 20 warm checks of one
Admin file the p95 was 3.835 seconds and maximum 3.840 seconds. The
global and warm targets were 60 and 10 seconds. The peak observed sum
of child-tree RSS was 909552 and 337072 KiB in the two series.

## Legacy adapter retirement

On candidate commit `9a0e325a3` with baseline `c0baea8e3`, a disposable
checkout used the exact native registration witness. The structured
`ace-test --affected --plan` report equaled the native plan, including
55 phases, 828 groups, 8,334 runnable case identities, the next action,
queue snapshot and full-required hold. The former Ruby next adapter
reported the same plan digest and passed its assertion. Installed
`ace-test next` returned a passing script operation.

Commit `52588255a` retired the wrappers. Live discovery removed only
four aliases from the captured inventory, with the exact Vitest ownership
and all 55 required audit phases and identities preserved. The two
inventory and next-plan files passed 24 cases, and the previous npm Node
command passed all five cases in the scoped Admin file. When live
PlayaGo main advanced to `d73d2ca7c`, ACE recorded the two distinct
baselines, the live queue and the full-required hold in its unavailable
diagnostic without starting work.

The local branch was rebased onto `d73d2ca7c`. On the new base,
`5dc58f63` reuses the inventory's clean Python search path and accounts
for the two platform-specific sandbox checks. The installed macOS run
`0764448e` passed 24 cases, including the macOS guard, and skipped the
Linux-only case. All 363 ordinary SQL skip identities were retained.
The affected plan `8e66051f` confirmed matching bases and the audit
hold. It reported the missing current registration witness and the
active audit in the queue.

The focused Admin run `f4110034` passed three cases from
`place-editor-media.test.tsx`. The native V8 inspector returned the
same pending result before and after the run. The ordinary
`event-inventory.postgres.test.ts` run `45472970` skipped its one case
and exited 2 with no passing cases. A separate PostgreSQL 16 run of the
same file passed its one case and recorded disposable cluster cleanup.

An instrumented run of the five Admin date-time cases on `5dc58f63`
measured 307 ms for Vitest preparation, 131 ms for collection,
112 ms for execution and 4 ms for cleanup. The direct package
selection acquired no project verification queue slot. Fingerprinting
inputs before and after the run took 4,330 ms combined out of 5,006 ms.
The compact formatter emitted 205 bytes. This run is separate from
the 20-observation warm timing series.

A separate warm trace attributed 1.151 of the 2.592 seconds spent in
both fingerprints to the two installation tree scans. The 1,604
source file digests took 0.137 seconds. Trial scans preserved the same
digest. Warm timings overlapped across the existing glob, a simpler
path filter and a traversal that prunes cache directories.

## Collection guidance while verification is queued

Plan `fe692e40` on `5dc58f63` matched the entire native JSON result
while audit job 771 was active. It preserved the queue and the existing
full-required hold. Both planners suggested collecting the missing
inventory despite that active job. Commit `0b965490` makes both plans
advise waiting while verification is active or queued, including when
the current inventory is missing or invalid. Collection is available
when only detached jobs remain. All 15 focused planner tests passed on
installed ACE. Job 771 passed, and the audit hold was absent after it
finished.

## Current inventory and plan parity

The native collector verified commit `0b965490` against published main
`d73d2ca7c`. It registered 8,336 normal cases with 364 expected skips,
plus 363 SQL cases. It accounted for 742 application files, 86
independent files and 301 controls. The collection witness used key
`5ad99f2a75505a45ae76a5df8ecd2d82cbc2f3c25b8b2b540dcd6a30a718a979`.

Installed ACE plan `4483ec97` matched the full native JSON, including
55 phases, 828 groups, 8,335 selected cases, 123 retained case results
and the exact queue snapshot. The audit hold was absent before and
after planning. Both planners showed the application gate plan as the
next step. The plan digest is
`535e5760b681cc413988f4c2e53196034b46d1e493a20313dbbb09cde97775eb`.
Commit `a09bf1ea` changes the two user guides to point to
`--affected --plan`. The inventory and parity evidence belong to
`0b965490`.

## PostgreSQL fixture timezone

On the owned adoption checkout, `mise run verify:app` queue job 772
passed 362 of 363 SQL cases. The native MCP grants test saw an expiry
3,601 seconds below the 90-day limit when the private PostgreSQL server
inherited `Atlantic/Canary` and the interval crossed daylight saving.
The case and its implementation were identical to the published base.
The scoped native supervisor passed all eight cases in the file with
`TZ=UTC`.

The adoption commit `4d57d4d4` and the corresponding pilot commit
`63cabd1f` pin UTC in the private fixture, matching the protected audit
environment. The same file passed all eight cases again with a regional
timezone in the caller. PostgreSQL reported UTC, the native case
inventory matched and the temporary fixture was removed. The test
conditions and production code stayed the same.

The PostgreSQL stage of the repeated application gate, queue job 773 at
`4d57d4d4`, passed all 363 cases in 70 files. The phase finished in
528.26 seconds.
The gate then stopped because the older local dependency installation was
missing Web's locked Vite React plugin. A clean `npm ci` restored the
lockfile's dependency set, and `npm run typecheck:live` passed. The full
branch gate remains required.

## Verified adoption draft

Queue job 775 passed `mise run verify:app` at
`4d57d4d4c72036ff776454471198baee3c8caa1a` on
`d73d2ca7cfe3f61f648c97e8480ddec9192fbfdf` with the locked npm
dependencies restored. It waited 426.053 seconds for admission and ran
for 1,875.715 seconds. The dependency audit, lint, live type checks,
inventory and public isolation passed. The native counts were 363 SQL,
4,189 Node, 1,437 frontend and 1,303 ordinary integration passes. The
ordinary run reported 363 SQL skips and one platform skip. All five
builds and both browser smokes passed.

[Draft PR #731](https://github.com/cs3b/st-playago-travel/pull/731) is open
against main. The remote identities, title and full body matched the
recorded intent. Assignment `8zsijm` records the successful gate and
draft delivery. The earlier failed attempts remain recorded above.
