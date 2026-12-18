---
id: 8zh.t.zcf
status: in-progress
priority: high
created_at: "2026-12-18 23:33:48"
estimate: 
dependencies: []
tags: []
---

# Select module context before expanding bundle sections for onboarding

## Outcome

Stage 1 of https://github.com/cs3b/ace/issues/324 gives trusted projects a small required bundle and a navigable source map. The agent can choose modules or changed paths and a view before any optional content or command is evaluated. Projects with no map retain the full onboarding preset.

## Acceptance

- Preview reports the disposition of every changed path, selection reasons, omitted modules, duplicate inputs and known sizes without reading source bodies or executing commands.
- A shared contract selects consumers through declared package manifests, runtime and publication edges. An ordinary edit stays local. Views explicitly include their necessary sections.
- Missing mandatory data, failed commands and invalid maps fail visibly. The map honors project boundaries, never substitutes a broader preset on error and cannot reinterpret a protected task input.
- Check normal presets and task loading, a clean installed consumer and a separate downstream worktree. Preserve history and existing project activation. Prepare compatible versions and record release constraints.

## Boundaries

This task does not migrate backlogs, replace plan or review policies, auto-enable existing projects, merge the PR or close the umbrella issue.
