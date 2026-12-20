# Changelog

All notable changes to ace-support-nav will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.28.11] - 2026-12-20

### Changed

- Ship timestamped advice while preserving existing review history.

## [0.28.10] - 2026-12-19

### Technical

- Include [Check local task protocol registrations](migrations/8zimby-baseline.md) in the gem for existing projects.

## [0.28.9] - 2026-12-18

### Fixed

- Install the `task://` protocol with Nav. Both direct lookup and captured paths use the selected task executable and reject ambiguous references.

### Changed

- Require `ace-support-cli` 0.6.11 or later for RubyGems launcher selection. To use `task://`, install `ace-task` 0.42.0 or later for `show --require-unique`.

## [0.28.8] - 2026-10-20

### Fixed
- Honor `ACE_TOOLCHAIN=installed` for published-gem execution and context propagation without source-runtime fallback; retain default auto development behavior.

## [0.28.7] - 2026-09-27

### Technical
- Resolve temporary test paths through symlinks.

### Added
- `ace-nav resolve <uri> --why` prints every duplicate candidate in resolution order with its source, priority, and origin, marks the winner, and states the source-priority rule, making override precedence observable without planting probe files.


## [0.28.6] - 2026-09-02

### Technical
- Included in the coordinated all-package patch release preparation for ACE monorepo review.
## [0.28.5] - 2026-08-12

### Technical
- Raised the `ace-support-core` dependency floor to `~> 0.31` after the principles-first bootstrap guidance release.
## [0.28.4] - 2026-08-12

### Technical
- Aligned gemspec dependency floors with current ACE package minor release lines and safe external minor dependency bumps (no major version jumps).

## [0.28.3] - 2026-06-30

### Technical
- Stabilized navigation create-from-template fast-test expectations against the current working directory used for generated files.

## [0.28.2] - 2026-04-20

### Technical
- Stabilized `TS-NAV-001` discovery-listing verification by requiring canonical `list.*` captures for the public `ace-nav list` workflow.

## [0.28.1] - 2026-04-16

### Technical
- Updated `TS-NAV-001` sandbox setup to source `mise.toml` from `${ACE_E2E_SOURCE_ROOT:-$PROJECT_ROOT_PATH}` so resource-navigation smoke runs stay compatible with read-only source-root mounts.

## [0.28.0] - 2026-04-15

### Changed
- Reworked `TS-NAV-001` E2E coverage to public-surface goal contracts by rewriting discovery/resolve/listing goals around actionable user outcomes instead of extension-priority internals.
- Added `TC-006 create-from-template public path` coverage to verify end-to-end creation behavior through `ace-nav create` with real filesystem outputs.
- Updated package Quick Start guidance to include one complete user journey (`resolve -> list -> sources -> create`) and explicit user-facing success signals.

## [0.27.3] - 2026-04-13

### Fixed
- Deduplicated `cookbook://` listing output by canonicalized resource path while preserving source priority when overlaps occur.
- Canonicalized dedupe keys with `File.realpath` (with fallback to `File.expand_path`) so symlinked and real source roots collapse to one cookbook entry.
- Added regression coverage for mixed source types and real-path vs symlink-path overlaps to lock dedupe behavior.

## [0.27.1] - 2026-04-13

### Changed
- Completed the batch i05 migration follow-through for this package and aligned it with the restarted `fast` / `feat` / `e2e` verification model.

### Technical
- Included in the coordinated assignment-driven patch release for batch i05 package updates.


### Changed
- Migrated package tests to the restarted `fast` / `feat` / `e2e` model, moved deterministic coverage into `test/fast` and `test/feat`, refreshed `TS-NAV-001` decision metadata/setup for sandbox reliability, and updated README testing guidance to the new lane contract.

## [0.26.3] - 2026-04-01

### Fixed
- Switched protocol source config loading from `YAML.load_file` to `YAML.safe_load_file` with explicit safe-load options.

### Changed
- Documented the intent of the project-local `cookbook://` protocol override to prevent accidental cleanup of required monorepo behavior.

## [0.26.2] - 2026-04-01

### Fixed
- Restricted `cookbook://` inferred extension matching to cookbook-specific forms (`.cookbook`, `.cookbook.md`) so plain `.md` files are not inferred as cookbook assets.

## [0.26.1] - 2026-04-01

### Fixed
- Deduplicated `cookbook://` listings across overlapping source registrations and resource scans.
- Added explicit project-local cookbook source support at `.ace-handbook/cookbooks` and mapped cookbook create targets to the `cookbooks/` directory.

### Changed
- Aligned cookbook protocol create-template placeholders with lint-safe brace format and tightened canonical extension matching.

## [0.26.0] - 2026-04-01

### Added
- Added `cookbook://` protocol defaults, extension inference, categories, and create template for cookbook resource discovery.

## [0.25.2] - 2026-03-29

### Technical
- Normalized published gem metadata so RubyGems and Ruby Toolbox use current release information instead of the 1980 fallback date.


## [0.25.1] - 2026-03-29

### Fixed
- **ace-support-nav v0.25.1**: Bumped dependency constraints to currently available `~>` ranges on RubyGems and updated release metadata after dependency synchronization.

## [0.25.0] - 2026-03-23

### Added
- Added getting-started demo tape and recorded GIF showing `ace-nav sources`, `list`, and `resolve` commands.

### Changed
- Added Quick Start section with `ace-nav` CLI examples and handbook link in README footer navigation.
- Added `docs/**/*` to gemspec file glob for demo and documentation assets.

## [0.24.0] - 2026-03-23

### Changed
- Refreshed the README layout for clearer package positioning, quick section navigation, and streamlined `ace-nav` usage/configuration guidance.

## [0.23.4] - 2026-03-22

### Changed
- Standardized README usage examples to consistently run `ace-nav` and `ace-test` commands via `mise exec --` for clear execution context.

## [0.23.3] - 2026-03-22

### Changed
- Refreshed README structure with explicit purpose framing, standardized license/footer sections, and consistent support-package layout.
- Updated README navigation examples and feature inventory to include canonical `skill://` protocol usage.

## [0.23.2] - 2026-03-19

### Changed
- Expanded `TS-NAV-001` Goal 1 to include `ace-nav sources` command evidence capture in the runner and verifier contracts.
- Tightened Goal 4 and Goal 5 verifier expectations for missing-resource identification and protocol-specific shorthand evidence.

## [0.23.1] - 2026-03-18

### Changed
- Migrated CLI namespace from `Ace::Core::CLI::*` to `Ace::Support::Cli::*` (ace-support-cli is now the canonical home for CLI infrastructure).


## [0.23.0] - 2026-03-18

### Changed
- Removed legacy backward-compatibility behavior as part of the 0.10 cleanup release.


## [0.22.1] - 2026-03-15

### Changed
- Migrated CLI framework from dry-cli to ace-support-cli

## [0.22.0] - 2026-03-12

### Added
- Added explicit `start_path:` support to `SourceRegistry` so protocol source discovery can be rooted at an arbitrary project instead of always using process cwd.

### Technical
- Added regression coverage for rooted source discovery used by nav-backed handbook skill inventory.

## [0.21.0] - 2026-03-12

### Added
- Added project and user handbook override root support for dedicated `.ace-handbook` and `~/.ace-handbook` directories, including default `ace-nav create` targets under the new project root.

### Changed
- Changed project-local workflow registration and user-facing nav docs to point at `.ace-handbook` instead of `.ace/handbook`.

### Technical
- Added regression coverage for `@project` / `@user` source discovery under the new override roots and for default create-target placement.

## [0.20.0] - 2026-03-09

### Added
- Added scanner/CLI/regression coverage for canonical `skill://` wildcard and direct lookup behavior, including priority-based duplicate resolution for canonical `SKILL.md` paths.

### Changed
- Converted default `skill-sources` registration to gem-backed canonical discovery config and aligned it with `handbook/skills` + `*/SKILL.md` matching.

## [0.19.0] - 2026-03-09

### Added
- Added canonical `skill://` protocol defaults for package-owned skill discovery.
- Added default `skill-sources` scaffold for `handbook/skills` registration in nav protocol configuration.

## [0.18.2] - 2026-03-04

### Fixed
- Sandbox-safe HOME isolation in user-source and user-protocol tests to avoid permission errors when writing under real `~/.ace`.

## [0.18.1] - 2026-03-04

### Changed
- Default nav cache directory now uses `.ace-local/nav`.


## [0.18.0] - 2026-03-04

### Added
- `resolve_cmd_to_path` method for programmatic resolution of cmd-type protocol URIs (e.g., `task://ref`)

### Fixed
- Prevent argument injection in `resolve_cmd_to_path` by escaping reference before command template interpolation
- Add 10-second timeout to cmd protocol execution to prevent indefinite hangs

## [0.17.10] - 2026-02-23

### Technical
- Updated internal dependency version constraints to current releases

## [0.17.9] - 2026-02-22

### Changed
- Migrate `ace-nav` to the standard multi-command help pattern with explicit top-level `help`, `--help`, and `-h` commands.
- Remove implicit default-command routing and require explicit `resolve`/`list`/`create`/`sources` command usage.
- Update README and command help examples to canonical explicit command forms.

### Technical
- Remove custom default-routing from `CLI` (`start`, `KNOWN_COMMANDS`, `DEFAULT_COMMAND`) and switch executable dispatch to `Dry::CLI.new(...).call(arguments: ...)`.
- Normalize no-argument invocation to `--help` in `exe/ace-nav` and preserve legacy `--sources` / `--create` aliases via executable argument translation.
- Update integration tests to assert explicit dry-cli invocation behavior.

## [0.17.7] - 2026-02-19

### Technical
- Add test coverage for subdirectory protocol resolution patterns

## [0.17.6] - 2026-02-17

### Fixed
- Add `--tree` option to Resolve command to prevent dry-cli from calling `exit(1)` on unknown option
  - This caused integration tests to crash mid-process, breaking both grouped and single-batch test execution
  - `ace-test-suite` reported 0 tests for ace-support-nav because the subprocess died before minitest output

### Technical
- Remove dead `navigation_integration_test.rb` that was permanently skipped via `runnable_methods` returning `[]`
- Consolidate E2E test configuration fixtures

## [0.17.5] - 2026-02-11

### Changed
- Simplified path resolution in `ProtocolSource` to consistently use project root
- Extracted `find_project_root` private method for cleaner code structure

### Technical
- Migrate E2E tests to per-TC directory format
- Add E2E tests for ace-nav and ace-timestamp

## [0.17.4] - 2026-02-02

### Fixed
- Protocol listing with empty path (`wfi://`) now correctly lists all resources
  - Empty path after `://` is now normalized to `nil` in `ResourceUri`
  - Enables `pattern = uri.path || "*"` to default to wildcard
- Bare protocol names (`wfi`, `tmpl`, `guide`) now auto-expand to `protocol://` format
  - Added `normalize_protocol_shorthand` in Resolve command
  - Both `ace-nav wfi` and `ace-nav wfi://` now list all workflow instructions
- Extension inference prefix matching bug (TC-004)
  - `start_with?` was too permissive, matching `multi-ext.guide.md` when searching for `multi-ext.g`
  - Now validates character following candidate is either end-of-string or dot separator

## [0.17.3] - 2026-01-24

### Added
- Extension inference for protocol resolution (task 224)
  - Add `ExtensionInferrer` atom for DWIM extension inference
  - Configure inference via `.ace/nav/config.yml` with `extension_inference.enabled` and `fallback_order`
  - Add `inferred_extensions` to protocol configs (guide.yml, wfi.yml)
  - Update `ProtocolScanner` to use inference when exact match fails
  - Strip extensions using both protocol and inferred extension lists

## [0.17.2] - 2026-01-16

### Changed
- Updated README.md references from ace-context to ace-bundle (task 206)

## [0.17.1] - 2026-01-15

### Changed
- Migrate CLI commands to Hanami pattern
  - Move commands from `commands/` to `cli/commands/`
  - Update namespace from `Commands::*` to `CLI::Commands::*`
  - Update test file references for new namespace

## [0.17.0] - 2026-01-12

### Changed
- **BREAKING**: Renamed gem from `ace-nav` to `ace-support-nav`
  - Namespace changed from `Ace::Nav` to `Ace::Support::Nav`
  - Import path changed from `require "ace/nav"` to `require "ace/support/nav"`
  - Gem dependency changed from `ace-nav` to `ace-support-nav`
  - Executable remains `ace-nav` for backwards compatibility
  - User config path `.ace/nav/` preserved for backward compatibility

### Migration Guide
```ruby
# Before
require "ace/nav"
Ace::Nav.config
Ace::Nav::CLI.start(ARGV)

# After
require "ace/support/nav"
Ace::Support::Nav.config
Ace::Support::Nav::CLI.start(ARGV)
```

## Previous Releases (as ace-nav)

For detailed changes prior to 0.17.0, see the git history of the ace-nav directory before the rename (commit da99d457b and earlier).

### Notable releases before rename:

- **0.16.1**: Eliminated wrapper pattern in dry-cli commands
- **0.16.0**: Migrated CLI framework from Thor to dry-cli
- **0.15.0**: Thor CLI migration with standardized command structure
- **0.14.0**: Minimum Ruby version raised to 3.3.0
- **0.13.0**: Renamed `.ace.example/` to `.ace-defaults/`
- **0.10.0**: Added task:// Protocol Support
- **0.9.0**: Initial release with core navigation functionality


## [0.17.8] - 2026-02-22

### Fixed
- Standardized quiet, verbose, debug option descriptions to canonical strings
