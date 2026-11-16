---
id: 8yf.t.286
status: pending
priority: medium
created_at: "2026-11-16 00:51:47"
estimate: TBD
dependencies: []
tags: [ace-test-runner, bug, toolchain, hermetic-fixture]
---

# ace-test-runner 0.28.2: hermetic test children cannot resolve bundler (GEM_*/BUNDLE_* stripped) — subprocess test workers die pre-test on installed runtime

Generic product defect candidate, commissioned SEPARATELY per host
clarification on 8yf.t.1al (2026-11-16): the host diagnoses only actual
installation defects; genuine generic runner defects are ACE product work.

## Observed defect (probe-proven, evidence from 8yf1bc on 8yf.t.1al)

The installed runner's hermetic fixture contract blocks every `GEM_*` /
`BUNDLE_*` key from deterministic children (ace-test-runner 0.28.2
`EnvironmentPolicy`; blocked prefixes asserted by its own tests). Subprocess
test children therefore resolve `bundle` (PATH) to the installed release
binstub, which requires a `bundler` gem spec — but the release bundle is not
in the child GEM_PATH and this ruby has no bundler default spec. Child startup
fails before any test runs (`Activating bundler (~> 2.6) failed: Could not
find 'bundler' (~> 2.6) among 54 total gem(s)`).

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

## Direction constraints (from host clarification)

- The installed runtime's supervising-tool scope (ACE_TOOLCHAIN=installed) is
  separate from the project's development/test dependency contract.
- Fix belongs in ACE product (ace-test-runner EnvironmentPolicy / fixture
  contract), NOT in host runtime repair and NOT via gem installs at runtime.
- Root cause naming in the evidence is a starting hypothesis; the assigned
  worker must re-verify against the current source and design the fix with
  tests (blocked-prefix contract vs. child resolvability are in tension —
  design carefully).

## Acceptance (worker/reviewer/integrator when commissioned)

Subprocess-mode suite workers on the installed runtime start and execute
tests; suite no longer shows the bundler-activation startup failures;
hermeticity guarantees (deterministic env) preserved where they matter;
no-diff controls on unrelated packages unchanged; executed tests green on
candidate HEAD; standard PR/approval/integrator gates.

NOT dispatched yet — queued behind the active 8yf.t.1al commission.
