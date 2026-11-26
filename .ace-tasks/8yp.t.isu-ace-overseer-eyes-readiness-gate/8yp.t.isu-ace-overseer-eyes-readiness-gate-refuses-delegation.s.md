---
id: 8yp.t.isu
status: in-progress
priority: critical
created_at: "2026-11-26 12:32:03"
estimate: TBD
dependencies: []
tags: [ace-overseer, ace-wake, defect, delegation-blocker]
roles: [worker, reviewer, integrator]
worktree:
  branch: isu-ace-overseer-eyes-readiness-gate-refuses-delegation-during-an-active-pi-turn-with-binding-only-ace-wake-060-sessions
  path: .ace-wt/ace-t.isu
  created_at: "2026-11-26 13:38:30"
  updated_at: "2026-11-26 13:38:30"
  target_branch: main
---

# ace-overseer: eyes readiness gate refuses delegation during an active Pi turn with binding-only (ace-wake 0.6.0) sessions

## Found (executed, 2026-11-26, runtime 12baedeb: ace-overseer 0.31.5 + ace-wake 0.6.0)

Commissioned to dispatch three work items (`ace-overseer work-on --task … --manager …
--runtime herdr`), the ACE project overseer (Pi session 01a20daa-…, pane w2:p1) armed
the coordinator's eyes successfully (`ace_eyes start` → "eyes observing · sources: 6 ok",
actor state `pi-01a20daa-…` enabled, runner live, fresh evidence) and was still
refused: `delegation requires the coordinator's active eyes` (three attempts).

Root cause, proven with the installed reader code (`Ace::Overseer::Molecules::
EyesEvidence.ready?` and `EyesSessionEvidence#core_branch`, `/tmp` diagnostic that
calls the installed classes on the live session file):

1. `core_branch` synthesizes exactly one `ace-wake-eyes` ENTRY from the wake owner's
   checkpoint and appends it at the END of the branch (binding-only adapters persist
   no ENTRY rows; correct by design — "never keep a second mutable session snapshot").
2. The fg3 recovery rule (PR #90) in `EyesEvidence.ready?` scans the branch after the
   reference prompt: every user message resets `complete = false`, an assistant
   `stop` sets it, and readiness returns true only at an ENTRY row reached with
   `complete == true`. With legacy adapters, observation rows were appended after
   completed turns, so the rule passed mid-turn; with the single synthesized ENTRY
   at the end the rule degenerates to "the last branch message must be an
   assistant `stop`" — impossible while the overseer is executing the very tool
   call that runs `work-on`/`process-reports` (the last messages are the current
   commission's user message and the in-progress assistant `toolUse` message).
3. Executed proof: against the live session, every other condition passes —
   binding identity equals the live process, runner live, sources healthy, fresh
   snapshot, expected config (scope all / recipient overseer) — and the scan ends
   with `complete=false` at the synthesized ENTRY (`user at 474 -> complete=false`,
   `ENTRY … complete=false healthy=true`). Appending a hypothetical completed
   assistant turn makes the same reader return `true` (`EyesEvidence.ready? =>
   true`). The installed test `eyes_session_evidence_test.rb` only covers the
   fixture `[binding, user, assistant stop] + snapshot`; no case has a later user
   message followed by in-progress tool use, which is the real `work-on` moment.
4. Consequence on the deployed runtime: `ace-overseer work-on` and
   `process-reports` continuation (both call `CoworkerLauncher#check_eyes!`) are
   unpassable from any Pi overseer session using the installed 0.6.0 adapter,
   regardless of eyes health. A session evaluated while idle would additionally need
   the `FIRST_TURN_PROMPT` in its branch (standard start), which manual panes lack.

The 2026-11-24 installed acceptance (8yg.t.wo4) probed the reader against an idle
acceptance session and therefore did not exercise this path.

## Required behaviour

Readiness for a binding-only session must be provable during an active turn: the
current healthy, fresh snapshot bound to the live process and a known binding
proves observation even though the latest turn has not completed, as long as the
session shows at least one completed assistant turn after the binding
(initialization proven) and no assistant error. "Fresh" means the existing
window only (observedAt within cadence + timeoutMs of now); it must NOT require
an observation after the latest user message.
Keep the fg3 guarantee: a session whose only turn is still incomplete, a dead
runner, degraded sources, stale evidence, foreign binding or assistant `error`
still fails closed.

## Scope

- `ace-overseer/lib/ace/overseer/molecules/eyes_evidence.rb` (and, if needed,
  `eyes_session_evidence.rb#core_branch`): adjust the completion rule for the
  synthesized binding-only ENTRY as described; keep the legacy ENTRY path intact.
- Tests in `ace-overseer/test/fast/molecules/eyes_session_evidence_test.rb` and
  `eyes_evidence` tests: (a) binding-only branch with binding, first prompt,
  completed turn, later user message, assistant `toolUse` in progress → ready,
  including when the snapshot's observedAt PRECEDES the latest user message by
  less than cadence + timeoutMs (a user turn arriving just after a scheduled
  observation; `ace_eyes status` and `work-on` never acquire a fresh observation);
  (a2) the same branch with a snapshot older than cadence + timeoutMs → not ready;
  (b) binding-only branch whose first and only turn is in progress → not ready;
  (c) assistant `error` in the latest turn → not ready; (d) stale/degraded
  snapshot during an active turn → not ready; (e) legacy rows unchanged.
- Executed installed acceptance after release: an armed Pi overseer dispatches a
  commission with `work-on` from inside its turn (the exact scenario above).
- Patch release ace-overseer (0.31.6) through the normal review/integration path;
  host installs and restarts the coordinators.

## Delivery note

Delegation itself is blocked by this defect on the deployed runtime, so the
executor for this fix cannot be dispatched through `ace-overseer work-on`; the
route (direct commission by the Captain/host with the env-file session boundary,
or a temporary exception) is a Captain decision recorded in HITL. Reproduction
scripts: `repro/readiness-gate-diag.rb` in this task folder (run with
`ACE_RELEASE=/opt/ace/releases/<sha> /usr/bin/ruby … <session.jsonl> <pi pid> /lab/ace [fake]`).

## Acceptance note (Captain/host, 2026-11-26 13:46 UTC)

The ordinary managed path must pass on a new user turn that arrives just after a
scheduled observation: the packaged workflows call `ace_eyes status`, and status
does not acquire a fresh observation, so a rule that requires observation after
the user turn would create a second timing-dependent delegation refusal. The
overseer owns this behaviour and the review evidence; closure means the normal
workflow passes without a host-timed retry.

## Success criteria

- [x] Reproduced on 0.31.5 source with a unit test before the fix (active-turn
      binding-only branch refused).
      — worker 8ypkha, 2026-11-26: 2 failures on the pristine lib through the real
      reader (`verification-8ypkha.md` §1).
- [x] Fix proves readiness mid-turn under the stated conditions; fail-closed cases
      (b)–(e) remain; legacy path unchanged; package suite green via `ace-test`.
      — worker 8ypkha at `ca68496d2`: (a)/(a2)/(b)–(e) pinned by 12 added tests; Eyes
      files 40/40 green on the installed runtime and the dev bundle. The rest of the
      package suite is baseline-identical against origin/main 12baedeb (matched
      pre-existing failures listed in `verification-8ypkha.md` §2–§3; host ruling:
      matched baseline evidence, not full green). Awaiting the independent reviewer.
- [ ] Independent reviewer receipt; non-draft PR; integrator receipt; release and
      host install; live `work-on` dispatch succeeds from an armed Pi overseer.
      — worker leg complete; the non-draft PR is published from the head carrying
      this record (number, URL and exact head SHA in the completion receipt);
      reviewer, integrator, release, host install and installed acceptance pending.

## Recovery authorization (Captain goal 8xd.t.w9b.7, 2026-11-26 — host relay)

The Captain confirmed the defect and authorized a **bounded recovery**: because
`ace-overseer work-on` is unusable on the deployed runtime, the existing
commissioned ACE role panes in herdr session `lab-fresh` (workspace `ace`) are
commissioned **directly by Herdr brief** for this defect-recovery train only —
worker (author), independent reviewer (tests and formal approval of the exact
head), integrator (merge) — preserving every acceptance and role gate (tests,
3/2/10 review rounds, non-author formal approval, integrator gate). No new
driver, launcher or credential path; the readiness gate itself is not modified
or bypassed. Work happens in product source against canonical Forgejo main
(`origin/main 12baedeb`) in the isolated task worktree
`/lab/ace/.ace-wt/ace-t.isu` (branch `isu-ace-overseer-eyes-readiness-gate-…`).

After the merge: normal publishing of the corrected ace-overseer gem (version
bump, changelog, build, publish) with a fresh RubyGems OTP requested privately
through the supported HITL route only when ready; the host deploys the published
release. Closure of the goal: published + host-installed fix, live `work-on`
accepted from inside a real managed Pi turn, then the original #408/#399/#381
commissions (8yp.t.ily/ilz/im0) resume through standard delegation.

Reporting: native HITL on the captain route, same thread as `8ypitw`
(tags `three-github-issues`, `delegation-blocker`), after each role outcome with
task, actual actor/pane, exact head and current gate.
