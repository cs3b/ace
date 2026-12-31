---
id: 8zs.t.f1x.8
title: Distinguish Node subtests from script checks
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:34"
estimate: TBD
dependencies: [8zs.t.f1x.6]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/docs/usage.md, ace-test-runner/lib/ace/test_runner/models/environment_policy.rb, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb]
tags: [ace-test, selective-testing, javascript]
parent: 8zs.t.f1x
needs_review: false
---

# Distinguish Node subtests from script checks

## Objective

Let an agent diagnose native Node tests and explicitly declared JavaScript checks through ACE without mistaking a script exit for a test count.

## Behavioral specification

Resolve ownership using the package and its test declarations. A `.test.mjs` file can belong to Vitest or `node:test`. Use the actual runtime's selection capabilities. Preserve the nested names, location, status and duration of Node cases. Keep parent suite failures attributable to their failed children without counting one assertion as multiple independent defects.

A project may also expose an ordinary JavaScript verification script as a named operation. Show the operation, exit, duration and private diagnostic link. A script without case evidence contributes zero cases. Printed TAP fragments, shell commands or success counts cannot create evidence.

## Interface contract

`ace-test fast scripts/routes.test.mjs` requests the exact declared Fast file. `ace-test --failed <run> --issue F01` can repeat an independently identifiable failed Node subtest. `ace-test assets` selects the fixture's explicit script target. Unsupported case selection returns 2 with the smallest safe alternative.

## Success criteria

- [x] A fixture containing Vitest and Node files with identical extensions routes each once to its owner. Conflicting declarations stop before either suite starts.
- [x] Two suites contain a child called “save”. Where the engine supports independent nested selection, a qualified rerun reaches only the failed child. Otherwise refuse with exit 2 before any test body starts and suggest the smallest safe explicit scope. Preserve parent context, skip, todo, cancellation and hook outcomes.
- [x] A dynamic or duplicated name that cannot be targeted independently triggers refusal without widening execution. A child process lost before completion has no passing proof.
- [x] A declared script can pass as one operation. Report its actual failed check separately from a missing executable or infrastructure error. No arbitrary script names or commands from prior reports are executed.

## Vertical slice and resolved questions

Medium subtask. Builds on `8zs.t.f1x.6`. Script-only checks require explicit scope unless independently classified Fast. No per-case rerun exists for an opaque operation.

## Verification plan

- Unit · Check owner conflicts, nested failures and ambiguous names.
- Real CLI · On Node 22 and 24, exercise `mise exec -- bundle exec ace-test fast scripts/routes.test.mjs` in an isolated fixture. Verify exact execution markers and issue detail.
- Failure · Exercise both supported and unavailable nested selection. Repeat with misleading output and a terminated child. Neither can manufacture a pass.

## Verification recorded

- Node 22.22.3 and 24.18.0 each reported one independent failure for the private suite's save case. Exact replay after repair ran only that case. Dynamic registration refused before a body ran. The verified exact selector uses local TypeScript to check literal declarations. Other cases remain available at file scope.
- Vitest and Node each ran one .test.mjs file in a mixed Fast request. Assigning the Vitest file to both engines refused before either emitted a body marker.
- A Node skip and todo were recorded separately. A failed shared hook and a signal-terminated Node test worker both returned 2 without a passing result.
- An opaque script that printed a fabricated test count recorded zero test cases and one operation. The passed, failed and signal-terminated operation paths returned 0, 1 and 2. A fixture PATH without Node returned 2 before script launch.
- Package Fast passed 215 cases, including the dual-owner regression.

## Scope and references

Generic Node repositories and declared operations. Follow the [shared contract](../contract.md) and [usage scenarios](ux/usage.md).

## Script counts and replay diagnostics

The Nervus pilot exposed a misleading `0/0` for a successful script.
Commit `d5389a389` reports operations alone when ACE observes no cases.
For a mixed run, the summary keeps the native test counts separate.
Resuming a single package now retains its operation counts.

The installed `0.29.0.pre.f1x15` fixture on macOS with Node 22.22.3
and Linux arm64 with Node 24.22.3 ran two Fast operations. A script
printed a fabricated count of 4,727 tests. Both reports retained zero
test cases. A mixed target ran one native case and one operation.
Both resumes on each platform used zero workers and left the execution
marker unchanged. On macOS a failed operation returned 1 and
`--failed 23e7d0bf --issue F01` returned 2 with the diagnostic card
path. It launched no broader target.
