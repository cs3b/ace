---
id: 8zs.t.f1x.2
title: Report failures within one kilobyte
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:29"
estimate: TBD
dependencies: [8zs.t.f1x.1]
tags: [ace-test, selective-testing, minitest]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/molecules/report_storage.rb, ace-test-runner/lib/ace/test_runner/suite/simple_display_manager.rb, ace-test-runner/lib/ace/test_runner/organisms/agent_reporter.rb, ace-test-runner/test/fast/molecules/progress_report_links_test.rb]
needs_review: false
---

# Report failures within one kilobyte

## Objective

Let one agent triage a large run and delegate independent failures without sending raw logs or unrelated case details to each collaborator.

## Behavioral specification

Return a compact verdict with scope, run identity, counts, duration and a concrete report location. Preserve all failed methods and blocked groups on disk. A failure card identifies the owning scope, affected cases, location, short diagnostic, safe reproduction scope and private evidence links. An agent should be able to read just that card and understand the task. No collaborator is contacted automatically.

## Interface contract

By default `bin/ace-test` and `bin/ace-test-suite` emit one line on success and at most five lines on failure, including diagnostics. Combined stdout and stderr stay within 1,024 UTF-8 bytes per invocation. Give aggregate counts, abbreviated issue IDs such as `F01` and the report pointer priority. The default stays compact even if inherited configuration names a progress reporter. `--quiet` keeps the compact verdict and suppresses optional detail. Explicit progress, profiling, verbose and JSON modes may show extra detail while preserving the same exit and selection.

## Success criteria

- [x] With stopping thresholds and fail-fast disabled, one hundred independent failures produce 100 reachable cards despite console truncation or `--max-display`. Every index link resolves.
- [x] Forty cases blocked by one failed setup produce one cause with affected IDs and distinct unexecuted counts. Unrelated timeouts remain separate.
- [x] No progress animation, child output, raw stacks, terminal control sequences or fixture secrets leak into the default result. Redact sensitive details before sharing cards.
- [x] An explicitly unsaved run (`--no-save-reports`) reports that limitation without dangling links. Failure to save a required report exits 2.

## Vertical slice and resolved questions

Medium subtask. Apply the limit to the whole command, including all package workers. Follow the run identity through concurrent attempts. Preserve every individual result even when a shared cause explains several failures.

## Verification plan

- Unit · Check stable grouping, long multibyte paths and a control character embedded in an exception.
- Real CLI · Run `bin/ace-test ace-test-runner fast test/fast/molecules/progress_report_links_test.rb`. Measure both streams in CLI fixtures covering 0, 1 and 100 failures plus a large passing suite.
- Failure · Simulate unwritable reports and conflicting child outcomes. Verify honest exit status and no misleading link. Compare default, quiet, explicit progress, JSON and unsaved modes on identical failures. Confirm the limit also applies to preflight and setup errors.

## Scope and references

Existing run reports own these facts. Assignment-level analysis remains with 8xb.t.k3v.1. [Shared contract](../contract.md) · [Usage scenarios](ux/usage.md)
