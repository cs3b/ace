---
name: test-fix
description: Diagnose test failures and verify targeted fixes with ACE Test
allowed-tools: Read, Edit, Write, Bash, Grep, Glob
doc-type: workflow
title: Fix Tests Workflow
purpose: fix-tests workflow instruction
ace-docs:
  last-updated: 2026-12-29
  last-checked: 2026-12-29
---

# Fix Tests Workflow

## Goal

Apply targeted fixes for failing automated tests based on an existing failure analysis report.

This workflow is execution-only. Root cause classification is handled by `wfi://test/analyze-failures`.

## Hard Gate (Required Before Any Fix)

Do not apply any fix until an analysis report exists with:
- failure identifier
- category (`implementation-bug`, `test-defect`, `test-infrastructure`)
- evidence
- fix target
- fix target layer
- primary candidate files
- do-not-touch boundaries
- confidence

If analysis is missing or incomplete, stop and run:
```bash
ace-bundle wfi://test/analyze-failures
```

## Required Input

Use the output section from `test/analyze-failures`:
- `## Failure Analysis Report`
- `## Fix Decisions`
- `### Execution Plan Input`

## Autonomy Rule

- Do not ask the user to choose fix target, category, or rerun scope.
- If analysis is incomplete, auto-complete missing decision fields via local evidence (logs, tests, source/test files), then proceed.
- Only stop for hard blockers (missing files/tools/permissions).

## Fix Procedure

1. Pick the first prioritized failure from analysis
- Use the "Primary failure to fix first" item
- Confirm category and fix target
- Apply the "Chosen fix decision" and primary candidate files directly

2. Apply category-specific fix

### Category: implementation-bug
- Fix application/implementation code
- Update/add tests only as needed to capture intended behavior

### Category: test-defect
- Fix assertions, fixtures, setup, or test expectations
- Keep product code unchanged unless new contradictory evidence appears

### Category: test-infrastructure
- Fix setup/isolation/tooling/configuration issues
- Keep behavior/spec expectations unchanged unless analysis is revised

3. Verify the specific fix
- Run the failing test(s) first
- Run related tests second

4. Re-check classification if verification contradicts analysis
- If new evidence invalidates original category, return to `test/analyze-failures`
- Update analysis report and re-select a new autonomous chosen fix decision before continuing

5. Iterate until failures are resolved
- Fix one prioritized failure at a time
- Keep changes scoped to the active failure

## Verification Sequence

```bash
# Repeat the issue assigned to you.
ace-test --failed RUN --issue F01

# Plan the combined change and verify its affected Fast scopes.
ace-test --affected --plan
ace-test --affected

# Finish the original groups after an interrupted run.
ace-test --resume RUN
```

For an explicitly expensive original scope, repeat its target with
`--failed` or `--resume`. Read the concrete summary path. Open the assigned
issue card and its private evidence only as needed. A passing diagnostic
must still leave unrelated obligations visible in the affected plan.
Run broader targets when the assignment or release policy requires them.

## Required Output

```markdown
## Fix Execution Summary

| Failure | Category | Change Applied | Verification | Result |
|---|---|---|---|---|
| ... | ... | ... | command + output summary | pass/fail |
```

If unresolved:

```markdown
## Blockers
- Failure: ...
- Why unresolved: ...
- New evidence: ...
- Re-analysis required: yes/no
```

## Success Criteria

- Fixes are traceable to analyzed failures
- Verification commands and outcomes are documented
- No speculative fixes outside analyzed scope
- No user clarification was required for fix targeting/scope in normal flow
- The requested affected checks pass and any deferred obligations are recorded
