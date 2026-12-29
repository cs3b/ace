---
id: 8zs.t.f1x.f
title: Verify PlayaGo in isolated Forgejo jobs
status: pending
priority: medium
created_at: "2026-12-29 10:02:40"
estimate: TBD
dependencies: [8zs.t.f1x.d]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/models/environment_policy.rb, ace-test-runner/test/feat/installed_runtime_subprocess_test.rb]
tags: [ace-test, selective-testing, playago]
parent: 8zs.t.f1x
needs_review: false
---

# Verify PlayaGo in isolated Forgejo jobs

## Objective

Give the PlayaGo.travel operator a comparable Forgejo result and actionable failure evidence that survives disposable worker cleanup. Keep the existing Mac audit, holds and release authority intact during qualification.

## Behavioral specification

Compare Mac and Linux at the same main revision, baseline and dataseed gitlink. The first pilot at `44971de7` stopped after 25 minutes 10 seconds on two editor timeouts. Its trace omitted a parameter row. The Mac completed in 59 minutes 8 seconds. Compare total duration only when both executions finish.

Preserve the trusted controller's application and independent reference checks. ACE accounts for actual tests while the controller retains installation, audit, builds, smoke checks and cleanup. Keep temporary raw output private and export only approved sanitized diagnostics before destroying the worker.

## Interface contract

The controller selects the pinned toolchain before invoking Bundler on the worker. Use `mise exec -- bundle exec ace-test` in a developer checkout.

The isolated operator job runs `bundle exec ace-test full` under the [shared contract](../contract.md). Report the exact source identities, stage, attempt and status. Every pilot result retains `qualifiesRelease: false`. Neither agent credentials nor live deployment settings enter the test environment.

## Success criteria

- [ ] Use the operator-only manual pilot described by `scripts/verification/forgejo/pilot.yml.example`. Invoke ACE for the pilot’s test obligations inside the existing verification stages. Keep the shared `pinned.py` Mac behavior and stage order unchanged. Prove one execution of each required check. Register no workflow in the source repository.
- [ ] Prove frozen-lock installation of Ruby, Bundler and the ACE test group on the Linux image alongside Node 24. Verify Chromium, PostgreSQL, process ownership inspection and MP4 metadata access before loading source.
- [ ] Compare case identities and mandatory steps for SQL, ordinary Vitest, frontend V8, integrations, builds, both smoke checks and independent references. Reconcile platform-specific skips explicitly. Avoid duplicate execution of shared checks.
- [ ] An editor failure identifies file, suite, exact parameter, timing and permitted diagnostic rerun. Missing identity or independence prevents case replay. Only an explicit local file or group may then be suggested. Pilot reports cannot authorize local reruns as protected work. No private fixture content reaches Forgejo logs.
- [ ] Preserve the audit ledger and holds on success, failed setup, interruption and rollback. Demonstrate reversion to the prior approved invocation without launching another release.

## Vertical slice and resolved questions

**Large subtask.** Deliver an independently reviewable pilot through PlayaGo's sequential worktree and PR process. Change active guidance or gates only after parity and a separate operator decision. No deployment, hold removal or new automated dispatch.

## Verification plan

- Extend `python3 -B scripts/verification/test-forgejo-pilot.py -v` to check source drift, duplicate case IDs, stage execution counts, redaction and missing terminal reports. Verify that the Mac invocation is unchanged.
- Exercise `bundle exec ace-test full` inside an authorized disposable pilot. Compare complete results, timings, queue wait and peak memory to matched Mac evidence.
- Reproduce a parameterized assertion failure (ACE exit 1) and unavailable test infrastructure (ACE exit 2). A separate failed host probe must stop before ACE starts. Verify teardown and absence of release proof in each case.

## Scope and references

Read PlayaGo.travel `docs/runbooks/forgejo-pilot.md`, `docs/runbooks/changed-main-audit.md` and `scripts/verification/{pinned.py,forgejo_pilot.py,forgejo/Dockerfile}`. Inspect the host probes added in `c2de9ebb4` and editor change `875b24c04` merged with PR #729 (`c0baea8e3`).

[Usage scenarios](ux/usage.md)
