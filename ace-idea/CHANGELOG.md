# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.21.8] - 2026-12-20

### Changed

- Ship timestamped advice while preserving existing review history.

## [0.21.7] - 2026-12-19

### Technical

- Include [Preserve the boundary between ideas and tasks](migrations/8zimby-baseline.md) in the gem for existing projects.

## [0.21.6] - 2026-09-02

### Technical
- Included in the coordinated all-package patch release preparation for ACE monorepo review.
## [0.21.5] - 2026-08-12

### Technical
- Raised the `ace-support-core` dependency floor to `~> 0.31` after the principles-first bootstrap guidance release.
## [0.21.4] - 2026-08-12

### Technical
- Aligned gemspec dependency floors with current ACE package minor release lines and safe external minor dependency bumps (no major version jumps).

## [0.21.3] - 2026-04-20

### Fixed
- Updated stale idea workflow and root quick-start docs so `next` is consistently documented as the root-scope queue alias rather than a physical `_next` folder.

### Technical
- Tightened `TS-IDEA-001` move-to-next E2E contracts so Goal 3 requires raw update/list artifacts and verifies the `next` transition before the later archive step mutates final state.

## [0.21.2] - 2026-04-18

### Fixed
- Pinned `TS-IDEA-001` to a sandbox-local `.ace-ideas` root so archive-listing lifecycle coverage no longer depends on ambient project-root discovery.

### Technical
- Added a CLI regression proving `ace-idea list --in archive` surfaces an idea immediately after `update --move-to archive`.

## [0.21.1] - 2026-04-16

### Fixed
- Updated `TS-IDEA-001` sandbox setup to source `mise.toml` from `${ACE_E2E_SOURCE_ROOT:-$PROJECT_ROOT_PATH}`, keeping idea lifecycle runs compatible with read-only source-root mounts.

## [0.21.0] - 2026-04-14

### Changed
- Reworked `TS-IDEA-001` lifecycle runner instructions around public command-output ID flow (`create` output to `update`/archive transitions) instead of hidden frontmatter ID recipes.

### Technical
- Reduced duplicated list assertions across lifecycle scenario goals and added lightweight scenario freshness metadata (`last-verified` + freshness policy) for E2E maintenance.

## [0.20.2] - 2026-04-13

### Fixed
- Made create-time collision retries deterministic by reusing one precomputed payload across retries so clipboard capture and LLM enhancement are not rerun with divergent inputs.

### Technical
- Added manager-level regression coverage to enforce payload reuse semantics across collision retries.

## [0.20.1] - 2026-04-13

### Fixed
- Added atomic idea-ID reservation during create so concurrent creates fail fast with retryable collision semantics instead of racing through non-atomic prechecks.

### Technical
- Narrowed idea ID-existence scans to ID-prefixed glob matches and added regression coverage for reservation-lock collision handling.

## [0.20.0] - 2026-04-13

### Fixed
- Added duplicate persisted idea-ID detection to doctor health checks and made frontmatter-only doctor validation fail when duplicates are present.
- Added bounded retry handling for `ace-idea create` ID collisions, including retry-exhaustion failures and enforcement that same-ID/different-slug creates are not treated as success.

### Technical
- Added regression coverage for duplicate-ID doctor failures, create-time retry semantics, and orphan-artifact cleanup guarantees.

## [0.19.3] - 2026-04-13

### Fixed
- Added bounded retry handling for `ace-idea create` ID collisions so success is emitted only after a unique persisted idea ID exists.
- Enforced create-time collision semantics where "same ID, different folder slug" is no longer treated as successful creation.
- Added clear retry-exhaustion failure messaging for create-time ID collisions.

### Technical
- Updated molecule, command, and feature regression coverage to validate ID-retry semantics and no-orphan cleanup behavior.

## [0.19.2] - 2026-04-13

### Fixed
- Report duplicate persisted idea IDs as explicit doctor health-check errors with file-path context.
- Include duplicate ID detection in `ace-idea doctor --check frontmatter` and fail health status when duplicates are present.

### Technical
- Added organism and CLI regression coverage for duplicate ID failures and frontmatter-only doctor checks.

## [0.19.1] - 2026-04-13

### Changed
- Completed the batch i05 migration follow-through for this package and aligned it with the restarted `fast` / `feat` / `e2e` verification model.

### Technical
- Included in the coordinated assignment-driven patch release for batch i05 package updates.


### Changed
- Migrated deterministic package coverage to `test/fast` and `test/feat`, retained lifecycle workflow coverage in `test/e2e`, and updated E2E scenario metadata to the restarted `fast`/`feat`/`e2e` contract.

## [0.18.5] - 2026-03-31

### Changed
- Role-based idea enhancement defaults.

## [0.18.4] - 2026-03-29

### Changed
- Role-based idea enhancement defaults.


## [0.18.3] - 2026-03-29

### Technical
- Normalized published gem metadata so RubyGems and Ruby Toolbox use current release information instead of the 1980 fallback date.

## [0.18.2] - 2026-03-29

### Technical
- Register package-level `.ace-defaults` skill-sources for ace-idea to enable canonical skill discovery in fresh installs.


## [0.18.1] - 2026-03-29

### Fixed
- **ace-idea v0.18.1**: Bumped dependency constraints to currently available `~>` ranges on RubyGems and updated release metadata after dependency synchronization.

## [0.18.0] - 2026-03-23

### Fixed
- Corrected `--enhance` flag reference in README to `--llm-enhance` matching the actual CLI option.

### Changed
- Updated gemspec summary to align with README tagline emphasizing the capture-to-execution lifecycle.
- Rewrote folder documentation to clarify that folders are user-defined; only `_archive` has special behavior.
- Updated `--move-to` option descriptions in usage docs to reflect any-named-folder support.
- Added `ace-idea status` example output to usage reference.
- Documented clipboard platform behavior in getting-started prerequisites (macOS rich vs generic fallback).
- Re-recorded getting-started demo with list, create, archive, and status scenes running in the main project.

## [0.17.4] - 2026-03-23

### Changed
- Refreshed `README.md` to match the new package layout pattern with logo/badges, quick links, and use-case-led positioning.

## [0.17.3] - 2026-03-22

### Technical
- Aligned the getting-started demo tape output path with the checked-in asset.
- Updated prioritize workflow wording to use current queue terminology instead of backlog language.

## [0.17.2] - 2026-03-22

### Fixed
- Clarified the README, getting-started guide, and usage reference so the `next` queue is documented as the root-scope view rather than a physical `_next` folder.

## [0.17.1] - 2026-03-22

### Fixed
- Replaced Kramdown-only code block markup with fenced Markdown blocks in the getting-started and usage docs.
- Added `docs/**/*` to the gemspec file manifest so the packaged gem ships the documentation files linked from the README.

## [0.17.0] - 2026-03-22

### Changed
- Reworked the package documentation with a landing-page README, tutorial getting-started guide, full usage reference, handbook catalog, demo assets, refreshed gem metadata messaging, and updated idea workflows to match the current six-command CLI.

## [0.16.0] - 2026-03-20

### Changed
- Expanded `TS-IDEA-001` E2E lifecycle coverage with a new archive-transition goal and aligned list-filter runner/verifier contracts with root-scope behavior.

## [0.15.1] - 2026-03-18

### Changed
- Migrated CLI namespace from `Ace::Core::CLI::*` to `Ace::Support::Cli::*` (ace-support-cli is now the canonical home for CLI infrastructure).


## [0.15.0] - 2026-03-18

### Changed
- Removed legacy backward-compatibility behavior as part of the 0.10 cleanup release.


## [0.14.4] - 2026-03-15

### Changed
- Migrated CLI framework from dry-cli to ace-support-cli

## [0.14.3] - 2026-03-13

### Changed
- Updated the canonical idea review skill to explicitly run its bundled workflow in the current project and execute it end-to-end.

## [0.14.2] - 2026-03-12

### Changed
- Updated the idea-lifecycle E2E runner instructions to capture the created idea file path and frontmatter content as first-class artifacts.

## [0.14.1] - 2026-03-08

### Technical
- Removed obsolete doctor CLI test coverage for deleted `provider_cli_args` behavior and corrected quiet-mode unhealthy test block closure.

## [0.14.0] - 2026-03-08

### Changed
- Remove hardcoded `providers.cli_args` config; use ace-llm `@preset` suffixes for provider permission flags

## [0.13.5] - 2026-03-06

### Fixed
- `ace-idea list` now prints the summary line even when no ideas match the current scope.

## [0.13.4] - 2026-03-05

### Fixed
- Legacy `cancelled` idea statuses are now normalized to `obsolete` in idea loading and display stats so `ace-idea list` no longer surfaces a non-canonical status bucket.

### Changed
- Frontmatter validation now emits a warning when derived `location` metadata is stored in idea frontmatter.
- Doctor auto-fix now supports migrating legacy `cancelled` status to `obsolete`.
- Doctor auto-fix now supports removing derived `location` from idea frontmatter.

### Technical
- Added regression tests for legacy status normalization in formatter output.
- Added validator and fixer tests for `location` cleanup and `cancelled` migration paths.

## [0.13.3] - 2026-03-05

### Changed
- Updated E2E expectation wording for `ace-idea` move-to-next flow to match current root-scope behavior (no dedicated `_next` directory) and align verification output with `root` scope.

## [0.13.2] - 2026-03-05

### Changed
- E2E idea-lifecycle expectations were updated for default root-scope behavior (no legacy `_next` relocation requirement).

## [0.13.1] - 2026-03-04

### Fixed
- Restored backward-compatible legacy `doctor_cli_args` fallback when using nested `idea.doctor.cli_args`.

### Changed
- Preserved compatibility for legacy codex default shorthand values when normalizing provider CLI args.

## [0.13.0] - 2026-03-04

### Changed
- Renamed doctor agent CLI argument config from `doctor_cli_args` to nested `doctor.cli_args`.
- Converted default doctor CLI args for `gemini` to array format.

- Switched default doctor arg values to provider-array format.

## [0.12.4] - 2026-03-03

### Changed
- Config: replaced `special_folders` map with `special_folder_prefix: "_"` (prefix-based detection replaces hardcoded folder list)

## [0.12.3] - 2026-03-03

### Changed
- IdeaCreator uses two-tier naming: folder slug (5 words) and file slug (7 words) for concise folders with descriptive filenames

## [0.12.2] - 2026-03-03

### Changed
- List items: ID, tags, and folder are dimmed for visual contrast with title
- Attachments only shown in `show` output, no longer in list items

## [0.12.1] - 2026-03-03

### Fixed
- `IdeaScanner#scan_in_folder("next")` returned no results — root items have `special_folder: nil`, not `"next"`; corrected filter to `r.special_folder.nil?` matching TaskScanner and RetroScanner

## [0.12.0] - 2026-03-03

### Added
- Colored status symbols in list output: pending (default), in-progress (yellow), done (green), obsolete (dim) — TTY-aware, no color when piped
- `last_folder_counts` on `IdeaScanner` and `IdeaManager`: exposes per-folder item counts from the full scan for use in stats line
- `list --help` status legend with ANSI colors matching list output

### Changed
- Status symbols replaced from emoji (⚪🟡🟢⚫) to Unicode shapes (○▶✓✗) for consistent terminal rendering and colorization support
- `format_list` and `format_stats_line` accept `global_folder_stats:` parameter, always showing folder breakdown in stats line even when viewing a filtered subset

## [0.11.0] - 2026-03-02

### Added
- `--move-to` / `-m` option on `update` command: relocate idea to a special folder (archive, maybe, anytime) or back to root (next/root//)

### Changed
- `update` command now accepts `--move-to` alone (no `--set` required), replacing the standalone `move` command

### Removed
- Standalone `move` command — use `update --move-to` instead
- `IdeaManager#move` method — use `IdeaManager#update(move_to:)` instead

## [0.10.0] - 2026-03-02

### Added
- `--git-commit` / `--gc` flag on `create`, `update`, and `move` commands to auto-commit changes via `ace-git-commit`

## [0.9.0] - 2026-03-02

### Added
- `status` CLI command showing up-next ideas, summary stats, and recently completed ideas
- `--up-next-limit` and `--recently-done-limit` options for status command (configurable via config.yml)
- `IdeaDisplayFormatter.format_status` and `format_status_line` class methods for status overview rendering
- Config defaults: `status: { up_next_limit: 7, recently_done_limit: 7 }`

## [0.8.0] - 2026-03-02

### Added
- `IdeaScanner#last_scan_total` exposes total item count before folder filtering
- `IdeaManager#last_list_total` exposes total item count for "X of Y" stats display
- `IdeaDisplayFormatter.format_list` and `format_stats_line` accept `total_count:` parameter
- CLI list command passes total count through to formatter for contextual stats

## [0.7.0] - 2026-03-02

### Added
- `IdeaDisplayFormatter.format_stats_line` for generating stats summary (e.g., "Ideas: ⚪ 3 | 🟡 1 | 🟢 2 • 6 total • 33% complete")
- `format_list` now appends a stats summary line after the item list (omitted for empty lists)

## [0.6.0] - 2026-03-02

### Changed
- `IdeaManager#list` defaults to `in_folder: "next"` — shows only root ideas by default (excludes _archive, _maybe, etc.)
- `IdeaScanner#scan_in_folder` supports virtual filters ("next" for root-only, "all" for everything)
- `IdeaCreator` rejects virtual filter names ("next", "all") in `--move-to` option
- Use `--in all` to see all ideas including special folders (previous default behavior)
- Remove `next: _next` from default config special folder mappings

## [0.5.0] - 2026-02-28

### Changed
- `IdeaMover#move` now accepts an optional `date:` keyword argument; when moving to `_archive`, the idea is placed under a B36TS month/week partition (e.g. `_archive/8p/4/{folder}/`) instead of a flat `_archive/` directory
- `IdeaManager#move` automatically extracts `completed_at` or `created_at` from idea frontmatter and passes it as the archive date, falling back to `Time.now`

## [0.4.2] - 2026-02-28

### Added
- `doctor_cli_args` configuration map for the `doctor --auto-fix-with-agent` workflow so each provider can define any required CLI args (default maps `gemini` to `yolo`).
### Fixed
- `ace-idea doctor --auto-fix-with-agent` now only passes CLI args when the configured map contains an entry, preventing Gemini CLI from receiving unsupported flags while still honoring other providers (tests cover the CLI map lookup).

## [0.4.1] - 2026-02-28

### Added
- `doctor` command: extended auto-fix support for additional issue types
  - Auto-fix for missing opening '---' delimiter (prepends proper frontmatter)
  - Auto-fix for legacy folder naming (generates new b36ts ID and renames folder)
  - Category folder detection (skips folders with only subdirectories, no files)
- 16 fixable patterns (up from 14)

### Technical
- 13 new tests for extended auto-fix functionality (230 total tests)

## [0.4.0] - 2026-02-28

### Added
- `doctor` command: comprehensive health checks for ideas with auto-fix and agent support
  - Structure validation (folder naming, spec files, stale backups, empty directories)
  - Frontmatter validation (delimiters, YAML syntax, required/recommended fields)
  - Scope/status consistency checks (terminal status in _archive, etc.)
  - Health score (0-100) based on errors/warnings
  - `--auto-fix` for safe automatic fixes (14 fixable patterns)
  - `--auto-fix-with-agent` to launch LLM agent for remaining issues
  - Output formats: `--json`, `--quiet`, `--verbose`, `--summary`
  - Filters: `--check (frontmatter|structure|scope)`, `--errors-only`
  - Other options: `--no-color`, `--dry-run`, `--model`
- `IdeaValidationRules` atom: pure validation predicates for status, ID, scope consistency
- `IdeaFrontmatterValidator` molecule: per-file frontmatter validation
- `IdeaStructureValidator` molecule: directory structure validation
- `IdeaDoctorFixer` molecule: auto-fix engine with dry-run support
- `IdeaDoctorReporter` molecule: terminal/JSON/summary formatting
- `IdeaDoctor` organism: orchestrates all validation checks
- `doctor_agent_model` config default (`gflash`) for `--auto-fix-with-agent`

### Technical
- 108 new tests covering all doctor components (230 total tests with v0.4.1 additions)

## [0.3.1] - 2026-02-28

### Fixed
- Test performance: stub `llm_available?` in LLM-related tests to prevent real API calls (43s → <0.2s)

## [0.3.0] - 2026-02-28

### Changed
- Refactored `IdeaLoader` to use shared `FrontmatterParser` and `TitleExtractor` from `ace-support-items`
- Refactored `IdeaFrontmatterDefaults.serialize` to delegate to shared `FrontmatterSerializer`
- Refactored `IdeaManager` to use shared `FrontmatterParser`, `FrontmatterSerializer`, and `FilterApplier`
- Updated dependency: `ace-support-items ~> 0.2` (was `~> 0.1`)

### Added
- `--filter` option on `list` command: `ace-idea list --filter status:pending --filter tags:ux|design`
- `IdeaManager#list` accepts `filters:` parameter for generic `key:value` filter syntax
- Supports OR values (`key:a|b`), negation (`key:!value`), and AND across multiple filters

## [0.2.4] - 2026-02-28

### Added
- E2E test scenario `TS-IDEA-001-idea-lifecycle` with three test cases: TC-001 (create idea), TC-002 (list with filters), TC-003 (move to folder)

### Technical
- Updated `idea/capture` workflow: corrected done-state description to use `ace-idea move <id> --to archive` + `ace-idea update <id> --set status=done`
- Updated `idea/prioritize` workflow: replaced `ace-idea reschedule` commands with folder-based `ace-idea move` prioritization
- Fixed `bin/ace-idea` wrapper to load from `ace-idea/exe/ace-idea` (was incorrectly loading from `ace-taskflow/exe/ace-idea`)

## [0.2.3] - 2026-02-28

### Technical
- Added explicit `require "json"` to `IdeaLlmEnhancer` (prevents runtime NameError in cold process)
- Removed unused `DEFAULT_STATUS` / `DEFAULT_LLM_MODEL` constants from `IdeaConfigLoader`
- Removed redundant inline `require "ace/support/items"` inside `IdeaCreator#generate_slug`

## [0.2.2] - 2026-02-28

### Fixed
- Path traversal in `--to` / `--move-to` options — boundary check via `File.expand_path` in `IdeaMover#move` and `IdeaCreator#determine_target_dir`
- YAML serializer now quotes YAML-ambiguous values (`true`, `false`, `null`, numbers)
- `rebuild_file` uses `IdeaFrontmatterDefaults.serialize` for consistent inline-array format (was: `YAML.dump` block format)
- `IdeaLlmEnhancer` JSON extraction uses regex to handle LLM preamble before code block
- `IdeaLoader#list_attachments` filters hidden OS files (`.DS_Store` etc.)

### Added
- `spec.executables` in gemspec — `ace-idea` binary now installs correctly via `gem install`

## [0.2.1] - 2026-02-28

### Fixed

- Sanitize attachment filenames to prevent path traversal (reject `../` and null bytes)
- `--root` option in `list` now validates path stays within `root_dir` boundary
- Atomic file writes in `update_idea_file` using temp file + `File.rename` pattern
- `gem_root` path calculation corrected (was resolving to `lib/` instead of gem root)
- `ArgumentError` from clipboard failures caught in `exe/ace-idea` with friendly message
- TOCTOU race condition in `IdeaMover` replaced with `File.rename` + cross-device fallback
- Same-path move in `IdeaMover` now returns early (no-op) instead of raising misleading error
- Config loader rescues only `Errno::ENOENT` / `Psych::SyntaxError` instead of `StandardError`
- Formatting drift after repeated `update` calls fixed (strip leading newline in `parse_file`)
- YAML serializer now quotes all YAML special characters (`@`, `*`, `&`, `!`, `%`, `[`, `]`, etc.)
- CLI `update` command uses `FieldArgumentParser` for type inference (arrays, booleans, numerics)

### Technical

- Regression tests for path traversal (attachment filenames, `--root`), same-path no-op, null bytes
- Total: 109 tests, 336 assertions, 0 failures

## [0.2.0] - 2026-02-28

### Added

- `ace-idea` CLI executable with 5 commands: `create`, `show`, `list`, `move`, `update`
- `IdeaCLI` registry (`lib/ace/idea/cli.rb`) following dry-cli Registry pattern
- `create` command: positional content, `--title`, `--tags`, `--move-to`, `--clipboard`, `--llm-enhance`, `--dry-run`
- `show` command: display by ref with `--path` and `--content` mode flags
- `list` command: filter by `--status`, `--tags`, `--in FOLDER`, `--root`
- `move` command: relocate idea with `--to FOLDER` (short names: archive, maybe, next, root)
- `update` command: `--set K=V`, `--add K=V`, `--remove K=V` for frontmatter mutation
- `version` and `help` commands via `ace-support-core` DryCli helpers
- SIGINT handling with exit code 130 in `exe/ace-idea`
- `dry-cli ~> 1.0` runtime dependency
- Handbook workflow instructions moved from `ace-taskflow`: `idea/capture.wf.md`, `idea/capture-features.wf.md`, `idea/prioritize.wf.md`
- CLI integration tests covering all 5 commands and error paths

## [0.1.1] - 2026-02-28

### Added

- Integration tests covering full create→show→update→move→list roundtrip lifecycle
- Clipboard edge case tests: empty content, binary data, oversized content, gem unavailable
- LLM enhancement fallback tests at the manager level
- Concurrent b36ts ID collision tests (two ideas within the 2-second encoding window)
- Performance tests verifying scan completes within threshold for 500+ idea collections

### Fixed

- `IdeaCreator` now handles duplicate folder names when two ideas share the same b36ts ID
  and slug (appends numeric counter `-2`, `-3`, etc. to ensure unique directories)

## [0.1.0] - 2026-02-28

Extracted from `ace-taskflow` v0.42.11 (was `Ace::Taskflow::Idea::*`) into a dedicated gem.

### Added

- Initial release with core operations and model
- `IdeaIdFormatter` atom for raw 6-char b36ts ID generation (no type markers)
- `IdeaFilePattern` atom for `.idea.s.md` file glob patterns
- `IdeaFrontmatterDefaults` atom for frontmatter generation and serialization
- `Idea` model (Struct) with id, status, title, tags, content, path, file_path, special_folder, created_at, attachments, metadata
- `IdeaConfigLoader` molecule for config cascade (gem defaults -> user -> project)
- `IdeaScanner` molecule wrapping DirectoryScanner for `.idea.s.md` files
- `IdeaResolver` molecule wrapping ShortcutResolver for 3-char suffix shortcuts
- `IdeaLoader` molecule for loading idea directories with frontmatter parsing and attachment enumeration
- `IdeaCreator` molecule for full idea creation with clipboard support and LLM enhancement
- `IdeaLlmEnhancer` molecule with hardcoded 3-Question Brief system prompt
- `IdeaClipboardReader` molecule for system clipboard capture (text, rich, images)
- `IdeaMover` molecule for relocating idea folders to special folders
- `IdeaDisplayFormatter` molecule for terminal output formatting
- `IdeaManager` organism orchestrating all operations with config-driven root directory
- Default configuration in `.ace-defaults/idea/config.yml`
