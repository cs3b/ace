---
id: 8yf.t.286
status: in-progress
priority: medium
created_at: "2026-11-16 00:51:47"
estimate: TBD
dependencies: []
tags: [ace-test-runner, bug, toolchain, hermetic-fixture]
roles: [worker, reviewer, integrator]
worktree:
  branch: 286-ace-test-runner-0282-hermetic-test-children-cannot-resolve-bundler-gembundle-stripped-subprocess-test-workers-die-pre-test-on-installed-runtime
  path: .ace-wt/ace-t.286
  created_at: "2026-11-16 20:48:02"
  updated_at: "2026-11-16 20:48:02"
  target_branch: main
---

# ace-test-runner 0.28.2: hermetic test children cannot resolve bundler (GEM_*/BUNDLE_* stripped) — subprocess test workers die pre-test on installed runtime

Generic product defect candidate, commissioned SEPARATELY per host
clarification on 8yf.t.1al (2026-11-16): the host diagnoses only actual
installation defects; genuine generic runner defects are ACE product work.

## Observed defect (REVISED per host factual correction 2026-11-16 — history:
## the original worker hypothesis overstated the prohibition)

The installed runner's hermetic fixture contract rejects AMBIENT preservation
of `GEM_*` / `BUNDLE_*` keys (ace-test-runner 0.28.2 `EnvironmentPolicy`:
blocked ambient categories; validation applies rejection ONLY to preserve
keys). Subprocess test children therefore keep PATH, resolve the operational
release's `bundle` binstub, but lose GEM_HOME/GEM_PATH/BUNDLE_GEMFILE; the
ruby without a default bundler spec fails activation before any test runs
(`Activating bundler (~> 2.6) failed: Could not find 'bundler' (~> 2.6) among
54 total gem(s)`).

CORRECTION (host diagnostics 20261116-test-environment, findings.md + proof):
EXPLICIT fixture GEM_*/BUNDLE_* overrides ARE allowed — applied after
sanitization — and proven working through the exact published subprocess
builder (fixture-owned Gemfile/lock + separate pure-Ruby dependency home:
1 test, 4 assertions green; operational parent unchanged; `preserve: [GEM_HOME]`
raises the documented EnvironmentSetupError). The broadly worded blocked-prefix
comment in the source does not match a prohibition on explicit overrides.

Sanctioned fix direction for project fixture work: explicit per-fixture
overrides via the published subprocess builder (ambient preservation stays
rejected). What remains UNVERIFIED: whether the ACE worktree has a complete,
correct development bundle and fixture configuration — the assigned worker
must establish the actual project closure (host proof does not cover it) and
handle the remaining baseline failures (B2/B3) separately.

Monorepo impact: `ace-test-suite` 42/53 packages fail at worker startup with
0 tests executed, identical signature; per-target `--direct` runs are green
where the fixture is applied in-process.

## Evidence

- Worker failure report: HITL 8yf224 (recorded), durable evidence committed at
  aafdc8b4e in worktree ace-t.1al:
  `.ace-tasks/8yf.t.1al-lab-setup-followup-forgejo-canonical/verification-8yf1bc.md`
- Candidate and baseline fail identically (no-diff controls B1–B3) — not
  caused by any project change.
- Report artifacts: `.ace-local/test/reports/hitl-hermes/ce439f2d-…`,
  `59937d00-…`, `19587556-…`, `4fcff89b-…`.

## Direction constraints (host clarification + factual correction)

- The installed runtime's supervising-tool scope (ACE_TOOLCHAIN=installed) is
  separate from the project's development/test dependency contract.
- Fix belongs in ACE product (ace-test-runner EnvironmentPolicy / fixture
  contract and/or per-fixture explicit overrides), NOT in host runtime repair
  and NOT via gem installs at runtime. Host diagnostics (read-only) are
  authoritative for the published-interface facts; host does not diagnose
  project-side work.
- Explicit per-fixture overrides via the published subprocess builder are the
  SANCTIONED mechanism (ambient preservation stays rejected).
- The worker's original hypothesis (all overrides forbidden) is corrected
  above; its honest red reports remain valid records.

## Acceptance (worker/reviewer/integrator when commissioned)

Subprocess-mode suite workers on the installed runtime start and execute
tests; suite no longer shows the bundler-activation startup failures;
hermeticity guarantees (deterministic env) preserved where they matter;
no-diff controls on unrelated packages unchanged; executed tests green on
candidate HEAD; standard PR/approval/integrator gates.

Dispatched and delivered: worker leg 8yfv79 (candidate 093e34e17, record
verification-8yfv79.md), reviewer leg 8yfv791 (round evidence and
publication handoff in verification-8yfv791.md). Supersedes the stale
queued note below, kept for history: originally NOT dispatched yet — queued
behind the active 8yf.t.1al commission.
