# CLI-core design input transferred to task 8yg.t.wo4

This is task-local design input, not an ADR or an accepted implementation.
Source: the author's former docs/decisions/ADR-035-cli-first-wake-core.md.
Source SHA256: `cad190a58e0ac7cea7869913681b1f84f267068cb9fecde9cc24ff0bc3a3b686`.

Captain's 2026-11-17 order overrides this imported proposal:
- Public executable: **ace-watch**, not the proposal's ace-wake CLI spelling.
- Full functionality for every agent and human; Pi is an optional adapter.
- Retain compatibility of the existing ace-wake gem where needed. The proposal's
  no-compatibility/no-legacy-import recommendation is not binding against that order.
- Complete a (host installation/restart and economical-Eyes measurement) before
  implementing b. Then review, publish fresh versions and prove installed behavior (c).
- Concrete file layouts and subprocess architecture below are design inputs to
  validate during planning, not a mandate to add infrastructure or another state cache.
- Existing state-owner, privilege, secret-handling and single-executor boundaries apply.

The original context, requirements, command inventory, ownership/delivery rules,
verification matrix and implementation considerations are preserved below.
The authoritative current behavioral contract and ace-watch commands are in the
sibling task spec and ux/usage.md. Historical command spelling below is source evidence.

## Context

The ACE vision already requires CLI-first, harness-independent tools with the
same configuration, operations and results for people and agents. ace-wake
0.5.0 instead ships only Pi extension assets and declares no executables.

The existing `Eyes`, `WakeRegistry`, subscription ports and digest functions
provide reusable logic. However, `index.js` and `eyes-runtime.js` combine
command handling, scheduling, lifecycle management, business-owner invocation,
Pi message delivery, and persistence in Pi custom session entries. A person
cannot independently operate the same observer from a terminal. Adding a CLI
that only reads debug output would leave that architectural defect in place.

The redesign must preserve economical observation, exact revision handling,
report-owner idempotence, mount-aware watch reconciliation, private state and
the single-owner rule in [lab-flow.md](../../../docs/lab-flow.md). It must work with no
Pi process, no model and no model credentials. Pi integration remains an
optional adapter.

## Decision

### Public CLI is the operational contract

The ace-wake gem will install `ace-wake`. Every operation exposed to Pi must
also be available through that executable; adapter-only operational commands
are not allowed. The executable provides `--help`, `--version`, readable
bounded output, structured `--json` output and meaningful nonzero exit codes.
The executable name follows the gem name; there is no separate alias tree.

The command groups cover the complete existing functionality:

| Command | Contract |
|---|---|
| `ace-wake status` | Show selected actor, project, state path, active runner, subscriptions, observation health and pending work. |
| `ace-wake run` | Run the selected actor's configured timers, file watches and observation in the foreground. Stop on interruption and release handles and runner ownership. |
| `ace-wake loop add/list/remove` | The same timer-definition operations as `/loop`; adding a definition alone does not silently launch a background process. |
| `ace-wake watch add/list/remove` | The same file-watch operations as `/watch`, including validation, delta bounds, redaction and mount fallback. |
| `ace-wake eyes start --config PATH` | Validate and configure observation for the selected actor. Observe once immediately; continued observation requires an attached or foreground runner. |
| `ace-wake eyes observe` | Perform one bounded observation, reconcile semantic revisions and print its new delta. An unchanged observation produces no event output and never invokes a model. |
| `ace-wake eyes status [FILTER]` | Read the existing bounded status and pending-event view without observing, synchronizing transports, acknowledging anything or starting a runner. |
| `ace-wake eyes process-reports` | Invoke the existing report owner and acknowledge only successful exact-revision receipts whose acceptance and cleanup are complete. |
| `ace-wake eyes ack ID --revision REVISION` | Acknowledge exactly the operator-selected revision; refuse unknown and ambiguous ids and retain any newer revision. |
| `ace-wake eyes deadline NAME REVISION EPOCH_MS` | Register the same explicit operation deadline as the existing Eyes interface. |
| `ace-wake eyes cancel NAME` | Cancel the existing named deadline. |
| `ace-wake eyes resume --quota-verified` | Explicit owner recovery through the existing readiness checks; preserve pending work and accepted acknowledgements. |
| `ace-wake eyes retire` | Stop this actor's observation while preserving unresolved work for its owner. |

`eyes status --json` exposes the exact revision token needed by CLI ACK. The
token is opaque: callers do not calculate it or select a newer revision by
guessing. Readable output stays compact; structured operator diagnostics can
carry identifiers that do not belong in model-visible digests. A stale ACK
must never discard a revision that the caller did not select.

The CLI does not execute arbitrary commands embedded in observed text.
`process-reports` delegates to the maintained `ace-overseer process-reports`
owner with explicit owner, scope and cwd. Questions remain actions at
`ace-hitl`; assignment retries remain actions at `ace-assign`. Eyes reports
those actions without reimplementing their business effects.

### One core, two adapters

```mermaid
flowchart TD
    terminal[Human or agent terminal] --> cli[ace-wake CLI]
    pi[Pi slash commands and tools] --> adapter[Pi adapter]
    adapter --> cli
    cli --> core[Wake application core]
    core --> sources[Existing observation and business owners]
    core --> store[One authoritative actor state]
    core --> runner[Foreground runner]
    runner --> output[Terminal event output or attached Pi delivery]
```

The application core owns configuration validation, operation dispatch,
semantic reconciliation, observation and wake budgets, pending revisions,
acknowledgements, deadlines, breaker recovery, subscription definitions and
bounded result rendering. Move the existing JavaScript domain modules out of
the projected Pi extension into the gem's runtime payload rather than
rewriting those algorithms in Ruby.

The Ruby CLI follows the repository's dry-cli conventions and owns process
invocation and file-lock lifetimes. It delegates to the packaged Node core by
argv arrays with explicit cwd and environment, using the command execution
contract in ADR-031. Required Node availability is a readiness check; missing
Node is an error rather than a silent disabled feature. No additional npm
framework, daemon, service manager or alternate implementation is required.

The Pi adapter invokes the installed CLI contract. It translates Pi lifecycle
events into delivery readiness, suspension, settlement and explicit delivery
confirmation. It handles Pi UI notifications and model messages only. It
does not persist its own observation state or duplicate core command policy.
These lifecycle operations must themselves be reachable through the CLI so
their behavior can be exercised from the terminal and in acceptance tests.

The foreground runner may be a managed child of Pi, attached through bounded
standard I/O. Attached mode exits when the parent channel closes; a terminal
runner exits on its normal termination signals. Neither mode daemonizes or
uses a message listener, socket service, cron or a persisted command queue.
Structured channel output is a transport, not another state owner.

### Authoritative actor state is independent of Pi

The selected project cwd and explicit actor identity determine the state path:
`<cwd>/.ace-local/wake/<actor>/state.json`. Validate actor names before path
construction. There is no project search, newest-session selection, implicit
switch to another worktree or separate actor registry. Commands print their
effective actor and state path in status. The same selection is supplied to
the adapter by its launcher and remains fixed for that process.

This file becomes the sole write location for the wake state currently
persisted in Pi custom entries. It contains wake-owned state only: definitions,
observation budgets, pending revisions, ACKs, deadlines, breakers and delivery
bookkeeping. It does not mirror tasks, reports, assignment plans, report
receipts or private message bodies. Source information is reconciled from its
existing owners on demand, as it is today.

All commands and the runner use the same owner implementation. Mutations
acquire an OS-backed transaction lock, reload current state, apply the
operation and atomically replace the file with private permissions. Preserve
checkpoints such as observation-attempt budget consumption before the
corresponding external operation. A long-running process cannot overwrite a
newer CLI ACK or definition change from an old in-memory snapshot.

Runner exclusion is separate from the short state transaction: one actor may
have one active scheduler, while concurrent CLI status, ACK and configuration
operations remain possible. A second scheduler is refused with the current
owner identified. Use OS file locks, consistent with existing ACE owner
implementations, so process death releases exclusion. Do not invent stale-PID
lock reclamation, leases, authority services or a topology registry.

Before each scheduled operation, the runner reconciles current owner state.
Removing a watch or loop through CLI stops its handle without restarting Pi.
An ACK racing observation cannot erase the newer observed revision. An active
runner preserves its transient delivery context while accepting committed
state changes; reloading state is not a claim that delivery was confirmed.

Pi session entries may identify the actor and record adapter readiness, but
must not retain a second mutable snapshot. No legacy snapshot import or
fallback to Pi session state is introduced (ADR-024). Cutover is explicit:
old active sessions retain their current runtime until the host switches the
selected actor; do not run old and new observers together for that actor.

Keep `.ace-local/overseer/eyes.json` as the overseer's configuration owner.
`ace-overseer start` passes that configuration and the actor selection to the
adapter. Runtime observation state belongs to ace-wake, not to a second
overseer state file. Update the canonical owner map in `docs/lab-flow.md`
together with implementation, before claiming the new layout is operational.

### Reading, delivery and acknowledgement remain distinct

Reading status is side-effect free. Observation reconciles revisions but
does not accept reports or acknowledge business work. Writing an event to
stdout or submitting a Pi message is delivery, not business acceptance.

Delivery bookkeeping records the exact revisions and delivery target. A
terminal observation must not suppress an outstanding notification intended
for Pi. Conversely, attaching Pi must not replay revisions already explicitly
acknowledged through CLI. Output transport confirmation and business ACK have
different operations and must not share a boolean success flag.

Pi still defers Eyes delivery while the current turn can handle its own
changes, serializes the idle-to-running transition and preserves uncertain
delivery rather than retrying blindly. Model ACK remains limited to the
revision actually presented to that model session. Terminal ACK uses the
explicit revision token; running terminal status does not authorize a model
to acknowledge a revision it has not seen.

Healthy, unchanged observations generate neither event output nor model
requests. Source failure and recovery are semantic revisions. Identical
repeated failures stay quiet; a distinct failure is delivered. Successful
report processing acknowledges only the receipt's exact completed revision;
errors and incomplete cleanup remain pending for normal retry. Resume checks
readiness and preserves the existing uncertainty and quota rules.

### Packaging and readiness are part of the feature

Include the executable and Node core in `ace-wake.gemspec`. The gem cannot
remain described or packaged as an asset-only Pi extension. The Pi projection
contains only the adapter and obtains behavior from the installed runtime.
The adapter checks that its protocol and the executable belong to a compatible
release before accepting commands; there is no checkout fallback.

Update the installer and readiness consumers in the same change. In
particular, `EyesSessionEvidence`, `EyesEvidence` and `EyesReadiness` must bind
the current Pi session to the selected actor and live runner and read the
canonical wake-owned observation evidence. Old healthy session snapshots,
mere child process existence and a previous runner's PID do not prove current
observation health. Preserve the PR90 initialization/recovery behavior.

Installed proof requires executing the installed `ace-wake` and its installed
dependencies. Publishing a gem or finding source wrappers in the project is
not proof of installation. Installing `ace-test-runner-e2e` for the separate
RubyGems propagation proof remains a host runtime action.

## Implementation and Verification

Deliver one coherent source change covering these steps; intermediate tests
do not justify a partial release:

1. Extract the existing domain and source-owner operations into the packaged
   core. Separate Pi lifecycle translation from command handling and expose
   the complete command inventory above, including delivery lifecycle
   operations, through the same application entrypoint.
2. Implement wake-owned actor state, atomic transactions and scheduler
   exclusion. Test concurrent ACK/observe, definition removal during running
   observation, process death, private permissions and checkpoint recovery.
3. Install `exe/ace-wake` and wire the standard Ruby CLI to the packaged core.
   Exercise real command parsing, argument boundaries, exit status, compact
   text and structured results. Run without Pi, model keys or model calls.
4. Replace Pi-specific core persistence and command policy with the adapter.
   Update the readiness readers, owner map, installer projection, package
   documentation and workflows in that same change. Remove obsolete paths.
5. Run the same behavioral scenarios through CLI and Pi and compare canonical
   revisions, pending state, exact ACK and business-owner receipts. Verify
   adapter delivery separately from core correctness.
6. Execute installed-runtime acceptance after host installation. Keep source
   tests, real Pi SDK tests and actual installed Lab delivery as separate
   evidence categories. Do not start the whole Lab to prove a local command.

The verification matrix must include:

- A terminal-only run covering every command group, including real timer and
  temporary-file events, interruption and resume.
- Healthy no-change observation, one change/one delta, repeat silence, new
  failure, repeated identical failure and recovery.
- Stale, unseen and ambiguous ACKs; simultaneous terminal and Pi operations;
  terminal presentation never authorizing model acknowledgement.
- Exact completed-report ACK, partial cleanup, failed processing, retry,
  restart and receipt replay with no duplicate business effects.
- Wake/observation limits, breaker verification, uncertain delivery,
  compaction, session replacement and queued-message transitions.
- Mount fallback, watch-registration races and existing secret redaction.
- A competing runner refused; orphaned attached runner exit; fresh process
  preserving durable ACKs and pending work without replaying missed loop ticks.
- Gem packaging and installation exposing `ace-wake --help` and all required
  core files, with no reference to checkout `bin/` or projected core copies.

Use `ace-test` and `ace-test-suite` for source verification as required by the
repository. Commands must report their actual selected tests and effective
toolchain. The installed toolchain remains selected for operational work;
missing dependencies are reported rather than silently resolved from source.

## Consequences

People can inspect and operate the same functionality that the agent uses.
Pi can be absent, stopped or replaced without making the package inoperable.
Debugging and acceptance no longer require paying for a model turn.

This is a core and persistence refactor affecting ace-wake, overseer readiness
and deployment projection. A thin debug wrapper cannot satisfy it. Existing
0.5.0 artifacts stay immutable; implementation, review, a subsequent version,
host deployment and real acceptance are still required before this design
can be described as shipped.

## References

- [ACE vision](../../../docs/vision.md)
- [Lab state owners](../../../docs/lab-flow.md)
- [ADR-023: CLI framework](../../../docs/decisions/ADR-023-dry-cli-framework.md)
- [ADR-024: No backward compatibility](../../../docs/decisions/ADR-024-no-backward-compatibility-pre-1.0.md)
- [ADR-031: CLI execution contract](../../../docs/decisions/ADR-031-cli-argument-and-execution-contract.md)
- [ADR-034: State ownership](../../../docs/decisions/ADR-034-file-based-lab-state-ownership.md)
