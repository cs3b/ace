---
id: 8zs.t.f1x.4
title: Check affected packages after repairs
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:31"
estimate: TBD
dependencies: [8zs.t.f1x.3]
tags: [ace-test, selective-testing, minitest]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, .ace/test/suite.yml, ace-test-runner/lib/ace/test_runner/molecules/package_resolver.rb, ace-test-runner/lib/ace/test_runner/molecules/pattern_resolver.rb, ace-test-runner/ace-test-runner.gemspec, ace-test-runner/test/feat/package_argument_test.rb]
needs_review: false
---

# Check affected packages after repairs

## Objective

After several fixes land together, let the coordinating agent check affected consumers and new tests without repeating unrelated package work or relying solely on yesterday's failures.

## Behavioral specification

Compare the final working tree with its merge base against local `origin/main`. Include staged, unstaged, untracked, removed and renamed inputs, considering ownership and dependency edges before and after each change. Combine direct owners, transitive consumers, shared fixtures and declared contract requirements. Show why each case or package entered the plan.

## Interface contract

`bin/ace-test --affected --plan` lists the complete impact, separates eligible Fast work from deferred obligations and names the resolved base. The execution report records that exact base for resumption. `--base SHA` compares directly against that explicit commit. `bin/ace-test --affected` executes the eligible Fast set only. No implicit fetch, heavy run or permission change occurs.

## Success criteria

- [x] A changed helper shared by two packages selects both affected Fast sets and leaves an independent third package untouched. Each common case runs once.
- [x] A new test and consumers of a removed dependency remain visible. Editing two packages together selects the union of their obligations.
- [x] A confirmed empty diff yields an informational plan without execution proof. An empty execution request exits 2.
- [x] Unknown ownership, missing base or unbounded cross-package impact cannot produce an unjustified green result. Give the blocking input and an explicit next action.

## Vertical slice and resolved questions

Large subtask. If precise intra-package dependencies are unknown but the impacted package boundary is proven, select its complete Fast set and explain why. For unresolved cross-package dependencies, require a wider explicit plan. A prior passing diagnostic does not reduce required consumer coverage.

## Verification plan

- Unit · Exercise cycles, shared ownership, a deleted importer, a path rename and conflicting selectors.
- Real CLI · Run `bin/ace-test ace-test-runner feat test/feat/package_argument_test.rb`. In a temporary three-package Git fixture, compare `bin/ace-test --affected --plan` with actual method markers after independent edits.
- Failure · Remove local base history, then repeat with a known commit via `--base`. Verify no execution precedes a valid selection.

## Scope and references

Ruby impact selection and explanation. Keep release qualification separate. [Shared contract](../contract.md) · [Usage scenarios](ux/usage.md)
