---
id: 8zs.t.f1x.3
title: Rerun only failed Minitest methods
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:30"
estimate: TBD
dependencies: [8zs.t.f1x.2]
tags: [ace-test, selective-testing, minitest]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/molecules/selection_resolver.rb, ace-test-runner/lib/ace/test_runner/molecules/selection_verifier.rb, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb, ace-test-runner/test/fast/molecules/selection_verifier_test.rb]
needs_review: false
---

# Rerun only failed Minitest methods

## Objective

Let a repair agent verify a single problem or all observed Ruby failures from one specific run, even while other agents write newer reports.

## Behavioral specification

Resolve the saved run in the current repository and checkout. Before executing any case, match the requested failures against current Minitest declarations by commissioned suite entry, package, file, class and method. Repeating the same package under a different fixture must retain its own identity. A shared assertion helper's location cannot select a test. Preserve the seed and relevant fixture context when safe. Report every selected identity, the source attempt and a new verdict.

## Interface contract

`bin/ace-test --failed RUN` executes all failed Fast methods afresh. `--issue F01` restricts the request to that run's issue. A heavier attempt requires its original explicit target, such as `bin/ace-test feat --failed RUN`. Accept full IDs and unambiguous short references. Refuse mixed scopes, missing cards or a request with no failed methods before starting tests.

## Success criteria

- [x] Three failing methods across two files rerun once each. A fourth, similarly named passing method never runs.
- [x] Selecting a card with two failures executes only its two identified cases. A different concurrent run cannot redirect the request.
- [x] Observed method identities match the requested multiset. The fresh result links its parent and leaves all earlier failures intact.
- [x] Removed, ambiguous or unsafe cases exit 2 with the smallest safe next action. No fallback to a whole file, regex approximation or automatic retry.

## Vertical slice and resolved questions

Medium subtask. Edits to the code under test are expected. Recheck declarations after line shifts. A stale report, renamed method, setup-only error or inseparable group requires explicit replanning. Passing this diagnostic closes only the observed symptom.

## Verification plan

- Unit · Check duplicate class/method names, literal metacharacters, moved declarations colliding run prefixes and the same method commissioned twice with different fixtures.
- Real CLI · Run `bin/ace-test ace-test-runner fast test/fast/molecules/selection_verifier_test.rb`. In a deliberate regression fixture, repair two cases and repeat their issue. Compare actual method markers with the card.
- Failure · Supply another checkout's report, a corrupt index and a renamed test. Assert exit 2 with zero executions.

## Scope and references

Minitest case selection and report-driven diagnosis only. [Shared contract](../contract.md) · [Usage scenarios](ux/usage.md)
