---
id: 8zs.t.f1x.6
title: Run native Vitest cases by workspace
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:33"
estimate: TBD
dependencies: [8zs.t.f1x.5]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/docs/usage.md, ace-test-runner/lib/ace/test_runner/molecules/package_resolver.rb, ace-test-runner/lib/ace/test_runner/models/environment_policy.rb, ace-test-runner/lib/ace/test_runner/molecules/config_loader.rb, ace-test-runner/.ace-defaults/test-runner/config.yml]
tags: [ace-test, selective-testing, javascript]
parent: 8zs.t.f1x
needs_review: false
---

# Run native Vitest cases by workspace

## Objective

Let an agent enter a JavaScript or TypeScript repository and run the intended Vitest cases through the same command used for Ruby. Each reported result must identify an actual test.

## Behavioral specification

Recognize a standalone package, scoped npm workspaces and independent app and CLI roots without a shared workspace. Respect the project's installed Vitest 4 version, configuration, file ownership, project names and environments. A directory can contain several projects with different costs. Only cases assigned to Fast run by default. Discover candidate roots from package manifests, including scoped names and roots without a Ruby `test/` directory. Resolve actual engine and cost from the project’s declared mapping. Never use a filename extension or the presence of a dependency alone to classify a test as Fast.

Show which package, Vitest project and environment own a selection. Retain the full suite path, parameter row, occurrence, engine ID, location, duration, outcome and actionable failure detail for every case. Keep logs private and the shared terminal budget intact.

## Interface contract

`ace-test @demo/editor --list` describes available targets. `ace-test @demo/editor frontend --plan` previews the selection. Neither executes tests or issues a passing result. `ace-test @demo/editor` runs Fast. Adding `frontend` explicitly admits the fixture's UI tests. An exact file narrows that scope further.

## Success criteria

- [x] Publish and exercise a minimal consumer example using the existing `.ace/test-runner/config.yml` cascade. Show package name, root, local engine and project, Fast allowlist, more expensive targets and a module with a shared contract. Explain how to configure a newly detected JS project. Duplicate names, conflicting roots and missing Fast policy get a specific diagnostic before dispatch.
- [x] The standalone, workspace and split-root examples agree with native case inventories, including identical titles in different projects. Each selected case runs once.
- [x] A passing file with three cases reports three passes. One failing assertion identifies that case and returns 1. Skips, todos and setup failures remain distinguishable.
- [x] Missing dependencies, conflicting owners, missing required cases, unhandled errors and broken completion return 2. No implicit package installation, watch session, snapshot rewrite or broad npm script runs.
- [x] Fast and read-only previews leave database, browser and coverage markers untouched.

## Vertical slice and resolved questions

Large subtask. Start after Ruby acceptance in `8zs.t.f1x.5`. An unknown cost classification requires explicit project guidance. When a dynamic inventory is unavailable, suggest the explicit scoped target or the project’s scoped collection command. Never run full discovery as a side effect of a preview.

## Verification plan

- Unit · Check package and target intersections with overlapping paths.
- Real CLI · Exercise `mise exec -- bundle exec ace-test @demo/editor frontend` in a disposable workspace with a noisy failing UI test. Compare native results with ACE and repeat after repair.
- Failure · Remove the local runner and verify refusal before any unrelated command starts.

## Verification recorded

- Package Fast passed 214 cases, including config-only ownership, discovery without policy, duplicate names and package/target/module intersections.
- The standalone fixture matched the native Vitest listing of three UI cases, including two identical titles. The failing assertion returned 1 and stored 50,001 bytes of child output privately. It passed all three after repair. Fast ran two parameter rows.
- A scoped npm workspace and separate app and CLI installations ran six cases from within the app checkout using Vitest 4.1.9 and 4.1.12. The suite recorded six fresh cases and a peak of one worker. Withholding the workspace installation refused global Fast before producing a suite receipt. Database and browser markers remained absent.
- Unexpected skip and todo outcomes were recorded separately and returned 2. A module import error, unhandled rejection and clean child exit without completion also returned 2. Configured watch and coverage remained disabled, and a missing snapshot produced a test failure without generating a snapshot file.

## Scope and references

Generic Vitest repositories only. Exact case reruns belong to `8zs.t.f1x.7`. Follow the [shared contract](../contract.md) and [usage scenarios](ux/usage.md).
