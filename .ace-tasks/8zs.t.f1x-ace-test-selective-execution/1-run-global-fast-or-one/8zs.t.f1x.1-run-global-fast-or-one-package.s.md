---
id: 8zs.t.f1x.1
title: Run global Fast or one package
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:28"
estimate: TBD
dependencies: [8zs.t.f1x.0]
tags: [ace-test, selective-testing, minitest]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, .ace/test/suite.yml, .ace/test/runner.yml, ace-test-runner/lib/ace/test_runner/suite/process_monitor.rb, ace-test-runner/test/feat/default_target_selection_cli_test.rb, ace-test-runner/test/feat/explicit_file_execution_test.rb, ace-test-runner/lib/ace/test_runner/rake_task.rb, Rakefile]
needs_review: false
---

# Run global Fast or one package

## Objective

Let an agent check every approved Fast case or narrow to one Ruby package without remembering suite topology, invocation directory or task-specific aliases.

## Behavioral specification

A bare invocation from the repository root or a nested checkout directory selects the same global Fast set, even on a clean tree. Resolve the nearest owning repository and honor its configured package inventory. An explicit package narrows the request to that package's Fast set. Deduplicate overlapping selectors within each commissioned entry. Keep separately commissioned entries distinguishable.

## Interface contract

`bin/ace-test` and `bin/ace-test fast` agree. `bin/ace-test ace-test-runner` restricts the package. `--module` narrows to a declared functional scope including its required Fast contracts. Use `--package <name>` to request a package whose name collides with a target and `--target <name>` to request the target. `--list` shows available scopes. `--plan` shows selection, exclusions, reasons, anticipated costs and a detailed report path. A valid inspection exits 0 without test evidence. Neither inspection runs tests or imports a suite to discover cases.

## Success criteria

- [x] A two-package Fast run executes exactly the approved case set once, with zero database, browser, installation, full coverage, build, external service or Feat activity.
- [x] Suite workers stay inside their assigned package. Bind the package explicitly in the root package task, package Rakefiles, `RakeTask` and `ace-assign` subtree verification. Working directory alone cannot establish that scope. Prove these callers never recursively schedule the suite.
- [x] Replace the file-overrides-target behavior in `explicit_file_execution_test.rb`. A Feat file alone or paired with `fast` exits 2 before loading any file. The same file with `feat` runs once. Keep the existing rules for method lines and deduplication.
- [x] Measure active workers in an overlapping two-package fixture. Honor the shared cap even when each child requests parallel execution.
- [x] Explicit `feat` and `all` retain documented boundaries. An unknown owner, ambiguous package/target name or unclassified test produces an actionable selection error.
- [x] Global Fast documents each declared integration-only package. Selecting one directly for Fast exits 2 and identifies the valid target.

## Vertical slice and resolved questions

Large subtask. Global Fast is independent of changes. Resolve name collisions with `--package`. Missing dynamic inventory requires explicit discovery. Never let a time budget silently trim the set.

## Verification plan

- Unit · Compare root, nested, overlapping and colliding package selectors.
- Real CLI · Run `bin/ace-test ace-test-runner feat test/feat/default_target_selection_cli_test.rb`. Check fixture method markers against the plan and `bin/ace-test-suite --target fast` on the same fixtures.
- Failure · Request a Feat-only file with Fast and verify zero loads. Check that absent inventory cannot trigger execution. Inspect child arguments and execution markers for `ace-assign/lib/ace/assign/organisms/assignment_executor.rb`, a package Rake task and a suite worker.

## Scope and references

Cover Ruby selection, package entry points and read-only inspection. [Shared contract](../contract.md) · [Usage scenarios](ux/usage.md)
