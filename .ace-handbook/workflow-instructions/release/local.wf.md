---
name: release-local
description: Prepare coordinated multi-package releases locally (version/changelog/lockfile/commit)
allowed-tools: Bash, Read, Edit
argument-hint: package-name... bump-level
doc-type: workflow
purpose: coordinated local release-preparation workflow
update:
  update_frequency: on-change
  frequency: on-change
  last-updated: '2026-12-19'
---

# ACE Local Release Workflow

## Goal

Release every modified ACE package in one pass, update each package version and changelog, update the root
`CHANGELOG.md` once, and create one coordinated release commit or one coordinated release commit set when repo commit-splitting is active.  
This workflow is for local release preparation only and does **not** publish to RubyGems.

## Prerequisites

* Repository root contains the target `ace-*` packages
* Implementation and verification work is already complete
* Each target package has exactly one `lib/**/version.rb` file and a package `CHANGELOG.md`
* You understand Semantic Versioning and Keep a Changelog conventions

## Project Context Loading

* Read and follow: `ace-bundle project`
* Review the working tree: `git status --short`
* Load: Keep a Changelog and Semantic Versioning 2.0.0 specifications

## Process Steps

### 1. Resolve Inputs

Treat workflow arguments as:

* zero or more package names such as `ace-assign`
* optional global bump level: `patch`, `minor`, or `major`

Rules:

* If one of `patch|minor|major` is present, apply it to every selected package.
* If package names are present, release only those packages.
* If no package names are present, auto-detect packages from the current working tree.
* If releasing a selected package requires dependent ACE gemspec constraints to move forward, auto-add those dependent packages to the release set as follower packages.

### 2. Detect Target Packages

When auto-detecting, inspect all current changes **and** recent commits on the branch:

```bash
# Working-tree changes (uncommitted)
git status --short
git diff --name-only
git diff --cached --name-only
git ls-files --others --exclude-standard

# Recent commits since divergence from main (catches already-committed changes)
git diff origin/main...HEAD --name-only
```

Use the union of all sources. Working-tree checks catch uncommitted edits; the `origin/main...HEAD` diff catches changes already committed by a prior step (e.g., `work-on-task` in a fork subtree).

Include packages using these rules:

1. Any changed path starting with `ace-.../` contributes that top-level package.
2. A changed project config path `.ace/<namespace>/config.yml` contributes the package that owns
   `ace-*/.ace-defaults/<namespace>/config.yml`.
3. Deduplicate and sort the final package list.

Build the namespace owner map from gem defaults:

```bash
find ace-* -path '*/.ace-defaults/*/config.yml'
```

Interpret each match as:

* package: the first path segment
* namespace: the segment between `.ace-defaults/` and `/config.yml`

Examples:

* `.ace/assign/config.yml` -> `ace-assign`
* `.ace/task/config.yml` -> `ace-task`
* `.ace/e2e-runner/config.yml` -> `ace-test-runner-e2e`

Do not auto-select a package from:

* root `CHANGELOG.md`
* `Gemfile.lock`
* task specs or cache files
* a `.ace/<namespace>/...` path with no unique package owner

If no packages are found, stop and report:

```text
No releasable packages detected from the current diff. Pass package names explicitly or modify ace-* package files / uniquely owned .ace/<namespace>/config.yml files.
```

### 3. Validate Package Structure

For each target package, verify:

```bash
find ace-[package]/lib -name version.rb
[ -f "ace-[package]/CHANGELOG.md" ] && echo "✓ CHANGELOG.md"
```

Require exactly one `version.rb` match. If a package is missing `version.rb` or `CHANGELOG.md`, stop before
editing anything.

### 4. Determine Bump Level Per Package

If an explicit bump level was provided, use it for every explicitly selected package.

If a package is auto-added only because its gemspec constraint must move to follow another selected package,
use `patch` by default.

Otherwise choose a bump per package from the unreleased diff:

* `major`: explicit breaking changes only
* `minor`: new capability, new CLI flag, new config key, new workflow/skill behavior, or other
  backward-compatible feature expansion
* `patch`: fixes, compatibility adjustments, refactors, docs, tests, comments, and polish on existing behavior

Bias rules:

* In `release-minor`, prefer `minor` unless the diff is clearly fix-only.
* In review-cycle child phases (`release`, `release-patch-*`), prefer `patch` unless the diff clearly adds a new
  capability.

Record the decision before editing:

```text
ace-assign -> minor
ace-task -> patch
ace-test-runner-e2e -> minor
```

Follower-package rule:

* If package `A` is being released and package `B`'s gemspec must change only to accept `A`'s new version line,
  auto-add `B` to the release set and record `B -> patch`.
* If a follower package was also explicitly named by the operator, honor the operator-provided bump level for that
  package instead of forcing `patch`.

### 5. Update Each Package Release

For each package, in package order:

1. Read the current version from `version.rb`.
2. Calculate the next version using semver.
3. Update `version.rb`.
4. Add a new package `CHANGELOG.md` entry after `[Unreleased]`.
5. If the bump is `minor` or `major`, update any stale dependent gemspec `~>` constraints that now fall behind
   the new version.
6. For every package whose gemspec changed only because of step 5, add that package to the release set as a
   follower package, bump it by `patch` unless explicitly selected otherwise, and give it its own package
   changelog entry.

Check the built gem for the expected timestamped tips and review any ordering warnings from `ace-config modernize list`. These checks are advisory. Preserve older tips and their timestamps.

For new or revised advice in `migrations/*.md`, check that the gemspec ships it.
Keep the `id` stable and increment `revision` only when the recommendation changes.
`introduced_in` identifies the original feature version (the snapshot version for a baseline).
`published_in` is the first gem version shipping this revision. Leave it alone on later releases.
Flag any omissions as suggestions and continue.

Helpful checks:

```bash
rg -n "\"ace-[package]\"" ace-*/*.gemspec
ruby -c "$(find ace-[package]/lib -name version.rb)"
```

Package changelog categories:

* `Added`: new features
* `Fixed`: bug fixes
* `Changed`: behavior changes and refactors
* `Technical`: tests, docs, comments, and maintenance

### 6. Refresh the Workspace Lockfile

After all version and gemspec edits are complete:

```bash
bundle install
```

This updates the shared `Gemfile.lock` once for the coordinated release.

### 7. Update Root CHANGELOG Once

Append items to the existing `## [Unreleased]` section in root `CHANGELOG.md`.

Do **not** create a new versioned entry — version numbers are assigned later at publish time by
`wfi://github/release-publish`.

Rules:

* If `[Unreleased]` already contains category headings (e.g., `### Fixed`), append new bullets to the matching
  categories.
* If a needed category does not exist yet under `[Unreleased]`, create it in canonical order: Fixed, Added,
  Removed, Changed, Technical.
* Distinguish **primary release changes** from **follower side effects**:
  * Primary release changes are packages explicitly selected by the operator or packages with substantive behavior,
    workflow, feature, or documentation changes worth calling out on their own.
  * Follower side effects are packages auto-added only because internal dependency constraints moved forward.
* Include every released package and its new version, but do not give follower side effects equal prominence with
  the primary change set.
* Use normal bullets like `**ace-assign v0.22.8**: ...` for primary release changes.
* Summarize follower side effects in one compact `### Technical` block when the release also contains primary
  changes. Prefer a short lead sentence plus a compact package list instead of one full bullet per follower package.
* Do not create separate root changelog entries per package.
* Do not duplicate items that already appear in the `[Unreleased]` section from a prior `/as-release` run.

Example mixed release shape:

```markdown
## [Unreleased]

### Changed
- **ace-git v0.19.0**: Defaulted GitHub release publishing to package-grouped notes and switched live release
  creation guidance to `--notes-file`.

### Technical
- Dependency-following patch releases after the ace-git 0.19 line update:
  `ace-bundle v0.40.5`, `ace-docs v0.31.4`, `ace-git-commit v0.23.3`, `ace-git-worktree v0.19.3`,
  `ace-overseer v0.13.7`, `ace-prompt-prep v0.23.3`, `ace-review v0.51.3`, `ace-search v0.24.3`
```

### 8. Commit the Coordinated Release

Commit all released package directories plus root release files with one coordinated release commit intent:

```bash
ace-git-commit \
  ace-[package-a]/ \
  ace-[package-b]/ \
  CHANGELOG.md \
  Gemfile.lock \
  -i "release v[VERSION_A] for ace-[package-a] and v[VERSION_B] for ace-[package-b]"
```

Primary rule:

* Prefer one release commit when the repository commit policy allows it.

If repository commit-splitting is active and `ace-git-commit` produces a coordinated release commit set instead of one
commit:

* treat the split result as acceptable only when every emitted commit is release-scoped and together they cover the
  exact intended release paths;
* do not leave partially committed release state behind;
* if the workflow or operator explicitly requires a single commit artifact, collapse the split result immediately
  before continuing.

Also include any additional follower-package directories whose gemspecs changed due to dependency constraint
updates. Those packages must have matching version/changelog updates; do not commit gemspec-only follower changes
without releasing the affected package.

### 9. Final Verification

Verify the final release surface:

```bash
git status --short
```

Checklist:

* every selected package has an updated `version.rb`
* every selected package has a new package changelog entry
* root `CHANGELOG.md` `[Unreleased]` section includes the new items
* every follower package added for dependency constraint updates also has an updated `version.rb`, package changelog
  entry, and root changelog bullet
* `Gemfile.lock` reflects the new internal versions
* no unrelated package was released

## Notes

* `wfi://release/bump-version` remains the single-package helper.
* Use `/as-release` for coordinated multi-package releases.
* When no package arguments are supplied, package selection comes from the current diff rather than from user
  prompts.
* Run `ace-test-e2e ace-monorepo-e2e TS-MONO-001` after publishing only if you need RubyGems propagation verification.
