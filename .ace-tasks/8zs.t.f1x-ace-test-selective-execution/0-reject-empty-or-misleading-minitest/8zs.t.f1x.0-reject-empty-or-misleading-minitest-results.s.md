---
id: 8zs.t.f1x.0
title: Reject empty or misleading Minitest results
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:24"
estimate: TBD
dependencies: []
tags: [ace-test, selective-testing, minitest]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/organisms/test_orchestrator.rb, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb, ace-test-runner/test/feat/suite/execution_evidence_test.rb, ace-test-runner/test/feat/missing_file_selector_cli_test.rb, ace-test-runner/test/feat/execution_verdict_cli_test.rb, ace-test-runner/lib/ace/test_runner/molecules/config_loader.rb]
needs_review: false
---

# Reject empty or misleading Minitest results

## Objective

Give an agent a trustworthy verdict when asking for one Ruby test or a commissioned suite. The first deliverable prevents a green result when nothing ran.

## Behavioral specification

Validate every selector before loading tests. Report the offending argument on invalid input, with no run directory for a preflight refusal. A missing explicit config or invalid target definition cannot silently fall back to built-in defaults. A missing file, unsupported extension, ambiguous line, invalid configuration or unknown target must never disappear into the default package run. Distinguish an empty selection, files with no runnable methods, an entirely skipped selection and a process that never finished. Preserve observed case identities and skip reasons even on a failed attempt.

## Interface contract

`bin/ace-test PACKAGE TARGET FILE.rb:LINE` executes the matching Minitest method. A completed pass exits 0. An observed test failure exits 1. Invalid inputs, incomplete results and unsafe selection exit 2. SIGINT exits 130. The command, saved result and `bin/ace-test-suite` must agree on each verdict.

## Success criteria

- [x] A valid file paired with a missing file in either order starts zero tests.
- [x] Empty targets, zero executed methods, unexpected skips and missing completion evidence cannot certify success. Reject skips by default. Identify and exercise allowed platform-specific skips alongside executed methods. An all-skipped request still exits 2.
- [x] A controlled `--fail-fast` stop after a real assertion failure exits 1 with the remaining groups pending. An unobserved exit or missing required cleanup changes that verdict to 2. Verify both with direct, subprocess, per-file and batch fixtures.
- [x] A worker's stale report, forged summary text or successful output followed by a crash cannot override the observed process outcome.
- [x] Repeated suite entries retain distinct identities. Saved and unsaved modes reach the same verdict without consulting `latest`.

## Vertical slice and resolved questions

Medium subtask. Deliberately retire the existing successful empty-selection expectation, including in single-batch suite workers. Preserve selection of valid explicit Ruby files and unambiguous method locations. An incomplete verdict takes precedence over observed failures while preserving their details.

## Verification plan

- Unit · Exercise selection and zero-count verdicts with a malformed target and an all-skipped file.
- Real CLI · Run `bin/ace-test ace-test-runner feat test/feat/suite/execution_evidence_test.rb`. Compare grouped, isolated and suite runs against fixture execution markers.
- Failure · Run `bin/ace-test ace-test-runner feat test/feat/missing_file_selector_cli_test.rb`. Include an unsupported TypeScript selector and a terminated child with a stale passing receipt.

## Scope and references

Cover execution evidence at the Ruby boundary. Integration policy belongs to 8xb.t.k3v.7. [Shared contract](../contract.md) · [Usage scenarios](ux/usage.md)
