---
id: 8zs.t.f1x.9
title: Select Playwright cases by browser project
status: pending
priority: medium
created_at: "2026-12-29 10:02:35"
estimate: TBD
dependencies: [8zs.t.f1x.7]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/docs/usage.md, ace-test-runner/lib/ace/test_runner/molecules/pattern_resolver.rb, ace-test-runner/lib/ace/test_runner/models/test_selection_plan.rb, ace-test-runner/test/fast/molecules/cli_argument_parser_test.rb, ace-test-runner/test/fast/molecules/pattern_resolver_test.rb]
tags: [ace-test, selective-testing, javascript]
parent: 8zs.t.f1x
needs_review: false
---

# Select Playwright cases by browser project

## Objective

Let an agent request a specific Playwright scenario in a known browser project, diagnose its first failure and repeat it without accidentally starting the rest of the browser matrix.

## Behavioral specification

Resolve `e2e` only for an explicitly declared Playwright owner. In a Ruby-only package keep the `ace-test-e2e` guidance. In mixed repositories exclude ACE scenario files and refuse ambiguous ownership. Only explicit `e2e` selection can launch the fixture's browser scenarios locally. Respect project-owned setup, dependencies, isolation and teardown. Identify cases by project, browser, spec path, declaration location, nested title, variant and current Playwright ID. Preserve each attempt and link available traces, screenshots and diagnostics through the private report.

An agent can inspect scope before committing resources. If current discovery is unavailable, explain what is needed without starting browsers, servers, installations or arbitrary code during planning.

## Interface contract

The fixture maps `checkout-chromium` and `checkout-webkit` to separate browser projects. `ace-test e2e --module checkout-chromium e2e/cart.spec.ts:24` selects a single declaration within Chromium. `ace-test e2e --failed <run> --issue F01` requires a freshly verified independent case. Omitting `e2e` cannot authorize the retry.

## Success criteria

- [ ] Keep `system` and `all-with-e2e` unsupported. Exercise the same selector against a Ruby-only package, a mixed root and a declared Playwright project. Neither `all` nor an implicit target selects browser tests.
- [ ] Fast, list and plan start no browser resources. A bare browser path, unknown project or ambiguous location yields no execution.
- [ ] Identical file and title across browsers produce distinct identities. Only the requested case and declared prerequisites run. Report prerequisite outcomes separately.
- [ ] A deliberate assertion failure returns 1 on the first attempt with zero automatic local retries. A successful focused rerun preserves the earlier failure and leaves other browser obligations open.
- [ ] Serial groups and shared state that prevent independent replay produce an explicit safe group suggestion. A missing required case, failed setup, lost worker, unexpected skip or failed cleanup cannot qualify a run.

## Vertical slice and resolved questions

Large subtask. Builds on `8zs.t.f1x.7`. Browser projects remain distinct from ACE's separate agent-driven E2E scenario runner. No live targets are required.

## Verification plan

- Unit · Check identity collisions, dependency and retry accounting.
- Real CLI · Use an isolated local page and two preinstalled browser projects. Exercise `mise exec -- bundle exec ace-test e2e --module checkout-chromium e2e/cart.spec.ts:24` and inspect actual start markers, failure cards and cleanup.
- Failure · Break teardown and verify exit 2 with the affected group unresolved.

## Scope and references

Generic Playwright fixtures only. Follow the [shared contract](../contract.md) and [usage scenarios](ux/usage.md).
