# Changelog

All notable changes to ace-review will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.62.5] - 2026-12-20

### Changed

- Recognize timestamped advice during review.

## [0.62.4] - 2026-12-19

### Added

- Invite reviewers to flag missing or stale project advice without blocking delivery.
- Include [Keep review evidence tied to the candidate](migrations/8zimby-baseline.md) in the gem for existing projects.
- Preserve Pi native execution receipts in review metadata and in the cleaned feedback synthesis artifact when supplied by the adapter.

## [0.62.3] - 2026-11-10

### Fixed

- Parse review JSON containing literal Markdown fences without truncating valid findings.

## [0.62.2] - 2026-10-23

### Added

- Formal reviewer-owned, exact-head provider approval and read-only approval verification through the forge-neutral review flow; comments do not substitute for approval.



## [0.62.1] - 2026-10-20

### Changed

- Unify `wfi://review/pr` with the coworker role rules: state the shared 3/2/10 convergence rule (minimum 3 full rounds, last 2 consecutive clean, maximum 10 with escalation) and reference the reviewer role workflow (`wfi://coworker/reviewer`) and its deterministic `ace-coworker rounds record` counters instead of duplicating them.

### Added

- Cover the adopted forge-neutral typed PR subject fix (qkc.0, commit 9b9d72d65) in the fast suite: URL parsing never rewrites a forge URL to github.com or guesses a host (exact host, port and base-path expectations), performs no network calls, and extracts the number and repository identity for every accepted shape (number, `owner/repo#number`, GitHub `/pull/` and Forgejo `/pulls/` URLs, including port and base-path URLs).

