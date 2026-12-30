<div align="center">
  <h1> ACE - Test Runner </h1>

  AI-friendly test runner with smart grouping, failure analysis, and persistent reports.

  <img src="../docs/brand/AgenticCodingEnvironment.Logo.XS.jpg" alt="ACE Logo" width="480">
  <br><br>

  <a href="https://rubygems.org/gems/ace-test-runner"><img alt="Gem Version" src="https://img.shields.io/gem/v/ace-test-runner.svg" /></a>
  <a href="https://www.ruby-lang.org"><img alt="Ruby" src="https://img.shields.io/badge/Ruby-3.2+-CC342D?logo=ruby" /></a>
  <a href="https://opensource.org/licenses/MIT"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue.svg" /></a>

</div>

> Works with: Claude Code, Codex CLI, OpenCode, Gemini CLI, pi-agent, and more.

[Getting Started](docs/getting-started.md) | [Usage Guide](docs/usage.md) | [Handbook - Skills, Agents, Templates](docs/handbook.md)

![ace-test-runner demo](docs/demo/ace-test-runner-getting-started.gif)

`ace-test-runner` runs the declared Fast checks from the repository root or a
nested directory. It supports Minitest, Vitest 4, Node tests and explicitly
selected Playwright projects. Saved reports preserve case identities for
diagnosis, exact reruns and recovery. Use the workflow package for test
planning, review and suite improvement. [ace-test](../ace-test)

## How It Works

1. Use `ace-test --list` to discover packages, targets and modules.
2. Select a package and target, then narrow the scope to a module or file as needed.
3. Use the printed report path to inspect issues and rerun supported exact cases.

## Hermetic by Default

Package tests are deterministic: every test child starts from a documented minimal environment, never from ambient `LAB_*`, ACE/runtime/provider configuration, or user configuration. Output labels the mode (`Test mode: deterministic (hermetic environment)`). Live integration remains opt-in through the E2E entrypoints with explicit target configuration.

- Preserved from the parent: `PATH`, `LANG`, `LC_ALL`, `TMPDIR`, `TMP`, `TEMP`.
- Replaced with test-owned fixture directories: `HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `XDG_DATA_HOME`.
- Everything else (ambient Lab/runtime sockets, provider credentials, proxy and project-selection variables) never reaches tests.
- Fixture-specific values are supplied explicitly through runner configuration (`environment.overrides` in `.ace/test/runner.yml`); required values that are missing produce a setup error naming the key. The invoking environment is never mutated.

See the [usage guide](docs/usage.md#hermetic-environment-contract) for the full contract and configuration examples.

## Use Cases

**Run package tests from anywhere in the monorepo** - execute [`ace-test [package]`](docs/usage.md) by name without changing directories, keeping outputs consistent across local and CI environments.

**Target exactly the scope you need** - run by test targets (`ace-test ace-test-runner atoms`, `ace-test ace-test-runner molecules`) or direct file/line selectors (`ace-test ace-test-runner test/fast/atoms/line_number_resolver_test.rb:17`) to focus on the code you are changing.

**Keep fast-loop defaults tight** - run `ace-test <package>` for `fast` coverage by default, then opt into `feat` when you need deterministic feature checks with controlled IO.

**Speed up triage on broken builds** - use failure-oriented output and persisted reports to locate regressions and continue diagnosis without rerunning broad suites.

**Inspect protected qualification** - use `ace-test full --plan` to see the
required groups. The protected controller admits execution.

**Profile slow tests** - run `ace-test ace-test-runner molecules --profile 10` to identify the slowest tests and prioritize optimization with [ace-test](../ace-test) performance audit workflows.

---
[Getting Started](docs/getting-started.md) | [Usage Guide](docs/usage.md) | [Handbook - Skills, Agents, Templates](docs/handbook.md) | Part of [ACE](https://github.com/cs3b/ace)
