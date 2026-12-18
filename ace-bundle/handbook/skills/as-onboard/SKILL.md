---
name: as-onboard
description: Load required project context, follow the module map when available, or open a named preset
# bundle: wfi://onboard
# agent: general-purpose
user-invocable: true
allowed-tools:
  - Bash(ace-bundle:*)
  - Read
argument-hint: [preset]
last_modified: 2026-12-18
source: ace-bundle
integration:
  targets:
    - claude
    - codex
    - gemini
    - opencode
    - pi
  providers: {}
assign:
  steps:
    - name: onboard
      description: Load required project context and locate relevant modules
      prerequisites: []
      produces: [project-context]
      consumes: []
      context:
        default: null
        reason: "Onboarding needs access to the main conversation context"
      when_to_skip:
        - "Already onboarded in a previous assignment"
        - "Working in a context where project is already loaded"
      effort: light
      tags: [setup, context-loading]
skill:
  kind: workflow
  execution:
    workflow: wfi://onboard
---

Run `ace-bundle wfi://onboard --compressor off --output stdio` with the project's ACE wrapper and follow the workflow. Preserve an explicit preset. Leave the preset unset for automatic onboarding.
