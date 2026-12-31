---
doc-type: user
title: Ace::TestRunner Getting Started
purpose: Tutorial for running tests with ace-test-runner
ace-docs:
  last-updated: 2026-12-29
  last-checked: 2026-12-29
---

# Getting Started with ace-test-runner

## Prerequisites

- Ruby 3.2+
- ACE monorepo available locally
- `bundle install` completed

## Installation

`ace-test-runner` is part of this monorepo. From repo root:

```bash
ace-test --help
```

If the command resolves and prints help, your setup is ready.

## Running your first tests

Run the repository's declared Fast checks from its root or a nested directory.

```bash
ace-test
```

Run only the Ruby atom tests.

```bash
ace-test ace-test-runner atoms
```

Select the Fast checks in one package.

```bash
ace-test ace-test-runner fast
```

## Ruby test groups

| Group | Meaning |
| --- | --- |
| `atoms` | Low-level fast tests |
| `molecules` | Composed fast tests |
| `organisms` | Coordinating fast tests with stubbed boundaries |
| `models` | Data-structure behavior tests |
| `fast` | Default isolated package coverage |
| `feat` | Deterministic feature tests with controlled IO |
| `all` | `fast` then `feat` |
| `quick` | `atoms` + `molecules` |

## Cross-package execution

Use a package name to select just that package.

```bash
ace-test ace-bundle quick
ace-test ace-search fast
ace-test ace-bundle atoms
```

In a configured JavaScript workspace, find its declared targets and
preview a scoped run.

```bash
ace-test @demo/editor --list
ace-test @demo/editor frontend --plan
ace-test @demo/editor fast src/unit/editor.test.ts
```

The first two commands print paths to the inventory and plan. The file
run prints a compact verdict and report path. If a target is missing,
inspect the package's inventory for its declared targets.

## Reading test reports

Open the exact report path printed by the command. Reports normally live in
`.ace-local/test/reports`. Use the run ID and issue ID from the same
report with `ace-test --failed RUN --issue F01`. Include the original
target when the failing case came from an explicit scope.

## Configuration basics

`ace-test` layers the gem defaults, user configuration, project
configuration and explicit overrides. Declare project targets in
`.ace/test-runner/config.yml`. The cascade also reads
`.ace/test/runner.yml`.

Use an explicit path to add an override.

```bash
ace-test --config-path /path/to/custom/config.yml
```

## Common commands

| Command | Purpose |
| --- | --- |
| `ace-test` | Run the repository's declared Fast checks |
| `ace-test --list` | Find packages, targets and modules |
| `ace-test ace-test-runner atoms` | Run atom tests |
| `ace-test ace-bundle fast` | Run package + target |
| `ace-test ace-bundle feat` | Run package feature tests |
| `ace-test ace-test-runner test/fast/atoms/line_number_resolver_test.rb` | Run a specific test file |
| `ace-test ace-test-runner test/fast/atoms/line_number_resolver_test.rb:17` | Run test at file line |
| `ace-test --format json` | JSON output |
| `ace-test ace-test-runner --filter nested_syntax` | Filter by pattern |
| `ace-test --cleanup-reports` | Clean old reports |
| `ace-test-suite` | Run monorepo suite from `.ace/test/suite.yml` |

## Next steps

- Continue with [Usage Reference](usage.md) for full CLI flags.
- Review [Handbook Reference](handbook.md) for workflows and package guidance.
- Add failure analysis and tuning practices (profiling, targeted reruns, CI flags) in your local process.
