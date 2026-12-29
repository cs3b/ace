---
id: 8zs.t.f1x.a
title: Recheck mixed projects after edits
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:36"
estimate: TBD
dependencies: [8zs.t.f1x.7, 8zs.t.f1x.8, 8zs.t.f1x.9]
tags: [ace-test, selective-testing, javascript]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/docs/usage.md, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb, ace-test/handbook/workflow-instructions/test/fix.wf.md]
needs_review: false
---

# Recheck mixed projects after edits

## Objective

Let a coordinator verify several repairs together, including effects on previously green consumers across language boundaries.

## Behavioral specification

A Ruby package and two JS workspaces share a contract. One failure belongs to a Vitest case, another to a Node subtest. Each agent can work from one card. The coordinator sees the union of affected cases after the edits, any invalidated successes, and browser work deferred to an explicit request. A changed fixture, test declaration or package outside the edited folder can affect the result.

## Interface contract

`bin/ace-test --affected --plan --base <sha>` explains required, reusable, runnable and deferred work. `bin/ace-test --affected --base <sha>` executes the allowed Fast subset against that same commit. `bin/ace-test --resume <run>` reconciles the original request, retaining separate identities for each engine and project. Moving `origin/main` does not change the recorded comparison base on resume. A missing original base forces an explicit new plan. A stale test ID cannot substitute for a fresh selection.

## Success criteria

- [x] A shared change names its Ruby, Vitest, Node and Playwright consumers. Compare identities and multiplicities against an independent fixture manifest. Exclude one unrelated package.
- [x] Two agents repair disjoint failures. Recheck both and every invalidated consumer once. A renamed importer, deleted test and untracked replacement are accounted for.
- [x] Preserve eligible completed groups across a later crash. Reject stale, interrupted or incompatible evidence. A previously passing group with a newer failure runs again.
- [x] One concise aggregate points to all engine results. No implicit browser run, coverage job, second project queue or process per test. Measure worker peaks with the shared limit set to two across Ruby and nested JS workers. Require at most two active workers, successful cleanup and no lost cases. Record process counts and runtime.

## Vertical slice and resolved questions

Large · Subtask. Start after all three engine branches pass. Unknown cross-package impact requires a broader plan. Missing ownership blocks execution. A successful focused diagnosis never closes the combined review.

## Verification plan

- Unit · Compare required identities against both revisions using name collisions and shared inputs.
- Integration · In a disposable mixed repository, reproduce, repair, interrupt, advance the local tracking ref and resume using [usage scenarios](ux/usage.md). Check executed markers, report references and retained work.
- Failure · Change a common setup file between discovery and result publication. The affected proof must be rejected with the phase and scope identified.

## Verification recorded

- A disposable repository owned one Ruby method, two Vitest cases, one Node case, an unrelated Ruby package and a deferred Playwright scenario. A shared input selected the three consumers through declared files and package dependencies. The independently enumerated identities matched with zero extra cases. The renamed Vitest importer, removed Node file and untracked replacement were all recorded in the plan.
- Two independent repairs removed the deliberately seeded Node and Vitest failures. The new affected run covered all four Fast cases once. The browser and unrelated package produced no markers. The measured run took 3.11 s internally and 3.77 s wall time. It recorded a peak of two test workers. A paused recovery sample observed four processes, including supervisors, and 196,656 KiB summed RSS.
- A hard-killed suite supervisor left two completed group receipts. The child stopped. After the local tracking ref advanced, resume reused three cases and ran one, retaining the pinned base. Changes to the shared input invalidated all three groups. A mid-run input change returned 2 and identified the affected Node group.
- An affected plan identified a compatible prior receipt. A newer Node failure with identical source inputs invalidated that earlier pass. Resuming the old run scheduled Node alone and kept the browser obligation deferred.
- Ruby selector, resume and receipt regression coverage passed 17 feature cases. Package Fast passed 216 cases.

## Scope and references

Follow the shared contract in the task bundle. Use fixture projects here. Project-specific adoption belongs to `8zs.t.f1x.c` and `8zs.t.f1x.d`.
