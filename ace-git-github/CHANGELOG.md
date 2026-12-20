# Changelog

All notable changes to ace-git-github will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.6.2] - 2026-12-20

### Changed

- Ship timestamped advice while preserving existing review history.

## [0.6.1] - 2026-12-19

### Technical

- Include [Bind readiness to the reviewed GitHub base](migrations/8zimby-baseline.md) in the gem for existing projects.

## [0.6.0] - 2026-12-18

### Added

- Verify the reviewed base branch and commit via `ready_pull_request_at_base` with `ace-git` 0.34.0 or later.

### Changed

- Reject malformed ready head or base SHAs with `ArgumentError` before contacting GitHub. Supply 40 lowercase hexadecimal digits for each commit.
- Require complete repository, branch, revision and draft evidence for draft creation. Reject capped lookups and existing PRs with a different draft state.
- Verify the head and base on both sides of a ready transition. Skip the write for an already-ready match and report an unconfirmed outcome when the result changes or remains a draft.

## [0.5.0] - 2026-10-23

### Added

- Formal reviewer-owned, exact-head provider approval and read-only approval verification through the forge-neutral review flow; comments do not substitute for approval.


### Fixed

- Prove PAT/App user/App installation actors through authenticated GraphQL viewer instead of REST /user; classify unverifiable viewers and integration access refusals truthfully before approval.

## [0.4.0] - 2026-10-03

### Added
- GitHub issue tracking through the shared provider contract, including repository-bound lookup and mutation.

### Fixed
- Issue labels are looked up and created on demand before attachment (concurrent creations tolerated), and the label listing no longer sends the gh-incompatible `--slurp` + `--jq` combination.

## [0.3.0] - 2026-10-02

### Added
- Repository-bound GitHub PR comment and review retrieval, comment create/update, and thread resolution through the shared provider contract.
- Correlation-based comment reconciliation after uncertain posts and explicit malformed or unsupported result classification.

## [0.2.0] - 2026-09-28

### Added
- PR lifecycle mutations with atomic provider-side expected-head enforcement:
  exact-match lookup (`find_open_pull_requests`), idempotent draft-create
  reconciliation, expected-head merge via the gh match-head-commit flag,
  head-verified update/ready.
- Cross-repository PR provenance: head repository URL resolved from gh
  evidence and returned in normalized PR evidence.
- Classified lifecycle failures (conflicting matches, expected-head conflict,
  unknown create outcome with reconciliation identity).

### Changed
- `gh pr view`/`list` JSON field sets extended with head-repository fields.


### Added
- PR lifecycle mutations with atomic provider-side expected-head enforcement:
  exact-match lookup (`find_open_pull_requests`), idempotent draft-create
  reconciliation, expected-head merge via the gh match-head-commit flag,
  head-verified update/ready.
- Cross-repository PR provenance: head repository URL resolved from gh
  evidence and returned in normalized PR evidence.
- Classified lifecycle failures (conflicting matches, expected-head conflict,
  unknown create outcome with reconciliation identity).

### Changed
- `gh pr view`/`list` JSON field sets extended with head-repository fields.


## [0.1.2] - 2026-09-26

### Added
- `IssueSync.available?` probe: true when the `gh` CLI is installed and authenticated, letting callers treat GitHub sync as best-effort.

## [0.1.1] - 2026-09-24

### Fixed
- Pass PR number and repository as separate `gh` arguments for cross-repository pull requests.

## [0.1.0] - 2026-09-21

### Added

- Initial GitHub provider package implementing the forge-neutral ace-git provider contract.
- Owns all `gh` CLI invocation, output parsing, and authentication verification
  (moved out of the ace-git core as part of foundation chunk F0, task 8wk.t.l1e).
- Normalized evidence translation for pull requests, issues, checks, and repository
  metadata, with the shared classified failure taxonomy (no silent fallbacks).
- Shared provider-contract parity suite coverage against scripted fakes.
