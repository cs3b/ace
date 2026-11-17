# ace-wake

Pi agent extension: `/loop` timers and `/watch` file subscriptions that wake
idle agents with bounded, coalesced wake messages through `sendUserMessage`
only. Definitions survive reload/restart with exactly-once re-registration;
there is no cron, daemon, heartbeat, or delivery-queue engine.

## Provenance

This directory is the canonical source of the ace-wake extension. It was
developed and tested inside `ace-handbook-integration-pi/handbook/extensions/ace-wake/`
and moved here (verbatim, with its JavaScript test suite) as its top-level
home. The deployed copy at `~/.pi/agent/extensions/ace-wake` is root-owned,
dated 2026-10-16, and is a STALE generation of this source (no eyes, no
worktree inbox discovery, no watch deltas); it was intentionally left
untouched.

This package is a publishable gem (task 8xs.t.pu0.0). The extension source
lives at `handbook/extensions/ace-wake/` (single copy) and ships in the
`ace-wake` gem; deployment is converged, not manual:

- `ace-handbook sync --provider pi` projects it into a project's
  `.pi/extensions` (the pi provider manifest declares
  `extensions_package: ace-wake`);
- the `ace-lab` installer projects it from the EXACT installed gem version
  into each manifest-declared extension directory (`gemset.extensions`),
  reporting the loaded version and any restart need.

## Standing observation

`/eyes` keeps observing source revisions while an agent is working. It does
not enqueue a follow-up during that turn: the agent can acknowledge a revision
it handles itself. Once the agent is idle and its other pending messages have
cleared, the next observation delivers any still-unhandled revisions. This can
delay notification by one observation interval, but avoids turns for changes
already handled during the active turn.

The effective observation interval is the larger of `intervalSeconds` and
`3600 / maxObservationsPerHour` seconds, rounded up to a whole timer interval.
Local deadlines are checked on timer ticks even when source reads are throttled.
Extra observations can consume the remaining hourly allowance; the timer stays
armed and observation resumes automatically in the next window, including
after restart. The hourly wake allowance limits delivery while observation
continues to coalesce pending revisions. Delivery resumes with the next
window. Provider quota and failure breakers still require explicit recovery.

### Bounded digests, not pending-map dumps

Every model-visible eyes surface renders bounded readable text; internal
64-hex event keys, revisions and receipt timings never reach the model.

- Unchanged observations wake nobody. A healthy idle `ace_eyes action status`
  answers with one line (`eyes observing · no changes pending · …`).
- A wake carries the semantic delta only: one line per change with a readable
  note and the next action (`report 8xhq2e success (task 148) — run ace_eyes
  action process-reports …`), an omitted count when the batch or backlog is
  larger, and fixed guidance. Single changes stay within 1–3 lines; the text
  is hard-bounded at 10 lines / 2048 characters.
- `ace_eyes action status` (and `/eyes status [FILTER]`) shows a compact
  overview: state, pending count, wake budget, source health, then the
  decision-needed events first. Large backlogs group behind an omitted count
  with a `filter` hint (kind or id substring). Degraded sources are always
  named with their error head — failures are never silently hidden.
- `ace_eyes action process-reports` returns only its outcome digest: counts,
  per-event outcome lines with bounded messages, and how many completed
  report revisions were acknowledged internally. Operational failures stay
  tool errors, never quiet success.
- Acknowledgement resolves short ids inside the tool: `ace_eyes action ack`
  with `id` (also `/eyes ack ID`) matches exactly one pending event —
  `deadline:<name>` for deadlines, `kind:id` when a bare id is ambiguous —
  and refuses unknown or ambiguous targets without side effects. Model-facing
  acks are held to the revision the model was actually shown (wake or
  `ace_eyes status`): a stale id acknowledges its presented revision and
  keeps any newer unseen revision pending to re-report. The operator
  `/eyes ack` command acts under explicit human authority on the revision the
  operator just viewed. Exact revision matching remains internal; display
  never acknowledges.

## Mount-aware poll fallback

`/lab/state/hitl-address/ace` (the HITL transport folder) is a FUSE/virtiofs
mount where inotify event delivery is unreliable: a registered `/watch` never
fires there. The watch port (`wake/watch-subscription.js`) classifies every
watched target through a `statfsFn` port (`node:fs.statfsSync` by default;
string fstype or Linux `f_type` magic number) and, for targets on unreliable
mounts (virtiofs, fuse, fuseblk, fusectl), runs a 2.5 s reconcile timer that
re-stats the aggregate fingerprint and wakes on change. `fs.watch` stays
primary everywhere else; a failing or unsupported statfs keeps `fs.watch`
primary rather than failing the watch.

## Ask bridge (the `ace-hitl ask` contract)

`ace-hitl ask` is create + send + arm + END TURN: it never blocks and never
polls. The asking agent's Ruby process drops one wake-request file into
`<session cwd>/.ace-local/hitl/wake-requests/<case id>.json`:

```json
{"schema": "ace.wake.ask/v1", "kind": "ask", "case_id": "8xhkep",
 "case_path": "/abs/worktree/.ace-local/hitl/8xhkep-slug/8xhkep-slug.hitl.s.md"}
```

The extension consumes that folder WITHOUT any agent turn activity
(`wake/ask-bridge.js`, wired in `index.js` as `startAskBridge`): a small
internal watch port anchors on the folder — or, while it does not exist yet
(the first `ask` creates it), on its nearest existing ancestor and promotes
itself once it appears — and its reconcile passes arm one scoped registry
watch named `ask-<case id>` on the case file, then consume the request.
When the answer lands (the Captain's reply flows through the transport into
the case file), the case file's fingerprint changes and the wake fires with
the `## Answer` section as its excerpt, so the wake carries the answer
content; the agent acts immediately on wake. Arming is idempotent (an
already-armed case consumes a stale request without re-arming, which would
reset the baseline and could swallow a landed answer), an unreadable case
file leaves the request pending, and the armed watch persists through
reload/restart like any registry watch — nothing expires on the asker side.
On unreliable mounts the armed watch fires only through the poll fallback
above; that fallback is what makes ask work end to end there.

## Tests

```sh
node --test test/*.test.mjs
```

Run from this directory. The glob covers the deterministic unit/acceptance
suites only; the env-gated real-runtime acceptance in `test/acceptance/` is
excluded and skipped when its environment is missing.

Two environment caveats:

- `test/report-wake-worktree.test.mjs` spawns this clone's `bin/ace-hitl`,
  which needs the repository's bundler setup and `ACE_TOOLCHAIN=auto` (the
  repo dev default). An inherited `ACE_TOOLCHAIN=installed` shell makes
  those two tests fail.
- `test/acceptance/pi-sdk-acceptance.test.mjs` runs the extension inside the
  REAL Pi SDK runtime. It needs `PI_PKG_ROOT` (the pi-coding-agent package
  directory) and `EXT_PATH` (the published entrypoint
  `handbook/extensions/ace-wake/index.js`), and is normally driven by the
  ace-handbook-integration-pi feat harness
  (`bin/ace-test ace-handbook-integration-pi feat`):

  ```sh
  PI_PKG_ROOT="$(npm root -g)/@earendil-works/pi-coding-agent" \
    EXT_PATH="$PWD/handbook/extensions/ace-wake/index.js" \
    node --test test/acceptance/pi-sdk-acceptance.test.mjs
  ```
