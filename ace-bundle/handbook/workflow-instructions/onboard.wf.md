---
doc-type: workflow
title: Onboard Workflow
purpose: onboarding context workflow
ace-docs:
  last-updated: 2026-12-18
  last-checked: 2026-12-18
---

# Onboard Workflow

## Load the requested context

Use the project's ACE command wrapper. Keep protected assignment inputs separate. Never combine map options with `task://`, `--mapping`, `--assignment` or `--attempt`, or substitute a map for captured task context.

- For a preview or a specific selection, go directly to the map instructions below. Only load bundles that run commands in a trusted project.
- With no preset or selection, run `ace-bundle --onboard`. A project with `.ace/bundle/context.yml` supplies its required context and a module directory. Without a map, the command loads the existing `project` preset.
- For an explicit preset, run `ace-bundle <preset>` directly, for example `ace-bundle project` or `ace-bundle project-base`. Preserve the preset's output settings.
- If a required input fails, report the error. Never retry with a broader preset to hide a broken map.

## Follow the map when needed

1. To check selection before loading more content, run `ace-bundle --preview --changed <path>` with a project-relative path. Repeat `--changed` for additional paths. Preview prints metadata to stdout without opening section bodies or executing section commands. Check why modules were selected and flag ambiguous or unowned paths. If only a preview was requested, stop here.
2. Load the relevant sections with `ace-bundle --changed <path> --output stdio` or `ace-bundle --module <id> --view ui --output stdio`. Keep all selected paths. Use a view declared by the project, or omit `--view` for the module's required sections.

## Summarize the loaded context

Read all required content, including any output files the CLI names. Open navigation links only as needed. Summarize the relevant architecture, active work and conventions, and identify any gaps in coverage.
