---
id: ace-bundle.module-context
revision: 3
after: [ace-bundle.baseline, ace-docs.tools-index]
introduced_in: "0.46.0"
published_in: "0.47.3"
title: Verify module ownership before enabling selective onboarding
---

For a small project, keep a suitable preset. Without .ace/bundle/context.yml, `ace-bundle --onboard` uses project. Preserve explicit presets. For distinct modules, inspect any existing map first. Run `ace-bundle --propose-map` with the project wrapper. The proposal writes nothing and executes no section commands.

Check sources, gaps, inline rules, status commands and inherited presets. Trace owners and direct consumers through imports, contracts and publication configuration. Keep essential rules in the core and link to details. Test a draft in isolation with `ace-bundle --preview --changed path/to/file --format json` for representative internal, shared and unowned paths. Inspect commands before loading. Compare default, scoped and full loads for missing requirements and unnecessary sources.

Get project approval before activating a new map. Keep an unapproved proposal outside active configuration and report the pending decision. Verify actual onboarding after activation. Preserve an approved map when checks pass. Recording this review never activates it.
