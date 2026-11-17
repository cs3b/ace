---
id: 8yf.t.fg3
status: in-progress
priority: high
created_at: "2026-11-16 10:17:53"
estimate: 
dependencies: []
tags: [ace-overseer, ace-wake, eyes-readiness, process-defect, delegation-gate]
roles: [worker, reviewer, integrator]
worktree:
  branch: fg3-ace-overseer-eyes-ready-gate-wake-user-turn-injected-before-first-assistant-completion-makes-session-branch-permanently-unpassable-work-on-refuses-all-delegation-despite-healthy-eyes
  path: .ace-wt/ace-t.fg3
  created_at: "2026-11-16 11:11:16"
  updated_at: "2026-11-16 11:11:16"
  target_branch: main
---

# ace-overseer eyes-ready gate: wake user turn injected before first assistant completion makes session branch permanently unpassable — work-on refuses ALL delegation despite healthy eyes

## Precise cause (root-diagnosed 2026-11-16, read-only)

`Ace::Overseer::Molecules::EyesEvidence.ready?` (ace-overseer 0.31.2,
`lib/ace/overseer/molecules/eyes_evidence.rb`) linearly scans the coordinator
Pi session branch from the start-contract prompt to the latest
`ace-wake-eyes` snapshot and **returns false at the FIRST intervening user
turn** unless a recovery tuple (completed assistant turn + binding-known
observer process + stale-healthy snapshot) has already been validated EARLIER
in the scan. When a wake (or any queued user turn) is injected into the open
FIRST turn — pi appends the queued message and the assistant continues to a
single later `stop` — the first completion sits AFTER the intervening user
turn, so no recovery can ever precede it. Every later healthy snapshot is
unreachable; the scan permanently returns false for the whole session.

`CoworkerLauncher#check_eyes!` (`coworker_launcher.rb:453`) then refuses every
`ace-overseer work-on` with "delegation requires the coordinator's active
eyes" — for ALL tasks and roles — while `ace_eyes` status / process-reports /
ack remain fully healthy (all sources ok, errors 0, breaker nil, fresh
snapshot, observer process alive and foreground).

## Measured evidence (pane w4:p19, session
`ace-session-20261116-2494-2c1clt/.../2026-11-16T09-53-26-694Z_01a1e3c6-9ca6-7d25-985c-021f3bcd7568.jsonl`)

- branch indices: start prompt=6, init binding=2 (ownerCwd /lab/ace, process
  {pid 2690, startedAt linux:b66f8659-…:57554}), intervening wake user=35,
  first assistant stop=38, first post-stop eyes snapshots=39/40/41.
- snapshots 39+ individually verify healthy (enabled, not retired, breaker
  nil, errors 0, ownerCwd match, process match, observed<=now, config ranges,
  all six required sources "ok") — traced per-sub-check, all true.
- observer pid 2690 alive and foreground in the pane; eyes.json
  {scope: all, recipient: overseer} correct; yet `ready?` => false and the
  gem's own `ready?` re-invocation returned false while the traced recovery
  predicate at 39–41 passes — the unconditional user-turn rejection fires
  first (at idx 35, complete still false).
- effect: publisher gate for 8yf.t.7j0 blocked ~9 minutes despite healthy
  observation; two `work-on` attempts refused; no executor could start.

## Trigger

Any wake/user delivery that lands before the overseer session's first
assistant completion. Under standing wake loops (8xr.t.9o9) this is
systematic, not exceptional. Related-but-distinct: 8yf.t.3ew (managed
re-entry deadlock), 8xr.t.9o9 (wake loop features).

## Fix constraints (Captain directive 2026-11-16)

- Generic fix ONLY in the ace-overseer package source, via the normal
  managed lifecycle (worker/reviewer/integrator, ace-review 3/2/10 + formal
  exact-head approval), then version bump/release/publish through owned
  roles; installed f39 runtime and host selector must NOT be patched.
- Fix direction (worker decides within commission): on an intervening user
  turn, continue the scan and require a subsequent completed assistant turn
  plus a current-binding healthy snapshot (recovery semantics) instead of
  unconditional false; stay fail-closed when no such proof exists — no
  readiness faking, no effect replay, no eyes bypass.
- Interim authorized restore path (transport only, root-executed): fresh
  coordinator pi session in the same pane identity contract, first turn
  completing before any wake/user delivery is injected; then the gate passes
  via the designed recovery path. No code change by root.

## Acceptance

- Reproduction: session branch with wake-before-first-stop refuses work-on
  forever; fixed validator accepts it only with a later completed turn +
  current-binding healthy snapshot, and still refuses without one.
- Regression: pre-existing pass shapes (clean first turn; wake after a
  completed turn) keep passing; no eyes bypass; fail-closed retained.
- Full 3/2/10 + formal approval on the exact fix head; release receipt via
  owned publisher; host install closes it.
