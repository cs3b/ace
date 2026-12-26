# Changelog

All notable changes to ace-bundle will be documented in this file.

The format is based on [Keep a Changelog][1], and this project adheres to [Semantic Versioning][2].

## [Unreleased]

## [0.47.3] - 2026-12-26

### Changed

- [Verify module ownership before enabling selective onboarding](migrations/8zimby-module-context.md).

## [0.47.2] - 2026-12-26

### Added

- The map loader accepts mandatory extra local files for task planning. They share source validation, deduplication and preview with mapped sections.

## [0.47.1] - 2026-12-20

### Changed

- Review baseline context before the map tip. Distinguish denied workspace discovery from mandatory map access and report unsupported legacy metadata.

## [0.47.0] - 2026-12-19

### Added

- Preview a [context map proposal](migrations/8zimby-module-context.md) with `--propose-map`. Review the legacy sources, required files, optional links and gaps without executing commands or changing onboarding.

## [0.46.1] - 2026-12-19

### Added

- Explain when a module map helps and how to keep explicit presets in [the module context tip](migrations/8zimby-module-context.md).
- Include [Keep project context proportional to the task](migrations/8zimby-baseline.md) in the gem for existing projects.

## [0.46.0] - 2026-12-18

### Added

- Use `--onboard` for the required project sources and module directory. Projects opt in with `.ace/bundle/context.yml` and keep the existing `project` preset when no map exists.
- Preview ownership, contract consumers, duplicate sources and known sizes with `--preview`. Select modules and views before expanding sections with `--module`, `--changed` and `--view`.

### Changed

- Ordinary loads read only the requested presets and their composition dependencies. Review mode still snapshots preset sources.

## [0.45.2] - 2026-12-18

### Fixed

- Preserve the original specification and required inputs on direct `task://` loads. Missing sources and unsuccessful commands now fail the load with a diagnostic.
- Require `ace-support-nav` 0.28.9 or later for the packaged task protocol. To use `task://`, install `ace-task` 0.42.0 or later alongside `ace-bundle`.

### Changed

- Structured task output groups nested inputs under files and commands in JSON, YAML and XML.

## [0.45.1] - 2026-10-16

### Changed

- Follow the Herdr 0.6 dependency line for the coordinated ordinary delivery source cut.

## [0.45.0] - 2026-10-10

### Added

- Ship protected task-context loading with the Runtime 0.3 API and held artifact verification.

### Fixed

- Require Runtime 0.3 and Herdr 0.5.1 so installed contexts cannot resolve missing producer modules.

## [0.44.2] - 2026-09-29

### Fixed
- The released gemspec now declares `ace-git-github ~> 0.2`, matching the source
  constraint: the previously published 0.44.1 metadata still pinned `~> 0.1.1`,
  which kept published installations resolving ace-git-github 0.1.2 and made
  the released 0.2.0 unreachable through dependency resolution.

## [0.44.1] - 2026-09-27

### Technical
- Enforce new gem dependency floors for review safety in the gemspec.

## [0.44.0] - 2026-09-24

### Changed

- Make review-safe bundles reject command and external diff sources before execution, preserve source snapshots for coverage checks, and fail when required context is incomplete.
- Preserve file and diff bytes in rendered context, including trailing whitespace and final newlines.
- Include top-level files with base and embedded templates in normal bundle output.
- Remove volatile status commands from shipped starter presets.

### Fixed

- Preserve base-file provenance in rendered bundle metadata so PR review can verify it against the reviewed commit.
- Include file inputs in merged bundle source metadata.

## [0.43.9] - 2026-09-02

### Technical
- Included in the coordinated all-package patch release preparation for ACE monorepo review.
## [0.43.8] - 2026-08-12

### Technical
- Extended workflow-resolution feat coverage for gem-shipped `wfi://release/*` baselines (isolated from monorepo overlays) plus a clear failure path for missing release URIs.

## [0.43.7] - 2026-08-12

### Technical
- Raised the `ace-support-core` dependency floor to `~> 0.31` after the principles-first bootstrap guidance release.
## [0.43.6] - 2026-08-12

### Technical
- Aligned gemspec dependency floors with current ACE package minor release lines and safe external minor dependency bumps (no major version jumps).

## [0.43.5] - 2026-04-19

### Changed
- Documented the `bundle.sources` preset shorthand in the configuration and getting-started guides so generated bundle presets can use the public file, command, and preset source-list contract.

## [0.43.4] - 2026-04-19

### Fixed
- Added support for documented `bundle.sources` frontmatter entries so file, command, and preset sources expand through the same public bundle path as direct `files`, `commands`, and `presets` keys.

## [0.43.3] - 2026-04-16

### Technical
- Aligned `TS-BUNDLE-001` preset-loading verification with the documented `**/*.js` routing behavior so valid preset matches are preserved without treating unrelated files as failures.

## [0.43.2] - 2026-04-16

### Fixed
- Corrected `TS-BUNDLE-001` file-pattern verification so root-level markdown matched by `*.md` remains valid while genuinely out-of-scope test files stay excluded.

## [0.43.1] - 2026-04-16

### Technical
- Updated `TS-BUNDLE-001` sandbox setup to source `mise.toml` from `${ACE_E2E_SOURCE_ROOT:-$PROJECT_ROOT_PATH}` so goal runs stay compatible with read-only source mounts.

## [0.43.0] - 2026-04-14

### Changed
- Rewrote `TS-BUNDLE-001` to a retained public-surface goal set by consolidating file-pattern checks into Goal 2, reframing Goal 4 around user-visible routing behavior, and renaming Goal 5 to CLI output consistency and error semantics.

### Technical
- Updated scenario/runner/verifier manifests to the retained 4-goal layout and removed the standalone TC-003 goal assets.

## [0.42.1] - 2026-04-13

### Changed
- Completed the batch i05 migration follow-through for this package and aligned it with the restarted `fast` / `feat` / `e2e` verification model.

### Technical
- Included in the coordinated assignment-driven patch release for batch i05 package updates.


## [0.42.0] - 2026-04-12

### Changed
- Expanded `as-onboard` canonical skill metadata so the public `onboard` assign step is fully described via skill-owned `assign.steps`.
- Migrated package tests to the restarted `fast` / `feat` / `e2e` model: deterministic suites now live under `test/fast/` and legacy `test/integration/` coverage moved to `test/feat/`.
- Updated E2E TC-004 output-routing assertions to accept the observed explicit-stdio routing behavior when compression emits cache-save messaging.

### Fixed
- Added end-to-end support for diff path filters in bundle diff configs so `paths` now flows through section normalization and into `git diff -- <paths>`.
- Made `workflow_resolution_test` robust across repo and sandbox execution contexts by asserting workflow-suffix resolution against package-local WFI sources.
- Hardened TS-BUNDLE-001 sandbox setup by skipping `mise.toml` trust when that file is not present in package-copy sandboxes.
- Reduced brittle TC-001 verifier gating from strict line-count requirements to substantive observed output checks.

## [0.41.2] - 2026-03-31

### Fixed
- Made default bootstrap presets self-contained so generated onboarding guidance no longer depends on external release-specific context.

## [0.41.1] - 2026-03-30

### Fixed
- Removed the generic-project preset dependency on `ace-task` by replacing the task listing command with `ls -1` for plain-repo compatibility.

## [0.41.0] - 2026-03-29

### Changed
- Reworked shipped default bootstrap presets for generic projects: `project` now uses section-driven content, removes stale monorepo/taskflow copy, and includes TODO-oriented scaffold guidance.
- Added a shipped `project-base` preset for lightweight onboarding context in fresh repositories.

## [0.40.6] - 2026-03-29

### Technical
- Normalized published gem metadata so RubyGems and Ruby Toolbox use current release information instead of the 1980 fallback date.

## [0.40.5] - 2026-03-29

### Fixed
- Bumped the `ace-git` runtime dependency constraint to `~> 0.19` so ace-bundle stays aligned with the current git workflow release.

## [0.40.4] - 2026-03-29

### Technical
- Register package-level `.ace-defaults` skill-sources for ace-bundle to enable canonical skill discovery in fresh installs.


## [0.40.3] - 2026-03-29

### Fixed
- **ace-bundle v0.40.3**: Bumped dependency constraints to currently available `~>` ranges on RubyGems and updated release metadata after dependency synchronization.

## [0.40.2] - 2026-03-23

### Added
- Write `.meta.json` sidecar file alongside bundle output when compression is active, providing compression statistics for downstream tools like ace-compressor.

## [0.40.1] - 2026-03-23

### Added
- Display compression statistics line above "Bundle saved" output when compression is active, showing original vs compressed size and line count with percentage reduction.

## [0.40.0] - 2026-03-23

### Changed
- Rewrote README tagline and description to reflect ace-bundle as a general-purpose source bundler (files, commands, git diffs) rather than project-context-only tool.
- Updated gemspec summary and description to match the broadened identity.
- Replaced demo tape scenes to showcase preset caching, protocol loading (`wfi://task/finder`), and task bundling (`task://t.0or`).
- Updated getting-started guide opening to describe general-purpose bundling.

## [0.39.1] - 2026-03-23

### Changed
- Refreshed README presentation after shine review polish pass.

## [0.39.0] - 2026-03-23

### Changed
- Refreshed the README structure, navigation row, and section flow to align with the current ACE package documentation layout pattern.

## [0.38.1] - 2026-03-21

### Technical
- Documented why `BundleLoader` permits `Date` in `YAML.safe_load` for file, frontmatter, inline YAML, and template frontmatter parsing paths.

## [0.38.0] - 2026-03-18

### Changed
- Consolidated TS-BUNDLE-001 output-routing E2E coverage by merging threshold and explicit `--output` override checks into a single goal, reducing scenario test-case count from 6 to 5 while preserving behavior coverage.
- Reindexed CLI parity coverage from Goal 6 to Goal 5 and synchronized scenario/runner/verifier manifests to the 5-goal structure.

## [0.37.2] - 2026-03-18

### Fixed
- Fixed preset auto-format line counting to use raw content for plain files and frontmatter-preserved content, preventing short content from incorrectly being emitted as cached output.

## [0.37.1] - 2026-03-18

### Changed
- Migrated CLI namespace from `Ace::Core::CLI::*` to `Ace::Support::Cli::*` (ace-support-cli is now the canonical home for CLI infrastructure).


## [0.37.0] - 2026-03-18

### Changed
- Removed legacy backward-compatibility behavior as part of the 0.10 cleanup release.


## [0.36.7] - 2026-03-15

### Changed
- Migrated CLI framework from dry-cli to ace-support-cli

## [0.36.6] - 2026-03-13

### Technical
- Updated canonical onboarding skill metadata for in-project workflow execution flow.

## [0.36.5] - 2026-03-13

### Changed
- Updated the canonical bundle and onboarding skills to explicitly run bundled workflows in the current project and execute them end-to-end.

## [0.36.4] - 2026-03-13

### Fixed
- Avoided section compression failures when a frontmatter-only source appears in a fixture by preserving that file content and continuing to compress neighboring files.

## [0.36.3] - 2026-03-12

### Technical
- Added exact-mode enforcement in test execution paths so `ace-bundle` tests no longer rely on agent-mode compression by default.

## [0.36.2] - 2026-03-12

### Technical
- Added regression coverage to verify the newly registered `wfi://demo/create`, `wfi://demo/record`, `wfi://overseer`, and `wfi://prompt-prep` workflow targets resolve and load through `ace-bundle`.

## [0.36.1] - 2026-03-12

### Changed
- Updated handbook workflow guidance to use direct `ace-bundle` invocations instead of legacy slash-command examples.

## [0.36.0] - 2026-03-10

### Added
- Added canonical handbook-owned bundle and onboarding skills, including the new `wfi://onboard` workflow for package-owned onboarding context.


## [0.35.5] - 2026-03-09

### Technical
- Hardened the invalid `bundle.pr` loader test to stub `Ace::Git::Molecules::PrMetadataFetcher.fetch_diff`, preventing accidental live GitHub CLI/API access during `ace-bundle` test runs.
- Updated the regression fixture to use a frontmatter template file so `load_file` exercises the PR-processing path and validates graceful error handling explicitly.

## [0.35.4] - 2026-03-09

### Fixed
- Fixed post-format bundle compression so command-only and diff-only section bundles still compress when `compressor_mode: agent` is enabled.
- Fixed `SectionCompressor` reordering mixed `_processed_files` arrays so per-source and merged compression preserve the original user-specified file order.

## [0.35.3] - 2026-03-09

### Fixed
- Fixed `SectionCompressor` compatibility with the updated `ace-compressor` cache manifest API so bundle section compression no longer crashes on the removed `labels:` keyword.
- Fixed plain-markdown bundle fallback so `load_plain_markdown` also applies rendered-content compression when compression is enabled.

### Technical
- Updated plain-markdown integration coverage to enable compression explicitly per test instead of depending on ambient repository config state.

## [0.35.2] - 2026-03-09

### Fixed
- Fixed template bundles with command-only sections silently skipping compression by adding post-format in-memory compression via `compress_text` when `SectionCompressor` finds no `_processed_files` to compress.

## [0.35.1] - 2026-03-09

### Changed
- Refined the `project` preset output shape for compression testing by keeping the bundle-focused preset content aligned with the current compressor defaults and validation workflow.

### Technical
- Updated the runtime dependency constraint to `ace-compressor ~> 0.21` for the expanded in-memory agent compression API.

## [0.35.0] - 2026-03-09

### Added
- Added content-only bundle compression for plain markdown files loaded via `load_file` and `load_plain_markdown`, using the real resolved file path directly (no temp files) with native cache support.

### Changed
- Changed `SectionCompressor#call` to compress content-only bundles (no sections) when the default mode is not "off", using the source metadata path for stable cache keys.
- Changed plain markdown integration tests to verify compression behavior under default config instead of bypassing with `compressor: "off"`.

## [0.34.0] - 2026-03-09

### Added
- Added `--compressor on|off` CLI flag as a simple toggle to enable or disable section compression.
- Added `compressor:` section to global bundle config (`source_scope`, `mode`) so projects can set compressor defaults centrally instead of per-preset.
- Added `compressor_config`, `compressor_source_scope`, and `compressor_mode` config helper methods to `Ace::Bundle` module.

### Changed
- Changed `compress_bundle_sections` resolution chain to CLI > preset params > global config, with `--compressor off` as absolute kill switch and `--compressor on` force-enabling `per-source` scope.

## [0.33.0] - 2026-03-09

### Added
- Added native cache integration to `SectionCompressor` using compressor's `CacheStore` with stable label-based keys, eliminating redundant compression on repeated bundle runs with unchanged content.

## [0.32.0] - 2026-03-09

### Added
- Added `--compressor-mode` (`exact`, `agent`) and `--compressor-source-scope` (`off`, `per-source`, `merged`) CLI options for inline section compression.
- Added `SectionCompressor` molecule that compresses bundle section content using ace-compressor's file-based API, supporting both exact and agent engines.
- Added preset-level `compressor_mode` and `compressor_source_scope` configuration with CLI override precedence.

### Fixed
- Fixed `compressor_mode: agent` crashing with `ArgumentError` — agent mode now works through the same file-based compression path as exact mode.

## [0.31.12] - 2026-03-08

### Technical
- Align top-level preset composition integration coverage with the current `BundleData` contract by asserting composition metadata via `result.metadata` and merged rendered output via `result.content`.

## [0.31.11] - 2026-03-04

### Changed
- Bundle cache output now defaults to `.ace-local/bundle`; cache writes respect configured `cache_dir`.


## [0.31.10] - 2026-03-04

### Fixed
- README cache output path example corrected to short-name convention (`.ace-local/bundle/` not `.ace-local/ace-bundle/`)

## [0.31.9] - 2026-03-04

### Technical
- Update handbook reference: cache output path documented as `.ace-local/bundle/` (was `.cache/ace-bundle/`)

## [0.31.8] - 2026-03-04

### Fixed
- Guard against empty `base_content_resolved` replacing document content with nothing when base resolution fails

## [0.31.7] - 2026-03-04

### Fixed
- Resolve `cmd`-type protocol URIs (e.g., `task://`) in `ace-bundle` by capturing command output as a file path, enabling `ace-bundle task://...` to load task files correctly.

### Technical
- Add tests for `resolve_protocol` cmd-type fallback in `BundleLoaderTest`.

## [0.31.6] - 2026-03-03

### Fixed
- Preserve resolved `base` content when `embed_document_source` leaks from top-level preset merge, preventing base workflow content from being overwritten by raw config frontmatter.

## [0.31.5] - 2026-02-25

### Technical
- Bump runtime dependency constraint from `ace-git ~> 0.10` to `ace-git ~> 0.11`.

## [0.31.4] - 2026-02-25

### Fixed
- Ensure plain workflow files without YAML frontmatter load as bundle content instead of returning empty output (`ace-bundle wfi://...`).

### Technical
- Add regression coverage for non-frontmatter workflow loading and align loader tests with content-first behavior.

## [0.31.3] - 2026-02-24

### Technical
- Clarify TS-BUNDLE-001 CLI/API parity E2E runner instructions to treat API `result.metadata[:error]` as a non-zero failure in parity checks.

## [0.31.2] - 2026-02-23

### Fixed
- Resolve `./` prefixed file paths relative to template config directory instead of project root

## [0.31.1] - 2026-02-23

### Changed
- Centralized error class hierarchy: SectionValidationError and PresetLoadError now inherit from Ace::Bundle::Error
- Removed duplicate SectionValidationError definitions

### Technical
- Updated internal dependency version constraints to current releases

## [0.31.0] - 2026-02-22

### Changed
- **Breaking:** Migrated from multi-command Registry to single-command pattern (task 278)
  - Removed `load` subcommand: `ace-bundle load project` → `ace-bundle project`
  - Removed `list` subcommand: `ace-bundle list` → `ace-bundle --list-presets`
  - Removed `version`/`help` subcommands: use `--version`/`--help` flags only
  - Added `--version` and `--list-presets` flags to main command
  - No backward compatibility (per ADR-024)

## [0.30.11] - 2026-02-22

### Changed
- Replace ace-nav subprocess call with in-process SDK (`NavigationEngine#resolve`) for protocol resolution
- Add `ace-support-nav` as runtime dependency (was only used via CLI subprocess)

### Technical
- Remove ace-nav command mock from test helper (no longer needed)
- Update integration test to use SDK directly instead of `CommandExecutor`

## [0.30.10] - 2026-02-22

### Changed
- Standardize `ace-bundle` docs and usage examples to explicit `load` subcommand invocation.

### Technical
- Update CLI routing tests to assert executable behavior (`Open3`), including no-arg help and no implicit default routing.
- Refresh `load` command examples to remove stale `--list` reference and use `--inspect-config`.

## [0.30.9] - 2026-02-22

### Technical
- Update `ace-bundle project` → `ace-bundle load project` in README and usage docs
- Update `ace-bundle project-base` → `ace-bundle load project-base` throughout usage guide

## [0.30.7] - 2026-02-22

### Changed
- Migrate skill naming and invocation references to hyphenated `ace-*` format (no underscores).

## [0.30.6] - 2026-02-19

### Technical
- Update protocol reference documentation to reflect namespaced wfi:// URIs

## [0.30.5] - 2026-02-15

### Fixed
- **SectionProcessor**: Fix typo `orde2` → `order` in comment (line 100)
- **SectionProcessor**: Fix indentation alignment in `merge_contents` method (line 240)

## [0.30.4] - 2026-02-15

### Fixed
- **SectionFormatter**: Fix typo in `format_sections_json_full` method name (`foRmat` → `format`)

## [0.30.3] - 2026-01-31

### Performance
- Moved CLI integration tests to E2E test suite (Task 251.06)
  - Created `test/e2e/cli-api-parity.mt.md` for CLI/API output parity tests
  - Created `test/e2e/cli-auto-format.mt.md` for auto-format behavior tests
  - Removed `test/integration/cli_api_parity_test.rb` (1 test, ~0.94s)
  - Removed `test/integration/cli_auto_format_test.rb` (6 tests, ~1.2s)
  - Tests now run via `/ace:run-e2e-test ace-bundle MT-BUNDLE-002`
  - Saves ~2.1s of subprocess overhead from regular test runs

## [0.30.2] - 2026-01-31

### Performance
- Moved section workflow integration tests to E2E test suite (Task 251.05)
  - Created `test/e2e/MT-BUNDLE-001-section-workflow.mt.md` for section workflow tests
  - Removed `test/integration/section_workflow_integration_test.rb` (2 tests)
  - Tests now run via `/ace:run-e2e-test ace-bundle MT-BUNDLE-001`
  - Existing molecule tests already use proper mocking patterns

## [0.30.1] - 2026-01-19

### Added
- Support `preset` and `presets` keys in template frontmatter (Task 217)
  - Recognize preset/presets keys in workflow file frontmatter
  - Process presets from frontmatter with error handling
  - Store loaded presets and errors in bundle metadata

## [0.30.0] - 2026-01-16

### Changed
- Rename context: to bundle: keys in configuration files

## [0.29.1] - 2026-01-15

### Technical
- Patch version bump

## [0.29.0] - 2026-01-15

### Added
- Initial release as ace-bundle (renamed from ace-context)
- All module namespaces updated from `Ace::Context` to `Ace::Bundle`
- All requires updated from `ace/context` to `ace/bundle`
- Configuration directory renamed from `.ace-defaults/context/` to `.ace-defaults/bundle/`

## [0.28.2] - 2026-01-11

### Fixed
- **Chunked output header**: Added stats header (lines, size, chunk count) before listing chunk paths
  - Previously showed bare paths with no context

## [0.28.1] - 2026-01-11

### Changed
- **Chunked output**: CLI now outputs chunk file paths directly (one per line) instead of index file path
  - Agents can read chunks directly without first reading the index
  - Non-chunked output still shows single file path

## [0.28.0] - 2026-01-11

### Added
- **ContextChunker**: Moved from ace-support-core (this package is the only consumer)
  - `Ace::Bundle::Molecules::ContextChunker` for splitting large outputs
  - `Ace::Bundle::Atoms::BoundaryFinder` for semantic XML boundary detection
  - Preserves `<file>` and `<output>` element integrity when chunking

### Changed
- **BREAKING**: Config key `chunk_limit` renamed to `max_lines` for clarity
- Default max_lines changed from 150000 to 2000 (more practical default)
- Configuration now loaded via `Ace::Bundle.max_lines` instead of `Ace::Core.get(...)`

## [0.27.1] - 2026-01-09

### Changed
- **BREAKING**: Eliminate wrapper pattern in dry-cli commands
  - Merged business logic directly into `Load` and `List` dry-cli command classes
  - Deleted `load_command.rb` and `list_command.rb` wrapper files
  - Simplified architecture by removing unnecessary delegation layer
- Added `PresetListFormatter` atom for reusable list formatting logic

## [0.27.0] - 2026-01-07

### Changed
- **BREAKING**: Migrated CLI framework from Thor to dry-cli (task 179.04)
  - Replaced `thor` dependency with `dry-cli ~> 1.0`
  - Converted CLI class to `Dry::CLI::Registry` pattern with explicit command registration
  - Moved default command routing logic from method_missing to `CLI.start` method


## [0.30.8] - 2026-02-22

### Fixed
- Standardized quiet, verbose, debug option descriptions to canonical strings
