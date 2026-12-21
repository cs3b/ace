# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- Avoid a second model turn after Pi consumes and successfully handles an opted-in HITL terminal notification. Exact matches stay pending without using the Eyes wake budget.

## [0.6.0] - 2026-11-17

### Added

- `ace-watch` CLI for standalone Eyes, watches, loops, exact ACK, report processing, foreground observation and explicit delivery/recovery operations. No Pi session, provider credentials or model inference is needed.
- Private transactional actor state, kernel-backed runner exclusion, per-target delivery/presentation and persisted watch baselines. Concurrent commands preserve newer revisions; foreground and attached processes stop cleanly.

### Changed

- Pi is an optional adapter to the installed CLI. Core modules ship once in the gem runtime; projected extensions contain only the adapter. Existing session snapshots import once into an empty actor, preserving pending work and ACKs.
- Model-visible Eyes output and presentation tracking share a UTF-8 byte limit; model metadata contains scalar counts instead of pending maps. Watch deltas describe changes without internal fingerprints.
- Require ace-overseer >= 0.31.5 for CLI source operations and canonical-state readiness. The gem name remains ace-wake.

## [0.5.0] - 2026-11-16

### Changed

- Render every model-visible eyes surface as a bounded plain-text digest (task 8yf.t.imq): wakes carry the semantic delta with next actions instead of a JSON batch dump; `ace_eyes status`, `/eyes status` and tool metadata return a compact overview (≤10 lines / ~2 KB) with omitted counts and a `filter` escape hatch; `process-reports` returns an outcome digest only. Internal event keys, revisions and receipt timings no longer reach the model.
- Acknowledge events by short id inside the tool (`ace_eyes action ack` with `id`, `/eyes ack ID`): exact resolution to one pending event, `deadline:<name>` and `kind:id` forms, unknown/ambiguous ids refused without side effects. Exact revision matching stays internal; unchanged sessions render restored entries with a hash-free fallback note.

### Fixed

- Repeated unchanged observations never repeat a delivered delta, and a degraded source is always named with its error head in status instead of hiding behind a healthy summary.
- `/eyes status [FILTER]` renders the digest again: the status renderer was scoped inside the tool closure, so every command invocation failed with `ReferenceError`.
- Remote observation rows (`pr`, `pr-activity`, `issues`) render readable notes with ackable forge references (`pr forgejo-lab#93 open "Title"`, `issues forgejo-lab: 3 open`) instead of an indistinguishable "pr changed" line that could never be acknowledged.
- Ref acknowledgement is held to the revision the model was actually presented (wake prefix or status details): a stale id acknowledges exactly its presented revision and keeps any newer unseen revision pending to re-report; a ref presented in no rendering this session refuses until status or a wake shows it. Restored entries acknowledge through their non-hash persisted id once presented. Ambiguous ids name their bounded candidates instead of advising the form that was refused.
- Assignment notes include the wire `state` (running/paused/done), degraded sources beyond the line budget group behind an omitted marker, and next actions never render an `undefined` acknowledgement id.

## [0.4.0] - 2026-11-12

### Changed

- Initialize configured eyes and compose report processing with healthy observation and exact revision acknowledgements.
- Show the pending wake-budget resume deadline in eyes status.

### Fixed

- Describe the eyes deadline timestamp as absolute epoch milliseconds in the agent tool schema, preventing durations from being mistaken for future deadlines.


## [0.3.0] - 2026-11-10

### Added

- Publish observation evidence for Linux and macOS. Pace observation budgets, defer notifications until idle, and deliver deadlines after an in-flight observation without stale duplicate wakes.

### Fixed

- Explicit reconciliation retries an unconfirmed notification in the same session while keeping confirmed deliveries suppressed until acknowledgment.

## [0.2.0] - 2026-10-31

### Added

- Agent-callable eyes start with configPath, returning initial pending revisions
  without a redundant wake; quota breakers and retirement remain protected.

## [0.1.0] - 2026-10-30

First publishable release of the ace-wake asset package (task family
8xs.t.pu0).

### Added

- Publishable gem packaging: `ace-wake.gemspec`, `lib/ace/wake/version.rb`,
  changelog, Rakefile.
- Extension source under `handbook/extensions/ace-wake/` — the standard
  handbook projection tree — as the single copy (task 8xs.t.pu0.0);
  deployment converged from the gem (`ace-handbook sync --provider pi`,
  `ace-lab install` extension projections) instead of the manual host copy.
- Minitest wrapper executing the JavaScript suite (`node --test`) so
  `ace-test ace-wake` runs the real extension tests.
- Zero-idle window coverage (8xs.t.pu0.f): 30 minutes of healthy silence
  consume zero model turns while technical polling is counted separately.
- Secret-ask coverage: a redacted watch wakes with the case reference only.

### Changed

- Eyes and user subscriptions coexist (task 8xs.t.pu0.2): `/eyes start` no
  longer retires active loops/watches, and `/watch add`/`/loop add` are no
  longer rejected while eyes observes — one shared delivery infrastructure,
  no competing observation ownership.
- Secret asks wake with the reference only (task 8xs.t.pu0.9): a watch armed
  with `redact` (secret HITL cases) strips the delta's content excerpt, so a
  delivered OTP never passes through the model; the message points at the
  secure channel. Normal asks still name the answer.

### Fixed

- macOS environment fixture: watch delta path assertions compare against
  the canonical realpath of the watched case file (`/var` vs
  `/private/var` tmpdir).
