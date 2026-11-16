---
id: 8yf.t.7j0
status: in-progress
priority: high
created_at: "2026-11-16 05:20"
estimate: 0.5d
dependencies: [8yf.t.3m3]
tags: [ace-hitl, release, publish, privacy]
roles: [worker, publisher]
worktree:
  branch: 7j0-release-ace-hitl-privacy-fix-version-bump-gem-build-gem-publish-ensurerootdir-0700-at-creation
  path: .ace-wt/ace-t.7j0
  created_at: "2026-11-16 05:02:00"
  updated_at: "2026-11-16 05:02:00"
  target_branch: main
---

# Release ace-hitl privacy fix: version bump, gem build, gem publish (ensure_root_dir 0700 at creation)

Bounded release commission (host handoff directive): carry the merged privacy
fix (PR85 dc4b25b70, candidate head 2d546b0f2, already on origin/main) through
the normal published-gem release. No new code changes — release only.

## Required outcome

1. ace-hitl version bump (0.24.3 → next minor/patch per semver; the fix is a
   behavior change = minor bump 0.25.0 recommended).
2. Gem build: `gem build ace-hitl.gemspec` — exact artifact name recorded.
3. Gem publish: `gem push ace-hitl-<version>.gem` (requires OTP per the
   established coordinator relay; if OTP unavailable, report the exact
   blocker and hold — do NOT publish without OTP).
4. Report: exact published version, full source SHA (origin/main HEAD at
   publish = dc4b25b70 merge or later), gem artifact SHA256, and the
   install-ready gem name for host successor preparation.

## Constraints

- Release ONLY: no new code changes, no new commits beyond the version bump.
- The 0700 deployed gate remains open until host installs the published gem.
- Preserve the historical reports/receipts: 8yf48k/8yf63f/8yf75v.
- If OTP unavailable: report the exact blocker and hold; do NOT improvise.
- No host/source toolchain substitution; ACE_TOOLCHAIN=installed for
  supervision only.

## Acceptance

Published gem exists on the gem server with the exact version; the source
SHA and artifact SHA256 reported; host deployment readiness confirmed.
