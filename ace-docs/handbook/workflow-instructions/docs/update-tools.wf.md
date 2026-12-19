---
doc-type: workflow
title: Maintain the tools index and its procedures
purpose: Keep tools discoverable without loading unrelated procedures
ace-docs:
  last-updated: 2026-12-19
  last-checked: 2026-12-19
---

# Maintain the tools index and its procedures

## Find the owner

Read project instructions and the index in `docs/tools.md`. Follow the link for
the operation being changed. Inspect the active configuration, command help or
tests for that operation. Respect the project's command prefix and local skill
overrides. Load further references only as needed.

## Update one source

- Keep `## Agent Engineering Practices` in the index for `ace-config doctor`. Keep
  essential project rules, command conventions and short links close to it.
- Edit the existing runbook or canonical skill that owns the procedure.
  For a new topic, add a focused guide following project conventions and link
  it from the index. Small projects can keep short instructions inline.
- State when to use the procedure, its prerequisites, the command or action,
  expected evidence and recovery on failure. Verify examples safely. Avoid
  copying a flag catalog, secrets, or the same procedure into multiple files.
- When moving instructions preserve the original safeguards, relative links,
  review coverage and access from running assignments. Update incoming links
  in root guidance, other guides, presets and skills. Regenerate affected
  projections with project tooling and verify local overrides remain intact.

## Verify the routes

Follow the setup and resume links from their actual entry points. Check paths
and heading anchors, including references in machine-readable configuration.
Use the project's tests and setup checks. Confirm an unrelated operation can
be located without reading its procedure. Report the changed source, checks
and any unresolved links. Leave unrelated documentation untouched.
