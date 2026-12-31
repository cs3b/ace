---
id: 8zs.t.f1x.7
title: Repeat exact Vitest failures by identity
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:33"
estimate: TBD
dependencies: [8zs.t.f1x.6]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/models/test_selection_plan.rb, ace-test-runner/lib/ace/test_runner/molecules/selection_verifier.rb, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb]
tags: [ace-test, selective-testing, javascript]
parent: 8zs.t.f1x
needs_review: false
---

# Repeat exact Vitest failures by identity

## Objective

Let an agent reproduce the assigned Vitest failure group after editing the code. No unrelated method with a matching title should run.

## Behavioral specification

A current selection must match the package, project, file, full suite hierarchy and parameter identity of the requested cases. Vitest IDs can move after edits. Reconcile each file's `testIds` with fresh collection and verify the actual results against the selected identities, including multiplicity. A row is eligible after reordering only if its identity remains provably unique.

Strict diagnostic reruns execute fresh cases and link the new result to the original run and issue. They leave broader obligations open. A passing result cannot clear another issue, a coverage requirement or a failed shared setup.

## Interface contract

`ace-test --failed <run> --issue F01` selects one Fast issue. Omitting `--issue` requests all failures within the permitted scope. Repeat an explicit target such as `frontend` for a more expensive run. A unique `file:line` selector can identify one declaration. A parameterized line with several candidates must explain the ambiguity.

## Success criteria

- [x] From two files containing A and B, select only failing A in the first and failing B in the second. Exactly those two cases execute. Selecting one issue executes only its members.
- [x] If one requested file has zero eligible IDs, reject the complete rerun before dispatch. In Vitest 4 an empty list passed to `TestModule.toTestSpecification` can create an unfiltered file request. Delete the requested row in the second file and prove zero test bodies execute in either file.
- [x] An inserted case cannot inherit the prior failure by position. Deleted cases, ambiguous duplicates and stale references return 2 without widening the run.
- [x] An indivisible group or failed shared hook yields a reason and the narrowest safe explicit command. No automatic file rerun occurs.
- [x] Distinguish siblings excluded by the engine filter from selected skips. Recheck identities after collection. A mismatched result inventory or incomplete teardown returns 2 even if every returned assertion passed.

## Vertical slice and resolved questions

Large subtask. Builds on `8zs.t.f1x.6`. The project must establish safe independent selection. Otherwise preserve the file or group for an explicit broader check.

## Verification plan

- Unit · Check identity reconciliation with nested suites, regex characters and reordered rows.
- Real CLI · Run `mise exec -- bundle exec ace-test --failed "$RUN" --issue F01` using the captured fixture run ID before and after repair. Compare execution markers and issue links.
- Failure · Inject a duplicate row and verify zero unintended executions.

## Verification recorded

- An original two-file run recorded two failures. The issue-only attempt executed one case. The combined attempt executed the two requested cases and reported both siblings as filtered. After moving declarations and repairing the assertions, it passed both with the original lineage intact.
- A reordered parameterized table changed the native ID of the saved row. Replay executed just that row. Deletion or duplication of another saved case refused the entire run with zero body markers. A three-row line refused without creating an execution report.
- Two scoped packages shared one suite report. A missing case in the second package stopped the first before its body ran. After repair both failed cases ran once and their green siblings stayed untouched.
- A shared beforeAll failure produced one setup-related card. A Vitest global teardown rejection returned 2 with one observed pass. Replay requires the original explicit frontend target and refuses a group whose independent selection was withdrawn.
- Verified package Fast (214 cases) and the existing Ruby selector feature checks (9 cases).

## Scope and references

Vitest diagnostics only. Mixed-project recovery follows in `8zs.t.f1x.a`. See the [shared contract](../contract.md) and [usage scenarios](ux/usage.md).
