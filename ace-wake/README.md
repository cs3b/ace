# ace-wake / ace-watch

The ace-wake gem installs **ace-watch**, a standalone CLI for economical Eyes,
file watches and loop timers. Humans, Codex and other agents use the same
commands. Pi is an optional adapter; no model or model credentials are needed
for observation, status, ACK or report-owner reconciliation.

The CLI needs Ruby >= 3.2, Node.js with structuredClone support, and the gem's
runtime dependencies. Eyes delegates canonical observation/report effects to
ace-overseer; configured native sync routes also need ace-hitl-hermes. Missing
owners fail explicitly. No command starts a model, daemon or external service.

## Observe once, inspect, acknowledge

Run from the intended project/worktree. Actor defaults to self; integrations
supply a stable name. There is no newest-session discovery or cwd fallback.

```sh
ace-watch --help
ace-watch --version
ace-watch --actor self eyes start --config eyes.json
ace-watch --actor self eyes observe
ace-watch --actor self eyes status
ace-watch --actor self eyes status --json
ace-watch --actor self eyes ack EVENT_ID --revision EXACT_TOKEN_FROM_JSON_STATUS
ace-watch --actor self eyes process-reports
```

Configuration uses the existing Eyes keys: intervalSeconds, maxEvents,
maxObservationsPerHour, maxWakesPerHour, timeoutMs, maxErrors, maxPending, scope,
recipient and syncRoutes. Existing overseer configuration remains at
.ace-local/overseer/eyes.json under ace-overseer ownership.

Start validates configuration and observes once without enqueuing a redundant
notification. A subsequent observation prints only its new semantic delta;
repeating unchanged state prints no event text and invokes no model. Explicit
status is a compact view (at most ten lines/2048 UTF-8 bytes), with omitted
counts and a kind/id filter. JSON is an explicit diagnostic receipt including
exact revisions and the backlog; automatic foreground output emits only events.

Terminal ACK requires the selected revision. A racing newer revision is
preserved or refused. Report processing uses the existing business owner;
only exact accepted receipts with completed cleanup acknowledge reports.
Incomplete work stays pending for normal idempotent retry. Merely reading,
printing or delivering an event never accepts its business effect.

## Watches, timers and foreground execution

```sh
ace-watch watch add build --path build.log --message 'Inspect build change'
ace-watch loop add reminder --interval 60 --message 'Inspect outstanding work'
ace-watch watch list
ace-watch loop list
ace-watch run
```

Definitions do not silently launch a process. run stays in the foreground;
Ctrl-C or TERM closes handles and releases runner exclusion. A second runner
for the same actor is refused. Remove a definition from another terminal to
stop its live handle. A persisted baseline covers the registration/attachment
gap and identical file bytes stay quiet. Missed loop ticks are not replayed.

Watch output names the changed path/kind and a bounded excerpt; internal
fingerprints stay in the owner state. Use --redact for secret watches. The
existing ask bridge recognizes secret wake requests and strips answer excerpts;
only the case reference is delivered. Existing mount-aware watch reconciliation
and linked-worktree discovery are reused. A failed watch is named in list/status
and emits one actionable failure; repair and remove/re-add it to rearm.

## Recovery and delivery targets

```sh
ace-watch status --json
ace-watch eyes deadline review1 attempt2 ABSOLUTE_EPOCH_MILLISECONDS
ace-watch eyes cancel review1
ace-watch eyes resume --quota-verified
ace-watch eyes retire
```

Resume requires explicit owner verification of quota/readiness. It reconciles
unconfirmed notifications without discarding pending work or durable ACKs.
Inspect the existing effect owners before retrying any external action.

Every adapter lifecycle operation is also public: delivery ready/active/busy,
suspend, settle, confirm ID, reject ID, uncertain, quota and detach. Select a
receiver with --target NAME. ready allows Eyes and subscriptions; active permits
queued subscription follow-ups while Eyes waits for idle; busy/suspend retains
both. confirm proves transport consumption, not business acceptance. reject is
only for a known-unsent attempt; an unknown outcome must remain uncertain.
The selected target's outstanding receipt is visible in status --json.

Default terminal output confirms a successful write automatically. A consumer
using --defer-confirm must confirm its exact receipt itself. Terminal delivery
never suppresses an independent Pi target. Terminal/operator inspection cannot
authorize a model ACK of an unseen revision. --present records only the selected
target's actually rendered revisions; --command-string uses the same argument
grammar as the Pi slash-command adapter. See help for all operations.

## State, Pi and installation

The sole wake owner writes .ace-local/wake/ACTOR/state.json under the selected
cwd. State is private, checkpointed atomically and updated under OS file locks.
It contains wake bookkeeping, not copied task/assignment/report state. Status
reads do not create actor files. Runner exclusion is separate from short
transactions, so concurrent CLI commands remain possible. See docs/lab-flow.md.

Pi keeps /loop, /watch, /eyes and ace_eyes. Its projected extension invokes the
installed CLI, translates lifecycle/delivery and retains a read-only actor
binding. Existing session snapshots import once only when actor state is empty;
historical entries remain history. Core algorithms live in libexec/ace-watch,
not in the projected adapter. ACE_WATCH_EXECUTABLE is an explicit executable
selector for controlled integrations/tests; there is no source-checkout fallback.

ace-handbook sync --provider pi and the existing ace-lab installer still
project the adapter from this gem. The host must install the new pinned gem
closure, expose ace-watch and project the matching adapter before restarting
selected sessions. A source test or a published gem alone is not installed proof.

## Verification

Use ace-test ace-wake all. The Ruby CLI tests execute the actual executable
against controlled canonical-owner fixtures, concurrent commands, real file
changes and foreground timers. The JS suite retains domain/watch regression
coverage and checks the shared command core and optional adapter. The real Pi
SDK acceptance uses a scripted offline provider, explicitly configured through
the runner fixture environment. It is separate from live installed Lab evidence.

## HITL delivery to Pi managers

Set `eyes: true` only on a terminal route whose panel runs Pi with the
matching Wake extension, ace-watch CLI and manager relay. Leave it off
for other consumers. Roll out the receiving side before enabling the
sender. Keep the panel address and the HITL event path consistent
between sender and observer. Other adapters keep the original message.

For a non-secret report or question the terminal envelope binds the
canonical HITL key and semantic revision. Pi removes the envelope before
sending the message to the model. After consuming that exact text and
finishing the turn successfully, Pi returns a digest with its existing
delivery settlement. The actor owner compares this with the observer's
digest of the current identity and rendered text. It can match a row
already observed while busy or a later observation. Each target retains
up to 32 unmatched receipts for one hour. Unmatched, expired or missing
evidence permits a normal wake.

The matched revision stays pending for the owner. This delivery consumes
no Eyes wake allowance, grants no authority to acknowledge by reference
and does not accept a report. A changed revision or a new target can
still wake. Input delivered before a failed or aborted turn stays
eligible. This handles terminal-first delivery. It cannot retract a
model request already started by Eyes.
