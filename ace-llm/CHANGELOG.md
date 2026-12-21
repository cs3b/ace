# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Project model policy (`llm.policy` in the `.ace` cascade: `model` — the single `provider:model` every selection may resolve to — and `planning`: `inline` or `external`). `Ace::LLM::Molecules::ModelPolicy` owns the enforcement and `Ace::LLM::PolicyViolation` carries the refusal: `QueryInterface.query` refuses, before any client is obtained, a selector or role fallback candidate that is not the policy model, and refuses while fallback is enabled (configuration, `ACE_LLM_FALLBACK_ENABLED` or a per-call `fallback:` override). Owners that select a model outside QueryInterface reuse the same molecule: `verify_selector!` (forked sessions), `verify_launch!` (resolved launch model), `verify_project!` (a checkout whose whole `llm` configuration must be exactly the policy) and `launch_arguments` (explicit `--model` for a launcher that resolved none). A checkout that declares no policy is unchanged; the gem defaults document the `policy` section undeclared.
- Test helper: coverage (`simplecov`) is optional so the package suite loads on the installed toolchain, whose gem closure ships none.

## [0.42.2] - 2026-12-20

### Changed

- Ship timestamped advice while preserving existing review history.

## [0.42.1] - 2026-12-19

### Added

- Include [Distinguish provider discovery from execution](migrations/8zimby-baseline.md) in the gem for existing projects.
- Expose Pi's observed backend receipt in successful execution metadata, separately from the resolved request identity.

## [0.42.0] - 2026-09-29

### Fixed
- Execution evidence redacts `Authorization` headers carrying Bearer and Basic credentials in addition to raw token forms.

### Added
- `Ace::LLM::Models::ExecutionEvidence`: structured, immutable record of how a CLI provider execution actually ended (outcome kind, invocation correlation ID, configured deadline, monotonic elapsed time, exit status/signal, bounded output excerpts). `Ace::LLM::ProviderError` instances can now carry it via `execution_evidence`.

### Changed
- `ErrorClassifier` prefers structured execution evidence over error-message prose and returns the new `EXECUTION_INCOMPLETE` classification when a provider session began and then ended without a confirmed completion (deadline expiry, transport drop, nonzero exit, or clean exit without a final response). A nonzero exit whose stderr merely mentions "timeout" is no longer classified as a timeout; a successful response containing the word is unaffected.
- `FallbackOrchestrator` aborts the whole chain (no retry, no fallback) on execution-incomplete failures — the provider process already ran, so replaying via another provider would repeat its side effects. The terminal error carries the evidence summary, the provider's own bounded diagnostic line, and the list of tried providers; all-providers-exhausted messages include the last execution evidence.

## [0.41.1] - 2026-09-29

### Changed

- Codex selector help now resolves `codex:gpt` to `gpt-6-sol` under the v6-only model catalog.

### Technical

- Docs: codex alias table, shortcut rows, and demo tape aligned to the gpt-6 sol/astra/luna policy (gpt-5.x, terra, and spark entries removed).
- Tests: codex target and model-limit-resolver expectations updated to the v6 catalog.

## [0.41.0] - 2026-09-27

### Changed

- Query results now derive the top-level `usage` record from provider metadata token counts (model, input/output/cached/total). Absent counts stay absent; a measured zero cache read is kept so cost models can distinguish "no cache" from "unknown". Sessions no longer report "usage unavailable" when the provider supplied tokens.

## [0.40.0] - 2026-09-24

### Fixed

- Update Codex CLI presets for the new `codex exec` interface: replace the
  removed `--full-auto` flag with explicit `--sandbox read-only` (ro) and
  `--sandbox workspace-write` (rw); `yolo` keeps
  `--dangerously-bypass-approvals-and-sandbox`.
- Preserve resolved provider, model, preset and reasoning metadata for the executed request, including fallback targets.
- Accept `max` reasoning in selectors and Pi reasoning configuration.

## [0.39.2] - 2026-09-13

### Fixed

- Preserve explicit Codex model targets and native errors without fallback substitution, including Ruby model overrides; retain fallback behavior for aliases, roles and other providers.


## [0.39.1] - 2026-09-02

### Technical
- Included in the coordinated all-package patch release preparation for ACE monorepo review.
## [0.39.0] - 2026-08-29

### Added
- Added shipped `agy` presets (`@ro`, `@rw`, `@yolo`) plus provider activation guidance so Antigravity CLI can be selected through the standard `ace-llm` query surface.

### Changed
- Documented Antigravity CLI aliases, setup flow, and provider examples across the README, usage guide, and LLM query tool reference.

## [0.38.4] - 2026-08-12

### Technical
- Raised the `ace-support-core` dependency floor to `~> 0.31` after the principles-first bootstrap guidance release.
## [0.38.3] - 2026-08-12

### Fixed
- Stubbed the Z.ai endpoint in query command CLI-routing tests so provider fallback no longer triggers blocked real HTTP calls during deterministic suite runs.

### Technical
- Aligned gemspec dependency floors with current ACE package minor release lines and safe external minor dependency bumps (no major version jumps).

## [0.38.2] - 2026-04-24

### Technical
- Tightened `TS-LLM-002` verification so `ace-llm --list-providers` remains a discovery-only public-surface check instead of implying provider readiness.

## [0.38.1] - 2026-04-24

### Changed
- Clarified provider-listing documentation so `ace-llm --list-providers` is described as discovery plus setup hints, with setup readiness delegated to `ace-config doctor`.

## [0.38.0] - 2026-04-24

### Added
- Added shared resolved-model limit lookup so alias, role, and preset-expanded concrete provider/model targets can read merged context and output limits from provider config.

### Changed
- Updated provider config validation and downstream callers to use the new `limits` schema and the expanded concrete model target instead of provider-wide limit assumptions.

## [0.37.1] - 2026-04-23


### Changed
- Added concurrent provider ping support in query execution and refreshed fallback orchestration behavior used by provider-driven query flows.
- Updated provider ping coverage so live query failures no longer block local diagnostics and stale fallback assumptions are exercised more explicitly.


## [0.37.0] - 2026-04-23

### Added
- Added `ace-llm --no-fallback` so callers can run ordinary prompts such as `ping` against the exact requested provider/model without fallback routing.

## [0.36.5] - 2026-04-22

### Fixed
- Stabilized deterministic verification by stubbing CLI query routing away from provider fallback HTTP calls and removing retry sleep from the provider/model fallback test.

## [0.36.4] - 2026-04-22

### Technical
- Added regression coverage to keep fresh `commit` role defaults from reintroducing stale `codex:gpt-5-mini` mappings while preserving `codex:mini` fallback behavior.

## [0.36.3] - 2026-04-19

### Fixed
- Fixed `ace-llm --interactive` startup for Codex aliases so the `/as-onboard` and related interactive alias prompts are launched with a valid subprocess command shape instead of aborting with a missing keyword.

## [0.36.2] - 2026-04-19

### Fixed
- Refreshed Codex model examples in README, usage, getting-started, demo, and help output from stale `codex:gpt-5` forms to the current stable `codex:gpt` alias and updated current provider alias guidance.

## [0.36.1] - 2026-04-16

### Fixed
- Switched the fresh-default `commit` role to prefer `google:lite` before CLI fallbacks so new `ace-config init` projects keep generated commit messages working when stale CLI aliases or unavailable local CLIs would otherwise break message generation.

## [0.36.0] - 2026-04-15

### Changed
- Reworked `TS-LLM-001` to public-surface goal style by tightening model-routing evidence checks, adding `TC-003` output-file-contract coverage, and prioritizing end-state/output artifacts over helper-only signals.
- Added `TS-LLM-002` provider-discovery coverage for `ace-llm --list-providers` so public setup-hint and provider-list output behavior is verified as a first-class E2E journey.

### Technical
- Updated runtime dependency constraint to `ace-support-models ~> 0.11` after the coordinated support-models minor release.

## [0.35.1] - 2026-04-15

### Fixed
- Updated the `cli_args` threading feature tests to match the normalized array contract and stub provider preset loading directly, so `ace-test ace-llm` no longer fails on stale scalar expectations or package-local preset lookup assumptions.

## [0.35.0] - 2026-04-15

### Fixed
- Merged preset CLI args with explicit `--cli-args` so interactive launches keep provider autonomy presets such as `@yolo` while still accepting additional flags like `--no-alt-screen`.

### Technical
- Threaded the current working directory and subprocess environment explicitly through `ace-llm --interactive` so provider-side startup policy hooks can make launch decisions from the real execution context.

## [0.34.0] - 2026-04-15

### Added
- Added `ace-llm --interactive` for supported CLI-backed providers so alias resolution, presets, thinking levels, and canonical skill handoff translation can launch the provider's native interactive terminal UI in one call.

### Changed
- Documented interactive launch usage in the README, getting-started guide, and usage guide, including the tmux fork handoff pattern built around `/as-assign-drive <assignment>@<root>`.

## [0.33.6] - 2026-04-13

### Fixed
- Switched `TS-LLM-001` basic-query coverage to the explicit `--prompt` form so the scenario executes with canonical prompt input and no longer misclassifies dropped positional input as provider behavior.

## [0.33.5] - 2026-04-13

### Fixed
- Hardened `TS-LLM-001` basic-query execution by persisting the exact prompt and command artifacts so empty-input/provider-contract failures are distinguished from valid model responses.

## [0.33.4] - 2026-04-13

### Fixed
- Added the missing `ace-support-models` runtime dependency so `ace-llm --list-providers` no longer fails on fresh setups with `cannot load such file -- ace/support/models`.

### Changed
- Updated quick-start onboarding guidance to include `ace-llm` in the base install command used before provider verification.

## [0.33.3] - 2026-04-13

### Fixed
- Added `codex:mini` as a fallback model for the `commit` role after `glite`, so role-based commit-message generation tries a secondary model instead of failing when `glite` is unavailable.


### Technical
- Tightened the package version contract test to require a full semantic-version match instead of accepting partial matches.
## [0.33.2] - 2026-04-13

### Fixed
- Fixed provider credential availability checks so role-based model selection no longer crashes when a provider relies on fallback environment keys.

### Technical
- Added regression coverage for `ClientRegistry#provider_api_key_present?` using Google fallback API key resolution.

## [0.33.1] - 2026-04-13

### Changed
- Completed the batch i05 migration follow-through for this package and aligned it with the restarted `fast` / `feat` / `e2e` verification model.

### Technical
- Included in the coordinated assignment-driven patch release for batch i05 package updates.


## [0.33.0] - 2026-04-12

### Changed
- Migrated package tests to the restarted `fast` / `feat` / `e2e` contract:
  - moved deterministic test suites from legacy top-level folders into `test/fast/`
  - moved legacy `test/integration/` coverage into `test/feat/`
  - reduced `TS-LLM-001` E2E scenario from 3 to 2 TCs and added an E2E decision record
- Updated README and package docs to teach only `ace-test ace-llm`, `ace-test ace-llm feat`, `ace-test ace-llm all`, and `ace-test-e2e ace-llm`.

### Fixed
- Preserved full fallback target selectors (including provider/model + suffix context) across fallback attempts and rebuilt generation options per target instead of reusing stale primary-provider options.

## [0.32.2] - 2026-04-10

### Changed
- Updated the shared role catalog for restarted E2E execution with explicit `e2e-runner`, `e2e-verifier`, and `e2e-reporter` roles in the project-owned LLM configuration surface.

## [0.32.1] - 2026-04-01

### Fixed
- Made role-based fallback chain-aware so remaining role candidates are tried before global fallback providers on query failure.

## [0.32.0] - 2026-03-31

### Added
- Shipped canonical role catalog with gem defaults so `role:*` selectors resolve without project-level config.

### Fixed
- Added type guard in `RoleConfig.from_hash` to raise `ConfigurationError` for non-Hash role config input.

## [0.31.3] - 2026-03-31

### Technical
- Clarified provider fallback environment-key coupling in `ClientRegistry` to align credential resolution guidance with current setup behavior.

## [0.31.2] - 2026-03-30

### Technical
- Removed the unused `api_key_present?` helper from `ClientRegistry` to keep provider credential routing focused on active call sites.

## [0.31.1] - 2026-03-30

### Technical
- Added regression coverage for Google provider credential fallback when only `GOOGLE_API_KEY` is configured.

## [0.31.0] - 2026-03-29

### Added
- Extended `ace-llm --list-providers` output with provider credential setup hints, including required environment variable names.
- Added named model-role resolution via `role:<name>` selectors in `ProviderModelParser`, including strict runtime availability checks across candidate providers.

### Changed
- Made provider setup failures actionable by surfacing supported provider lists, ignored-provider guidance, and an explicit recovery path via `ace-llm --list-providers`.
- Updated onboarding and usage documentation to align runtime errors with provider discovery and environment-variable setup guidance.
- Added `llm.roles` configuration support and a dedicated `RoleResolver`/`RoleConfig` pipeline so callers can centralize provider-model selection and keep caller `:thinking` and `@preset` overrides authoritative.

### Technical
- Added focused coverage for role config validation, resolver behavior, and parser integration in `test/models/role_config_test.rb`, `test/molecules/role_resolver_test.rb`, and `test/molecules/provider_model_parser_test.rb`.

## [0.30.2] - 2026-03-29

### Technical
- Normalized published gem metadata so RubyGems and Ruby Toolbox use current release information instead of the 1980 fallback date.


## [0.30.1] - 2026-03-29

### Fixed
- **ace-llm v0.30.1**: Bumped dependency constraints to currently available `~>` ranges on RubyGems and updated release metadata after dependency synchronization.

## [0.30.0] - 2026-03-23

### Added
- Documented thinking levels (`low`, `medium`, `high`, `xhigh`) for CLI providers (`claude`, `codex`) in README and usage guide.
- Documented built-in execution presets (`@ro`, `@rw`, `@yolo`) with supported CLI providers in README and usage guide.
- Added `opus` and `haiku` aliases to the usage guide alias table.

### Fixed
- Updated stale Anthropic model aliases in `.ace-defaults/llm/providers/anthropic.yml` from Claude 3 IDs to Claude 4.5 (`claude-sonnet-4-5`, `claude-opus-4-5`, `claude-haiku-4-5`).

### Changed
- Rewrote README intro and Use Cases to highlight aliases, thinking levels, presets, and file-based prompts without repetition.
- Replaced demo tape with focused queries showing `provider:model`, alias, thinking level, and preset calling patterns.
- Updated gemspec description to include Gemini CLI and pi-agent.
- Removed obsolete `docs/migration-from-llm-query.md` (internal-only migration guide for legacy `llm-query` tool).

## [0.29.5] - 2026-03-23

### Changed
- Refreshed package README layout, quick-link navigation, and section flow to align with the current package pattern.

## [0.29.4] - 2026-03-22

### Changed
- Replaced placeholder commands in `docs/demo/ace-llm-getting-started.tape.yml` with real `ace-llm` provider-listing and query flow commands.

## [0.29.3] - 2026-03-22

### Technical
- Clarified release notes to document why the Codex `@yolo` preset intentionally omits `--full-auto` for current CLI compatibility.

## [0.29.2] - 2026-03-22

### Fixed
- Clarified that the Codex `@yolo` preset omits `--full-auto` because the current Codex CLI rejects it alongside `--dangerously-bypass-approvals-and-sandbox`.

## [0.29.1] - 2026-03-22

### Fixed
- Clarified the Codex `@yolo` preset docs after changelog drift described `--full-auto` as restored when it is intentionally omitted for CLI compatibility.

## [0.29.0] - 2026-03-22

### Changed
- Rewrote the package README into a concise landing page and added focused documentation pages for getting started, usage, and handbook guidance.
- Added a getting-started demo tape for the documented onboarding flow.
- Updated gemspec summary and description to match the refreshed documentation surface.

## [0.28.0] - 2026-03-21

### Changed
- Expanded `TS-LLM-001` E2E coverage with a deterministic unknown-provider routing goal and tightened verifier artifact evidence requirements for query and model-selection flows.

## [0.27.1] - 2026-03-18

### Changed
- Migrated CLI namespace from `Ace::Core::CLI::*` to `Ace::Support::Cli::*` (ace-support-cli is now the canonical home for CLI infrastructure).


## [0.27.0] - 2026-03-18

### Changed
- Removed legacy backward-compatibility behavior as part of the 0.10 cleanup release.


## [0.26.13] - 2026-03-18

### Added
- Added Claude `@prompt` preset for strict prompt-only execution using verified no-tools mode.

### Changed
- Updated Claude `@ro` preset to allow `Bash` and `Read` tool access for richer read-only review workflows.
- Clarified in usage docs that `@prompt` is currently provider-specific and only available where no-tools execution can be enforced.

### Technical
- Added regression coverage for Claude `@ro` and `@prompt` preset wiring.

## [0.26.12] - 2026-03-18

### Fixed
- Changed Claude `@ro` preset behavior to disable tools without entering native Claude `plan` mode, preserving read-only execution while avoiding empty-response failures in one-shot JSON output.
- Suppressed misleading `Total timeout exceeded (...)` status reporting after terminal single-provider failures so the real provider error remains the primary signal.

### Technical
- Added regression coverage for Claude `@ro` preset wiring and fallback terminal-error timeout reporting.

## [0.26.11] - 2026-03-17

### Fixed
- Updated default provider context limits: Anthropic from 200K to 1M tokens, OpenAI from 128K to 1.05M tokens to reflect modern model capabilities.

## [0.26.10] - 2026-03-17

### Fixed
- Resolve global alias inputs (for example `glite`) before provider/model validation so single-token alias-only provider inputs are accepted.

### Technical
- Fix `StubAliasResolver` test construction to pass hash as positional argument instead of keyword arguments.

## [0.26.8] - 2026-03-17

### Fixed
- Parse explicit `:high`/`:low`/`:medium`/`:xhigh` thinking suffixes before alias resolution so model aliases with thinking modifiers (for example `codex:gpt:high@ro`) resolve correctly.

## [0.26.7] - 2026-03-17

### Fixed
- Removed `--sandbox` from Gemini `ro` and `rw` presets; sandbox requires Docker/Podman and is orthogonal to `--approval-mode`.
- Changed Gemini `rw` preset `--approval-mode` from invalid `auto` to `auto_edit` (valid choices: `default`, `auto_edit`, `yolo`, `plan`).

## [0.26.6] - 2026-03-15

### Changed
- Migrated CLI framework from dry-cli to ace-support-cli

## [0.26.5] - 2026-03-12

### Added
- Added `working_dir:` support to `QueryInterface.query` so CLI-backed provider executions can be anchored to an explicit filesystem root.

## [0.26.4] - 2026-03-12

### Changed
- Updated the handbook LLM reference guide to describe canonical package `handbook/skills/` ownership before provider projections.

### Fixed
- Restore provider preset defaults under `.ace-defaults/llm/presets/` after the preset refactor dropped `max_tokens: 16000` and rewrote Codex/Gemini sandbox CLI flags; keep the newer 600-second timeout standardization intact.

## [0.26.3] - 2026-03-07

### Changed
- Improve `--list-providers` output readability: show model count in provider header, wrap long model lists at 78 characters.

## [0.26.2] - 2026-03-07

### Changed
- Refactor `Configuration#provider` to use `Enumerable#find` for idiomatic Ruby.
- Use `<<~` HEREDOC for inactive-provider error message in `ProviderModelParser`.

## [0.26.1] - 2026-03-07

### Technical
- Move `configuration_test.rb` to `test/organisms/` per ADR-017 flat test structure.

## [0.26.0] - 2026-03-07

### Added
- Added provider allow-list filtering controls through `llm.providers.active` and `ACE_LLM_PROVIDERS_ACTIVE`, including normalization and env override handling.
- Added configuration and parser tests covering allow-list behavior, env precedence, and inactive-vs-unknown provider classification.

### Changed
- Updated `ace-llm --list-providers` to show filtered-mode summary and inactive provider section when an allow-list is active.

### Fixed
- Distinguish inactive providers (configured but filtered out) from unknown providers in query validation errors, with actionable enablement guidance.

## [0.25.1] - 2026-03-06

### Added
- Support explicit `:low`, `:medium`, `:high`, and `:xhigh` thinking suffixes on fully qualified model targets while preserving existing `@ro`, `@rw`, and `@yolo` preset behavior.
- Add provider-scoped thinking overlays for Codex and Claude so explicit thinking levels map cleanly to provider-native runtime options.

### Changed
- Allow `ace-llm query` preset resolution to merge explicit thinking overrides after preset loading and before direct CLI overrides.

## [0.25.0] - 2026-03-05

### Added
- `last_message_file:` parameter in `QueryInterface.query` to thread last-message file path through to provider clients via `generation_opts`.

## [0.24.8] - 2026-03-04

### Fixed
- Normalize timeout inputs across `--timeout` flows in CLI query and fallback paths so string values are safely coerced to numeric before use.

## [0.24.7] - 2026-03-04

### Added
- Plan-mode template at `tmpl://agent/plan-mode` (`ace-llm/handbook/templates/agent/plan-mode.template.md`) for reusable planning-only instruction composition.

### Changed
- Strengthen plan-mode template contract with explicit required section headings and stricter prohibitions against permission/escalation and status-only outputs.

## [0.24.6] - 2026-02-28

### Fixed
- Resolve `provider:provider` format (e.g., `codex:codex`) to provider's default model instead of passing literal provider name as model; adds fallback in `ClientRegistry#resolve_alias` when model alias matches provider name

## [0.24.5] - 2026-02-28

### Fixed
- Thread `--timeout` through fallback path: `FallbackOrchestrator` now accepts and forwards `timeout` to each `registry.get_client()` call, so `--timeout 300` is no longer silently dropped when fallback is enabled
- Raise `max_tokens` defaults from 4096–8192 to 16384 across all gem providers (anthropic, openai, google, zai, groq, xai, mistral, togetherai, openrouter, lmstudio) and all project-level provider overrides in `.ace/llm/providers/`

## [0.24.4] - 2026-02-27

### Added
- Per-provider fallback chains: `chains` map in config allows each primary provider to have its own contextual fallback order
- `FallbackConfig#providers_for(primary)` returns chain-specific fallback list or default `providers`

## [0.24.3] - 2026-02-27

### Technical
- Document `ZAI_API_KEY` in README API key section

## [0.24.2] - 2026-02-27

### Fixed
- Add project-level fallback providers so `ace-git-commit` works without `ZAI_API_KEY`
- Re-add CLI-specific error diagnostics listing available providers when provider not found
- Tighten "window limit" quota-detection pattern to avoid matching "context window limit"

### Technical
- Add inline comment documenting per-layer normalization rationale in fallback config loading

## [0.24.1] - 2026-02-27

### Fixed
- Narrowed quota-detection patterns to avoid false positives on unrelated error messages containing "credit" (e.g., "credentials invalid")

## [0.24.0] - 2026-02-27

### Added
- Native `zai` API provider with direct HTTP calls and bearer auth (`ZAI_API_KEY`), supporting models `glm-4.7-flashx`, `glm-4.7`, and `glm-5`
- Centralized `llm.fallback` config in `.ace-defaults/llm/config.yml` for shared fallback policy across QueryInterface and CLI callers

### Fixed
- Quota/credit/window-limit exhaustion classified as immediate fallback (no retry), while overload/unavailable/rate-limit conditions remain retryable
- Fallback provider chains normalize and deduplicate entries (including aliases) while preserving order
- Z.AI provider error surfacing includes actionable HTTP status and non-JSON response snippets

### Changed
- `ace-llm` CLI query command routes through `Ace::LLM::QueryInterface` for consistent fallback behavior across CLI and Ruby API
- Fallback documentation updated to use `.ace/llm/config.yml` (`llm.fallback`) as primary configuration contract

## [0.23.1] - 2026-02-23

### Technical
- Updated internal dependency version constraints to current releases

## [0.23.0] - 2026-02-22

### Changed
- **Breaking:** Migrated from multi-command Registry to single-command pattern (task 278)
  - Removed `query` subcommand: `ace-llm query gflash "prompt"` → `ace-llm gflash "prompt"`
  - Removed `list-providers` subcommand: `ace-llm list-providers` → `ace-llm --list-providers`
  - Removed `version`/`help` subcommands: use `--version`/`--help` flags only
  - Added `--version` and `--list-providers` flags to main command
  - Updated help text references from `ace-llm-query` to `ace-llm`
  - No backward compatibility (per ADR-024)

## [0.22.6] - 2026-02-22

### Changed
- Migrated from DefaultRouting to standard help pattern (task 278.21)
  - Removed DWIM default routing to query command
  - Added explicit `query` command requirement
  - Removed `--list-providers` alias (use `list-providers` command)
  - Added HelpCommand registration for `--help`, `-h`, `help`
  - No-args now shows help instead of error

### Technical
- Updated CLI tests to use explicit `query` command prefix
- Removed tests for deprecated DefaultRouting behavior

## [0.22.5] - 2026-02-22

### Fixed
- Pass `backends` configuration from provider YAML to client, fixing ClaudeOaiClient missing env vars (`ANTHROPIC_BASE_URL`, `ANTHROPIC_AUTH_TOKEN`) and model tier mappings

## [0.22.3] - 2026-02-21

### Added
- `subprocess_env:` parameter on `QueryInterface.query()` for passing environment variables to CLI provider subprocesses

## [0.22.2] - 2026-02-17

### Fixed
- Added integration coverage to verify `QueryInterface.query(..., sandbox: ...)` forwards sandbox mode into generation options

## [0.22.1] - 2026-02-15

### Added
- `sandbox:` parameter on `QueryInterface.query()` for controlling CLI provider sandbox mode (forwarded via `generation_opts`)

## [0.22.0] - 2026-02-05

### Added
- `--cli-args` passthrough for CLI providers, with documentation and integration tests

### Fixed
- `--timeout` parsing in CLI query command to avoid string timeout errors

## [0.21.1] - 2026-02-04

### Added
- Provider config now includes `context_limit` field for model context window sizes
  - Google: 1M tokens (Gemini models)
  - Anthropic: 200K tokens (Claude models)
  - OpenAI: 128K tokens (GPT models)
  - Other providers: 128K default
- Default `context_limit` in main config.yml for unknown models

### Technical
- Lower Ruby version requirement to >= 3.2.0 across all gemspecs

## [0.21.0] - 2026-01-14

### Added
- Configuration cascade for provider discovery
  - Provider configs now cascade from gem defaults, project, and user paths
  - Dynamic provider discovery without hardcoding in ace-llm
  - New Configuration class and ConfigLoader molecule

### Changed
- Removed CLI provider configs from ace-llm gem (.ace-defaults/)
- Updated ClientRegistry to use Configuration cascade

### Fixed
- Handle non-JSON xAI API error responses gracefully
- Improved CLI argument parsing for ambiguous provider/model arguments

## [0.20.2] - 2026-01-13

### Fixed
- Query command ambiguous argument handling when `--model` doesn't contain colon
  - Added validation to detect when positional arg is not a valid provider
  - Shows help instead of proceeding with invalid provider/model combination
  - Fixed test to use non-alias value ("unknown-model" instead of "grok")

## [0.20.1] - 2026-01-13

### Fixed
- Handle non-JSON xAI API error responses gracefully (task 205)
  - Guard against String response bodies (e.g., HTML error pages from 502 gateway errors)
  - Include HTTP status code in error messages for better debugging
  - Apply safe pattern from OpenRouter client with explicit StandardError rescue

## [0.20.0] - 2026-01-11

### Changed
- **BREAKING**: Renamed executable from `ace-llm-query` to `ace-llm` (task 202.01)
  - The gem name remains `ace-llm`
  - The executable is now `ace-llm` (previously `ace-llm-query`)
  - Update scripts and documentation to use `ace-llm` command
  - All functionality remains the same

## [0.19.1] - 2026-01-09

### Changed
- **BREAKING**: Eliminate wrapper pattern in dry-cli commands
  - Merged business logic directly into `ListProviders` and `Query` dry-cli command classes
  - Deleted `list_providers_command.rb` and `query_command.rb` wrapper files
  - Simplified architecture by removing unnecessary delegation layer

## [0.19.0] - 2026-01-07

### Changed
- **BREAKING**: Migrated CLI framework from Thor to dry-cli (task 179.13)
  - Replaced `thor` dependency with `dry-cli ~> 1.0`
  - Created dry-cli command classes (query, list_providers)
  - Standardized option type handling (temperature as float)

### Fixed
- CLI test compatibility with dry-cli capture patterns
- Default command routing for query command

## [0.18.0] - 2026-01-05

### Added
- Thor CLI migration with standardized command structure
- ConfigSummary display for effective configuration with sensitive key filtering
- Comprehensive CLI help documentation across all commands
- Routing for list-providers command

### Changed
- Adopted Ace::Core::CLI::Base for standardized options (--quiet, --verbose, --debug)
- Migrated from OptionParser to Thor framework
- Added method_missing for default subcommand support

### Fixed
- CLI routing and dependency management for feature parity
- --help dispatch for all ACE commands
- Addressed PR #123 review findings for Medium and higher priority issues

## [0.17.0] - 2026-01-03

### Changed
- **BREAKING**: Minimum Ruby version raised to 3.3.0 (was 3.1.0)
- Standardized gemspec file patterns with deterministic Dir.glob
- Added MIT LICENSE file

## [0.16.1] - 2025-12-30

### Changed

* Add ace-config dependency for configuration cascade management
* Refactor ClientRegistry to use Ace::Config.create() with deep merge

## [0.16.0] - 2025-12-30

### Changed

* Rename `.ace.example/` to `.ace-defaults/` for gem defaults directory


## [0.15.1] - 2025-12-14

### Changed
- **Standardized GENERATION_KEYS pattern**: All LLM clients now use declarative constants
  - OpenAIClient, OpenRouterClient, GroqClient, MistralClient, AnthropicClient use `GENERATION_KEYS`
  - GoogleClient uses `GENERATION_KEY_MAPPING` (maps internal keys to Gemini camelCase API keys)
  - XAIClient already used this pattern (model implementation)
  - Replaces inline nil checks with cleaner iteration loop
  - Single point of truth for each client's supported parameters

### Fixed
- **MistralClient zero-value handling**: Fixed bug where `temperature: 0` was dropped
  - Changed from truthiness checks to nil checks
- **AnthropicClient zero-value handling**: Fixed bug where `temperature: 0` was dropped
  - Changed from truthiness checks to nil checks
- **GoogleClient zero-value handling**: Fixed bug where `temperature: 0` was dropped
  - Changed from truthiness checks to nil checks

## [0.15.0] - 2025-12-14

### Added
- **OpenAICompatibleParams module**: Shared concern for extracting OpenAI-compatible parameters
  - Extracts `frequency_penalty` and `presence_penalty` using nil-safe logic
  - Preserves zero values (uses `nil?` check, not truthiness)
  - Included in XAIClient, OpenAIClient, and OpenRouterClient
  - DRYs up code across OpenAI-compatible providers

### Fixed
- **OpenAIClient zero-value handling**: Fixed bug where zero-valued penalties were dropped
  - `build_request_body` now uses nil checks for all generation parameters
  - Zero values for `frequency_penalty`, `presence_penalty`, `temperature`, `max_tokens`, `top_p` are preserved
- **YAML security hardening**: Removed Symbol from `permitted_classes` in `YAML.safe_load`
  - Prevents potential DoS attacks via symbol table exhaustion
  - All provider YAML configs already use string keys (no breaking changes)
  - Added specific `Psych::DisallowedClass` warning for better debugging

### Technical
- Added comprehensive OpenAIClient test suite (15 new tests)
- Added zero-value regression tests to XAIClient tests
- Improved symbol rejection test with warning message assertions

## [0.14.0] - 2025-12-07

### Added
- **Groq Provider**: New LLM provider for Groq's ultra-fast inference API
  - Supports GPT-OSS 120B/20B, Kimi K2, and Mistral Saba models
  - OpenAI-compatible API with ultra-fast inference
  - Default model: openai/gpt-oss-120b with max_tokens: 4096
  - Global aliases: `groq`, `groq-fast`, `groq-kimi`, `groq-saba`
  - Model aliases: `gpt-oss`, `gpt-oss-120b`, `gpt-oss-20b`, `kimi-k2`, `saba`
  - Environment variable: `GROQ_API_KEY`
  - Supports `stop` sequences parameter

### Fixed
- **Zero-valued generation params**: Changed from truthiness checks to nil checks
  - Allows `temperature: 0`, `frequency_penalty: 0`, `presence_penalty: 0`
  - Affects GroqClient and ensures consistent behavior with OpenRouterClient

### Changed
- Stream flag explicitly disabled (streaming not implemented)
- Parameter extraction refactored to use `Hash#slice` for cleaner code

### Breaking Changes
None

## [0.13.0] - 2025-12-06

### Added
- **OpenRouter Provider**: New LLM provider for OpenRouter's unified API (400+ models)
  - OpenAI-compatible API with optional attribution headers (HTTP-Referer, X-Title)
  - Focus: Exclusive providers (DeepSeek, Kimi, Qwen) + fast inference via `:nitro` routing (Groq/Cerebras)
  - Default model: openai/gpt-oss-120b:nitro with temperature: 0.7, max_tokens: 4096
  - Fast inference aliases: `gpt-oss-nitro`, `kimi-nitro`, `qwen3-nitro`, `gpt-oss-small-nitro`
  - Provider aliases: `deepseek`, `deepseek-r1`, `kimi`, `kimi-think`, `qwen-coder`, `qwq`, `hermes`, `glm`, `minimax`, `reka`, `devstral`
  - Environment variable: `OPENROUTER_API_KEY`
  - Handles non-JSON error responses (e.g., HTML from 502 errors)
  - Explicit nil checks for generation params (allows temperature: 0, frequency_penalty: 0)
  - Preserves `native_finish_reason` metadata from OpenRouter

## [0.12.0] - 2025-12-06

### Added
- **x.ai (Grok) Provider**: New LLM provider for x.ai's Grok models
  - Supports grok-4, grok-4-fast, grok-4-1-fast, grok-code-fast-1, grok-3, grok-3-fast, grok-3-mini, grok-2
  - OpenAI-compatible API with full generation options
  - Default model: grok-4 with max_tokens: 4096
  - Global aliases: `grok` → xai:grok-4, `grokfast` → xai:grok-4-1-fast, `grokcode` → xai:grok-code-fast-1
  - Environment variable: `XAI_API_KEY`

### Changed
- **Provider Config Migration**: Moved provider configs from `providers/` to `.ace.example/llm/providers/`
  - Eliminates duplication between gem and project configs
  - Example configs now serve as the canonical source
- **XAIClient**: Uses constant-driven GENERATION_KEYS iteration pattern
  - Explicit `rescue StandardError` instead of bare rescue

## [0.11.0] - 2025-11-17

### Added
- **Graceful Provider Fallback**: Implemented automatic provider fallback with retry logic
  - Automatic retry with exponential backoff (configurable, default 3 attempts)
  - Intelligent error classification (retryable, skip to next, terminal)
  - Fallback provider chain with configurable alternatives
  - Total timeout protection (default 30s) to prevent infinite retry loops
  - Jitter (10-30%) added to retry delays to prevent thundering herd issues
  - Configurable via environment variables (`ACE_LLM_FALLBACK_*`) and runtime parameters
  - Status callbacks for user visibility during fallback operations
  - Respects Retry-After headers for rate limit compliance

### Changed
- **Fallback Orchestrator Refactoring**: Improved code organization and maintainability
  - Extracted error handling logic into dedicated `handle_error` method for better separation of concerns
  - Refactored `FallbackConfig.from_hash` with helper method to support both symbol and string keys
  - Enhanced retry delay calculation with jitter to prevent synchronized retry storms
  - Improved test coverage with range-based assertions for jittered delays

### Technical
- Added comprehensive test coverage for fallback system (atoms, molecules, models, integration)
- Follows ATOM architecture pattern with clear separation: ErrorClassifier (Atom), FallbackConfig (Model), FallbackOrchestrator (Molecule)
- Fixed minor style issues (missing newline at end of files)

## [0.10.1] - 2025-11-16

### Changed

- **Dependency Update**: Updated ace-support-core dependency from `~> 0.9` to `~> 0.11`
  - Provides access to latest PromptCacheManager features and infrastructure improvements
  - Maintains compatibility with standardized ACE ecosystem patterns

## [0.10.0] - 2025-11-15

### Added
- **System Prompt Control**: Added `--system-append` flag to ace-llm-query for flexible prompt composition
  - `--system` flag now fully replaces provider defaults (clarified behavior)
  - `--system-append` flag appends to existing/default system prompts
  - Both flags can be used together for layered prompt control
  - Claude provider: Maps to `--system-prompt` and `--append-system-prompt` CLI flags
  - API providers (Anthropic, OpenAI, Google): Concatenates prompts with clear separator
- **Enhanced Help Text**: Added provider-specific behavior notes to CLI help for system prompt flags
  - Clarifies Claude uses native flags while API providers concatenate
  - Improves user understanding of flag behavior across different providers

### Fixed
- **Claude Provider Bug**: Fixed ClaudeCodeClient to use correct `--system-prompt` flag instead of non-existent `--system`
  - Resolves issue where system prompts were silently ignored with Claude
  - Enables fast, deterministic responses with Claude Haiku for tools like ace-git-commit

### Changed
- **Code Organization**: Improved BaseClient helper method encapsulation
  - Made helper methods (`concatenate_system_prompts`, `process_messages_with_system_append`, `deep_copy_messages`) private
  - Relocated test file from `test/integration/` to `test/organisms/base_client_helpers_test.rb`
  - Aligns with ACE flat test structure (tests are unit tests for organism helpers)
- **Configuration**: Made system prompt separator configurable via `DEFAULT_SYSTEM_PROMPT_SEPARATOR` constant
  - Addresses potential markdown conflicts in concatenated prompts
  - Can be overridden by subclasses if needed
- **Improved System Prompt Handling**: Refactored implementation with shared helpers
  - Extracted concatenation logic to reduce code duplication
  - Added safety checks and comprehensive test coverage (13 new tests)
  - Implemented deep copy pattern to prevent message mutations

### Technical
- Added deprecation note for `append_system_prompt` option, prefer `system_append` for consistency

## [0.9.5] - 2025-11-01

### Changed

- **Dependency Migration**: Updated to use renamed infrastructure gems
  - Changed dependency from `ace-core` to `ace-support-core`
  - Part of ecosystem-wide naming convention alignment for infrastructure gems

## [0.9.4]
 - 2025-10-08

### Changed

- **Test Structure Reorganization**: Reorganized tests for consistency
  - Moved `test/ace/llm_test.rb` → `test/llm_test.rb`
  - Moved `test/client_registry_test.rb` → `test/molecules/`
  - Moved `test/provider_config_validator_test.rb` → `test/atoms/`
  - Fixed require paths to match new structure
  - Aligns with standardized flat ATOM structure across all ACE packages

## [0.9.3] - 2025-10-07

### Changed
- **Test maintainability improvement**: Version tests now validate semantic versioning format instead of exact version values
  - Prevents test failures on every version bump
  - Uses regex pattern `/\A\d+\.\d+\.\d+/` to validate version format

## [0.9.2] - 2025-10-07

### Fixed
- Standardized test file naming to follow project convention (`*_test.rb` suffix instead of `test_*` prefix)
- Renamed `test_provider_config_validator.rb` → `provider_config_validator_test.rb`
- Renamed `test_client_registry.rb` → `client_registry_test.rb`
- Test count increased from 25 to 53 tests (all tests now properly discovered)

## [0.9.1] - 2025-10-07

### Added
- `--model MODEL` flag for flexible LLM model specification in ace-llm-query CLI
- Model resolution with priority: flag > positional > provider default
- Dual syntax support: `PROVIDER[:MODEL]` and `PROVIDER --model MODEL`
- `model:` parameter to `QueryInterface.query()` Ruby API for programmatic model override

### Changed
- CLI help banner updated to show both syntax options
- README.md updated with `--model` flag documentation and examples

## [0.9.0] - 2024-XX-XX

### Added
- Initial release with LLM provider integration
- Unified CLI interface for querying multiple LLM providers
- Support for Google Gemini, OpenAI, Anthropic, Mistral, Together AI, and LM Studio
- Configuration-based provider architecture with YAML support
- LLM alias resolution for quick access to models
- Cost tracking and output formatting
- ATOM architecture pattern (Atoms, Molecules, Organisms, Commands)


## [0.22.4] - 2026-02-22

### Fixed
- Standardized quiet, verbose, debug option descriptions to canonical strings
