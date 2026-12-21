---
doc-type: how-to-guide
title: ace-llm Usage Guide
purpose: Usage guide for ace-llm CLI — querying providers, managing output, and handling errors.
ace-docs:
  last-updated: 2026-08-29
  last-checked: 2026-08-29
---

# ace-llm Usage Guide

## Overview

`ace-llm` provides one command surface for API-backed and CLI-backed LLM providers.

## Quick Start

```bash
ace-llm gflash "What changed in this branch?"
ace-llm google:gemini-2.5-flash "Explain this function"
ace-llm agy:flash "Summarize the latest failing test"
ace-llm --list-providers
```

## Command Interface

### Syntax

```bash
ace-llm PROVIDER[:MODEL] [PROMPT] [options]
ace-llm PROVIDER --prompt PROMPT [options]
ace-llm PROVIDER PROMPT --model MODEL [options]
```

### Options

| Option | Short | Description | Default |
|--------|-------|-------------|---------|
| `--output FILE` | `-o` | Write response to file | stdout |
| `--format FORMAT` | `-f` | Output format: `text`, `json`, `markdown` | `text` |
| `--temperature FLOAT` | `-t` | Sampling temperature (0.0-2.0) | provider default |
| `--max-tokens INT` | `-m` | Maximum output tokens | provider default |
| `--system TEXT` | `-s` | Replace system prompt | none |
| `--system-append TEXT` | | Append to system prompt | none |
| `--preset NAME` | | Execution preset name | none |
| `--model MODEL` | | Override model for provider/alias input | none |
| `--prompt PROMPT` | | Explicit prompt text (overrides positional) | none |
| `--cli-args TEXT` | | Extra flags for CLI providers | none |
| `--timeout SECONDS` | | Request timeout in seconds | `120` |
| `--interactive` / `--no-interactive` | | Start the provider's native interactive CLI instead of one-shot query | `false` |
| `--json` / `--no-json` | | Output command results as JSON | `false` |
| `--no-fallback` | | Disable provider fallback for this query | `false` |
| `--force` / `--no-force` | | Overwrite output path | `false` |
| `--quiet` / `--no-quiet` | `-q` | Suppress non-essential output | `false` |
| `--verbose` / `--no-verbose` | | Verbose output | `false` |
| `--debug` / `--no-debug` | | Debug output | `false` |
| `--version` / `--no-version` | | Show version information | `false` |
| `--list-providers` / `--no-list-providers` | | List available providers | `false` |

## Provider Aliases

Aliases resolve through provider configs and may evolve with provider sync updates.

Common aliases in current defaults:

| Alias | Resolution |
|-------|------------|
| `gflash` | `google:flash` -> `google:gemini-flash-latest` |
| `glite` | `google:lite` -> `google:gemini-flash-lite-latest` |
| `gpro` | `google:pro` -> `google:gemini-2.5-pro` |
| `gemini:flash-latest` | `gemini:gemini-3-flash-preview` |
| `gemini:pro-latest` | `gemini:gemini-3.1-pro-preview` |
| `codex`, `codex:gpt`, `codex:codex`, `codex:mini` | `codex:gpt-6-sol` |
| `codex:sol` | `codex:gpt-6-sol` |
| `codex:astra` | `codex:gpt-6-astra` |
| `codex:luna` | `codex:gpt-6-luna` |
| `agy` | `agy:gemini-3.5-flash-medium` |
| `agy:flash` | `agy:gemini-3.5-flash-medium` |
| `agy:flash-high` | `agy:gemini-3.7-flash-high` |
| `agy:pro` | `agy:gemini-3.1-pro-high` |
| `sonnet` | `anthropic:s` -> `anthropic:claude-sonnet-4-5` |
| `opus` | `anthropic:o` -> `anthropic:claude-opus-4-5` |
| `haiku` | `anthropic:h` -> `anthropic:claude-haiku-4-5` |
| `grok` | `xai:grok-4` |

Codex full model IDs pass through unchanged, including IDs absent from the catalog.
For example, `ace-llm codex:gpt-6-astra:medium "ping"` sends that exact model and
the medium reasoning setting. An explicit Codex model (including the Ruby `model:`
override) disables fallback substitution. A native rejection is returned as an
error; ACE does not replace the target. `--no-fallback` also disables fallback for
aliases and provider defaults.

Fresh installations ship the aliases above. To preview offers for an existing
configuration, run `ace-llm-providers sync --provider codex`. Missing models with
unknown history appear as `? ... (offer only; explicit configuration required)`.
Add the desired ID to `models` in `.ace/llm/providers/codex.yml` to adopt it;
configure its alias there if desired. The first entry remains the provider default.
Existing aliases, limits, native-only entries and default pins are preserved.

`ace-llm-providers sync --provider codex --apply` records the observed catalog and
selection in `sync_state` together with any eligible additions. It preserves
unknown absences and subsequent removals. Later catalog additions can be applied
when the recorded history proves they are new; preview alone never records that
history. Unresolved offers remain visible on repeated sync. Codex sync reads its
bundled native catalog and does not require models.dev or infer retirement from it.

The v6 catalog entries (sol, astra, luna) omit unverified native numeric limits. ACE's limit resolver
therefore reports its operational context fallback of 200,000 and no output limit;
these are not official model limits. The existing `xhigh` preset still sends
`model_reasoning_effort="high"`; it is an ACE compatibility setting, not native
`xhigh` equivalence. Native model documentation is available in
[OpenAI's model guide](https://learn.chatgpt.com/docs/models).

Preset suffixes can be applied with `@` or `--preset`:

```bash
ace-llm cc@ro "Summarize this diff"
ace-llm codex:gpt@yolo "Fix this bug"
ace-llm claude:sonnet "Review this file" --preset rw
```

Built-in presets for CLI providers:

| Preset | Meaning | Providers |
|--------|---------|-----------|
| `@ro` | Read-only | `claude`, `codex`, `gemini`, `opencode`, `pi`, `agy` |
| `@rw` | Read-write | `claude`, `codex`, `gemini`, `opencode`, `pi`, `agy` |
| `@yolo` | Full autonomy | `claude`, `codex`, `gemini`, `opencode`, `pi`, `agy` |

Preset configs are loaded from `.ace-defaults/llm/presets/<provider>/<preset>.yml` and can be overridden in `.ace/llm/presets/`.

## Thinking Levels

Thinking levels control reasoning depth for CLI providers that support extended thinking. Append `:level` after the model:

```bash
ace-llm codex:gpt:high "Explain this architecture"
ace-llm claude:sonnet:low "Quick summary"
ace-llm codex:luna:medium@ro "Review this diff"
```

Supported providers and levels:

| Provider | Levels |
|----------|--------|
| `claude` | `low`, `medium`, `high`, `xhigh` |
| `codex` | `low`, `medium`, `high`, `xhigh` |
| `pi` | `low`, `medium`, `high`, `xhigh`, `max` |

Level configs are loaded from `.ace-defaults/llm/thinking/<provider>/<level>.yml` and can be overridden in `.ace/llm/thinking/`.

## Common Scenarios

### Save response output

```bash
ace-llm gflash "Draft release notes" --output /tmp/release.md --format markdown
```

When writing to file, output is multiline and includes fields such as:

- `Response saved to: /tmp/release.md`
- `Provider: ...`
- `Execution time: ...`
- `Tokens: ...`

### Start an interactive CLI agent

```bash
ace-llm codex:gpt@yolo "/as-assign-drive abc123@010" --interactive
ace-llm claude:sonnet "/as-assign-drive abc123@010" --interactive
ace-llm pi:zai/glm-4.7 "/as-assign-drive abc123@010" --interactive
```

Interactive mode is for CLI-backed providers that support a native interactive UI. `ace-llm` still resolves aliases, model suffixes, presets, and skill translation before launching the provider.

In interactive mode:

- `codex` launches `codex` directly, not `codex exec`
- `claude` launches `claude` directly, not `claude -p`
- `pi` launches `pi` directly, not `pi -p`

Interactive mode rejects one-shot-only options such as `--output`, non-text `--format`, `--temperature`, and `--max-tokens`.

### List providers

```bash
ace-llm --list-providers
```

Output uses the format:

- `Available LLM Providers (filtered - X of Y active):`
- Provider rows with status and model count (for example `✓ google · 8 models (...)`)
- Per-provider setup hints (for example `Setup hint: set GEMINI_API_KEY or GOOGLE_API_KEY`)
- Optional `Inactive providers (N):` section

### Provider credential setup reference

Use `ace-llm --list-providers` as the canonical source of truth for active providers and setup hints. This is a
discovery command, not a readiness guarantee for configured ACE workflows or roles. After provider discovery, run
`ace-config doctor` to verify setup readiness, including package/config checks and optional live execution probes.

### Check exact provider reachability

```bash
ace-llm gemini:pro "ping" --no-fallback --timeout 15 --max-tokens 4
ace-llm codex:mini "ping" --no-fallback --json --timeout 15 --max-tokens 4
ace-llm agy:flash "Summarize this diff" --no-fallback --cli-args "--continue"
```

Fallback is enabled by default through `llm.fallback`. Add `--no-fallback` when you want the result or failure to represent the requested provider/model rather than a configured fallback provider.

Common credential env keys:

| Provider | Typical env key(s) |
|----------|---------------------|
| `google` | `GEMINI_API_KEY` or `GOOGLE_API_KEY` |
| `openai` | `OPENAI_API_KEY` |
| `anthropic` | `ANTHROPIC_API_KEY` |
| `mistral` | `MISTRAL_API_KEY` |
| `togetherai` | `TOGETHER_API_KEY` or `TOGETHERAI_API_KEY` |

### Antigravity headless notes

`agy` currently maps to Antigravity CLI headless mode. ACE drives it with `agy -p ... --output-format json` and can forward documented Antigravity flags through `--cli-args`, such as:

```bash
ace-llm agy:flash "Continue the previous plan" --cli-args "--continue"
ace-llm agy:flash-high "Resume the saved thread" --cli-args "--conversation 055a398f-db14-4c5f-abbb-1bf03f8120a7"
ace-llm agy@ro "Review this repository state"
ace-llm agy@yolo "Run the targeted test command and explain the failures"
```

Notes:

- The current implementation is based on Antigravity public docs verified on August 29, 2026.
- `ace-llm` does not expose a dedicated Antigravity session flag; use `--cli-args` for `--continue` / `--conversation`.
- Interactive `ace-llm --interactive` launch is not yet implemented for `agy`.

### Provider filtering

Configure provider allow-list in `.ace/llm/config.yml`:

```yaml
llm:
  providers:
    active:
      - google
      - anthropic
```

Temporary override via environment variable:

```bash
ACE_LLM_PROVIDERS_ACTIVE=google,anthropic ace-llm --list-providers
```

### Project model policy

A project may declare one model policy in `.ace/llm/config.yml`. When declared
(`policy.model` present) it is enforced completely, before any provider request
or subprocess:

```yaml
llm:
  policy:
    model: pi:zai/glm-5.4   # the single provider:model every selection may resolve to
    planning: inline        # inline: same-agent planning; external (default)
```

- Every query — `ace-llm`, and every tool that selects through `QueryInterface`
  (`ace-review`, `ace-task doctor`, `ace-git-commit`, …) — refuses a selector,
  or any role fallback candidate, that resolves to another provider or model:
  `Ace::LLM::PolicyViolation` (`model policy <file> (llm.policy): "codex:gpt"
  resolves to "codex:gpt"; every model call must run on pi:zai/glm-5.4`).
  Thinking level and preset stay the caller's.
- A query is refused while fallback is enabled — by configuration, by
  `ACE_LLM_FALLBACK_ENABLED=true` or by a per-call `fallback:` override.
- `planning: inline` makes `ace-task plan` refuse (same-agent planning) and
  makes `ace-assign fork-run` refuse to fork a planner subtree.
- Owners that launch a model outside `QueryInterface` reuse the same molecule
  (`Ace::LLM::Molecules::ModelPolicy`): `verify_selector!`, `verify_launch!`,
  `verify_project!` (the whole `llm` configuration must be exactly the policy)
  and `launch_arguments` (explicit `--model` for a launcher that resolved none).
  ace-overseer refuses to launch or resume an executor in a checkout whose
  policy is missing or differs.

Without a declared policy nothing is enforced; the gem defaults ship
`policy: {}`. A malformed policy (`Ace::LLM::Models::Policy`) is a
`PolicyViolation`, never a silent pass.

## Error Messages

### Unknown provider

When the provider name does not exist, error format includes:

```text
Unknown provider: <name>. Supported providers: <list>. Run `ace-llm --list-providers` for available providers and configuration guidance.
```

### Inactive provider

When provider exists but is filtered out:

```text
Provider '<name>' is inactive. It exists but is not in llm.providers.active.
To enable it, add '<name>' to llm.providers.active in your config.
Active providers: <list>
Run `ace-llm --list-providers` for available providers and configuration guidance.
```

## CLI Provider Sessions and Outcome Classification

CLI providers (codex, claude, gemini, pi, opencode, agy) run as subprocesses. Each
capture records structured execution evidence -- outcome kind (completed,
deadline-exceeded, transport failure, spawn failure), the provider's exit status or
signal, the configured deadline, monotonic elapsed time, and an opaque invocation
ID -- and attaches it to raised `Ace::LLM::ProviderError`s as bounded excerpts only
(full streams stay internal; prompts and credentials never leave the process).

Classification keys on that evidence, not on message text:

- A session that completes within its deadline is a success, even if its tool output contains the word "timeout".
- A nonzero exit is a nonzero exit, even if its stderr mentions "timeout".
- A real deadline expiry reports the outcome with elapsed time, deadline, and retained partial output. Deadlines stay bounded; nothing raises them implicitly.

A begun-but-unconfirmed session (deadline expiry, transport drop, nonzero exit, or
a clean exit without a final response) is classified `EXECUTION_INCOMPLETE`: the
fallback orchestrator aborts the chain instead of retrying or falling back, because
another provider would replay whatever side effects the session performed. The
terminal diagnostic names the evidence, the provider's own diagnostic line, and the
providers tried; reconcile the session manually before rerunning the work. Failures
known to occur before execution began (provider not installed, authentication) keep
the established fallback behavior.

## Runtime Help

```bash
ace-llm --help
```

## Package Verification

Run deterministic and scenario layers with the package contract:

```bash
ace-test ace-llm
ace-test ace-llm feat
ace-test ace-llm all
ace-test-e2e ace-llm
```

Coverage layout:

- `test/fast/` for deterministic package tests
- `test/feat/` for deterministic feature/CLI contract tests
- `test/e2e/` for retained scenario workflows only
