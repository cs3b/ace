---
id: 8zh.t.u0y
status: done
priority: high
created_at: "2026-12-18 20:01:04"
dependencies: []
tags: [ace-bundle, ace-support-nav, ace-task]
bundle:
  presets: []
  files: [ace-assign/handbook/workflow-instructions/assign/task-load-internal.wf.md]
  commands: []
---

# Load complete task bundles in installed consumers

## Outcome

An assignment can load the exact task and its required context in a new project with packaged ACE tools.
A missing or ambiguous input stops the load before anyone treats a partial result as complete.

## Scope and implementation plan

This is one medium-sized change across task identity, navigation and bundling.

1. Reproduce in a disposable RubyGems home outside the checkout. Use the existing task resolver for identity.
2. Ship the task protocol in Nav. Use the selected toolchain for both CLI delegation and captured paths.
3. Render the source and required inputs for ordinary task URIs. Preserve protected text and safe reviews.
4. Verify the packages in isolation and replay the same inputs in a consumer checkout.

Dependency traversal and prior reports belong to the assignment. Acceptance checks do not block starting work.
There is no change to publication, deployment, review policy or the handling of ordinary non-task templates.

## Success criteria

- [x] A clean install resolves root, scoped, child and archived tasks. Removing the registration breaks lookup.
- [x] A missing executable, unknown ID or ambiguous reference fails with a diagnostic.
- [x] A task bundle includes the full spec, preset, file, section and trusted command output.
- [x] A missing required source or failed command identifies the problem and returns a failing exit status.
- [x] Protected context stays opaque. No failed protected lookup delegates to an ordinary command.
- [x] Replaying the isolated consumer tasks preserves start dependencies and separate acceptance conditions.

## Verification

Run the affected Nav, Task and Bundle package suites, including the protected context and clean install tests.
Compare ordinary output with the spec read directly, and verify independent markers for the required sources.
See [usage scenarios](ux-usage.md).

## Executed evidence

The clean RubyGems consumer used separate temporary homes, project directories and full runtime closures.
Baseline `253cce0cf` found each specification through Task but could not resolve the packaged protocol.
The candidate reproduced all five specification-only shapes byte for byte. A sixth task retained its
body and preset with all seven original inputs and then all four inputs from a revised preset.
Removing one required file failed the load. No consumer files or configuration are required in this checkout.

The package suites passed with three unrelated skips in the preset fixture and planning-document checks.
The focused protected-context tests and the installed consumer ran without skips. The independent
review of PR #410 covered every changed file. Its first round found no critical or high-severity issues.
Commit `8877e3684` addresses bundle selection, preset composition, structured outputs, diagnostics,
timeout cleanup and the unreleased package notes. Publication is a separate release step.
