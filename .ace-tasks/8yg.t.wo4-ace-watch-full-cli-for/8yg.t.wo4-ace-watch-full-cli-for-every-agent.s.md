---
id: 8yg.t.wo4
status: in-progress
priority: high
created_at: "2026-11-17 21:46:49"
estimate: TBD
dependencies: []
tags: [ace-watch, ace-wake, cli-first, captain-commission]
roles: [worker, reviewer, integrator]
bundle:
  presets: [project]
  files: [.ace-tasks/8yg.t.wo4-ace-watch-full-cli-for/docs/cli-core-design-input.md, .ace-tasks/8yg.t.wo4-ace-watch-full-cli-for/ux/usage.md, docs/lab-flow.md, ace-wake/README.md, ace-overseer/docs/usage.md]
  commands: []
worktree:
  branch: wo4-ace-watch-full-cli-for-every-agent-pi-adapter-release-and-installed-proof
  path: .ace-wt/ace-t.wo4
  created_at: "2026-11-17 22:01:08"
  updated_at: "2026-11-17 22:01:08"
  target_branch: main
---

# ace-watch: full CLI for every agent, Pi adapter, release and installed proof

## Authority and sequencing

Captain ordered this capability on 2026-11-17. Public CLI name is `ace-watch`.
This is one tool-minted flat capability slice (advisory size: large), covering
the complete manual/agent interface through reviewed release and installed proof.
Do not split it into independent core-only or adapter-only releases.

**Phase a is closed for implementation sequencing by the Captain (latest order).**
Host selected runtime 1a3d973b, completed native install/repeat and root/mo
readiness, restarted herdr-lab@lab.service (reported PID 861369), and resumed the
same Codex thread. This executor verified effective new paths/versions and the
unchanged authorization SHA. Installed observe succeeds with six healthy sources;
limit 1 correctly refuses 170 rows, limit 500 succeeds. No Pi/GLM was invoked.

Real Eyes delivery/model-usage/ACK/resume cannot be exercised from this Codex
because released 0.5.0 has no standalone CLI. This precise missing evidence is
an acceptance requirement HERE, not an indefinite implementation gate. imq keeps
its honest historical live-proof limitation; xnx keeps release handoff ownership.
The Captain explicitly authorizes implementation of this previously draft spec.
`8yg.t.cvy` remains a separate later followup.

## Behavioral specification

A human or ANY agent that can run a command can inspect and operate watches,
timers and Eyes without Pi, a model or paid inference. Pi slash commands and
tools are an optional adapter to the same operations, configuration and state.
The user can execute the concrete next action returned by observation from
the terminal; no essential operation is available only inside a Pi session.

Keep the existing `ace-wake` gem and its supported integration usable where
compatibility is needed. The public executable is `ace-watch`; do not rename
the published gem or republish altered bytes as 0.5.0. Compatibility needs must
be established by inspecting current consumers, not by inventing extra aliases.

## Interface contract

Global selection is explicit: `ace-watch --actor NAME ...` operates on that
actor in the selected project cwd, never a guessed newest session or another
worktree. The default actor is `self` for a manual invocation; integrations
must supply their stable actor identity and display it in status. All commands
support help; the executable supports version and structured JSON diagnostics.

- `status`: effective actor, paths, runner, subscriptions and source health.
- `run`: foreground timers/watches/observation; termination releases handles.
- `loop add NAME --interval SECONDS --message TEXT`, `loop list`, `loop remove NAME`.
- `watch add NAME --path PATH --message TEXT`, `watch list`, `watch remove NAME`.
- `eyes start --config PATH`: configure and observe once without a model call.
- `eyes observe`: one bounded reconciliation; unchanged state gives no event output.
- `eyes status [FILTER]`: bounded status, side-effect free, no transport sync or ACK.
- `eyes process-reports`: invoke the existing business owner; only exact completed
  acceptance/cleanup receipts acknowledge work. Failure stays actionable/pending.
- `eyes ack ID --revision REVISION`: exact explicit token from JSON status;
  stale ACK retains newer work; unknown/ambiguous ids fail without side effects.
- `eyes deadline NAME REVISION EPOCH_MS`, `eyes cancel NAME`.
- `eyes resume --quota-verified`: explicit recovery with readiness checks.
- `eyes retire`: stop observation while retaining unresolved work.
- Delivery readiness, suspension, settlement and exact confirmation operations
  used by adapters must also be exposed through the CLI and documented in help.

Definition changes alone do not silently spawn background workers. A competing
runner for the same actor is refused. Missing installed dependencies, invalid
configuration, stale ownership and operational failures produce nonzero exits
and useful next steps. CLI execution never evaluates observed text as shell code.
Use maintained `ace-hitl`/`ace-assign`/`ace-overseer` owners for their business effects.

## Ownership and correctness requirements

One authoritative wake-state owner is shared by CLI and adapters. No second
mutable snapshot in Pi, task/report mirror, journal, authority layer, queue
engine, daemon or new infrastructure. Preserve private permissions and update
the canonical owner map when the implementation changes its write location.

Concurrent CLI actions and active observation cannot overwrite each other's
ACKs or definitions. Removing a watch stops its active handle. Process death
releases runner exclusion. Restart preserves budgets, pending work and ACKs,
without replaying missed loop ticks or repeating accepted business effects.

Presentation, delivery and business acknowledgement are distinct. Terminal
status never authorizes model ACK of an unseen revision, and terminal delivery
never suppresses a still-required Pi notification. Uncertain delivery remains
uncertain until confirmed; no blind retries. Preserve idle/busy/queued,
compaction and session-replacement boundaries in the Pi adapter.

Unchanged state means zero automatic reports AND zero model invocations. One
semantic change yields one short readable delta; repeats stay silent; a genuinely
new failure and recovery are delivered. Bound text plus metadata, prioritize
decision-needed events, retain overflow and name failures with owner/next action.
Preserve mount fallback, registration races, secret redaction and explicit quota
recovery. No secret case body may enter output, task evidence or model payload.

## Success criteria

- [x] Phase-a deployment and available checks recorded; unavailable real CLI measurement carried into this task per Captain.
- [ ] Every operation is executable through installed `ace-watch` by a human,
  Codex or another agent without Pi or model credentials.
- [ ] The full command inventory and failure cases are tested through real CLI
  invocation; help/version, exit status, cwd/argv boundaries and JSON are accurate.
- [ ] CLI and Pi share canonical state and business-owner receipts; concurrent
  operations, exact ACK, retry, resume and delivery uncertainty remain correct.
- [ ] No-change/one-change/repeat/new-failure evidence includes report count,
  model invocation count and actual text+metadata bytes, with token estimates labelled.
- [ ] Existing gem consumers and required compatibility are verified; installer,
  extension projection and readiness readers use the installed release correctly.
- [ ] Existing deterministic coverage and real SDK coverage pass with their
  executed results recorded separately; missing runtime dependencies are not hidden.
- [ ] Required independent review and normal integration gates precede a fresh,
  immutable gem release. No agent is spawned under the present single-agent mandate;
  an independent verdict must be arranged within the Captain's allowed process.
- [ ] Host installs the new release, then terminal and adapter acceptance execute
  against installed binaries/gems. Publication alone does not close this task.

## Verification plan

Run no model for deterministic tests. Cover temporary-file create/modify/delete,
real foreground timer events, stop/restart, duplicate runner refusal, concurrent
ACK/observation, stale and ambiguous ids, source degradation/recovery, quota,
partial report cleanup and replay, mount fallback and redaction. Compare CLI/Pi
results on the same scenarios and verify that terminal presentation cannot
authorize a model ACK. An absent SDK is reported as missing evidence.

Installed acceptance records executable paths, gem versions/digests, actual
selected tests, exit results, model turns, event counts and payload bytes.
Host owns root install/restart; no whole-Lab restart or paid GLM invocation is
authorized by this task. New release publication requires its own current
operator/OTP path; never reuse the old OTP or re-publish the current five versions.

## Source and required context

The complete former proposal is preserved in
[design input](docs/cli-core-design-input.md); the verified preservation record
is [requirement transfer](docs/requirement-transfer.md). Its earlier CLI name and
no-compatibility recommendation are explicitly superseded by the Captain here.
Technical layout choices are planning inputs, not extra architecture mandates.
See [usage scenarios](ux/usage.md), `docs/vision.md`, `docs/lab-flow.md`,
`ace-wake/README.md`, `ace-overseer/docs/usage.md` and the same-session handoff
in the existing xnx task. No unresolved user-facing naming choice remains.

## Implementation progress — candidate for independent review

Shared CLI/runtime, Pi adapter and readiness-reader changes are implemented in
`/lab/ace/.ace-wt/ace-t.wo4`. Candidate versions: ace-wake 0.6.0 and ace-overseer
0.31.5; no candidate release prepared, published or operationally installed. See
[executed evidence](implementation-evidence.md) for scoped green checks, exact
source/offline-SDK measurements and wider-suite limitations. Independent review,
merge and phase-c installed acceptance remain open; status stays in-progress.
