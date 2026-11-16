---
id: 8yf.t.3ew
status: in-progress
priority: high
created_at: "2026-11-16 02:40"
estimate: 1d
dependencies: []
tags: [ace-overseer, ace-assign, ace-coworker, process-defect, managed-recovery]
roles: [worker, reviewer, integrator]
worktree:
  branch: 3ew-ace-overseer-no-managed-re-entry-for-an-honestly-failed-delegation-leg-with-resolved-blocker-dependency-ready-deadlock-blocks-role-sequences-and-sessionenvironment-seeding
  path: .ace-wt/ace-t.3ew
  created_at: "2026-11-16 02:20:25"
  updated_at: "2026-11-16 02:20:25"
  target_branch: main
---

# ace-overseer: no managed re-entry for an honestly-failed delegation leg with resolved blocker — dependency-ready deadlock blocks role sequences and SessionEnvironment seeding

## STATUS: COMMISSIONED (host confirmed diagnosis 2026-11-16; preliminary hold lifted)

Host-executed re-entry diagnosis confirmed the bounded gap with published-source
proof and executed fixtures. Evidence (USE AS EVIDENCE, not a host patch):
`/usr/local/share/diagnostics/20261116-reentry/review-report.md`
(= `/usr/local/share/lab/diagnostics/20261116-reentry/review-report.md`,
secret-scanned, exact published source + hashes + executed fixtures).

## Confected gap — TWO regression states (both require regression tests)

1. **Completed-aggregate skip.** `ace-assign` QueueState (queue_state.rb:57-58,
   75-76, 121-127) regards every done/failed step as terminal and returns
   `completed` before checking failed when no pending retry remains; with 4
   done + 3 failed the worker leg summarizes completed →
   `WorkOnOrchestrator` (work_on_orchestrator.rb:170-177) skips the worker and
   selects the verifier, whose dependency check hits the still-pending leg
   (`8yf.t.1ax.0: predecessor not integrated yet (status: pending)` —
   dependency_readiness.rb:13,35-43 accepts ONLY done).
2. **Retry-refusal.** `ace-assign retry` (retry_cmd.rb:13-22 →
   assignment_executor.rb:408-455) correctly creates a pending linked retry
   while preserving the original failed step — QueueState then returns
   `failed` — but WorkOnOrchestrator 170-177 accepts only
   paused/empty/running assignments, so retry alone refuses the worker:
   "next leg worker (assignment 8yf1bc) state failed - not startable;
   investigate or resume, never start a second executor".

Guard protection is VALID and must be preserved (no fabricated done, no
relabeled failed originals, no removed manager dependencies/bindings, no
duplicate executors, no repeated external effects, no lower-level bypass, no
host selector).

## Required outcome

A managed recovery/re-entry path so an honestly-failed delegation leg whose
blocker is resolved can re-enter through the normal lifecycle with:
- preserved failed-step history and SAME original manager/assignment
  relationship (binding intact; manager dependencies untouched);
- full SessionEnvironment seeding on the recovery/replacement launch (trusted
  provider source /etc/lab/ace-lab/pi-auth.json; no credential handling
  changes);
- explicit recovery selection (not implicit aggregate reinterpretation):
  e.g. leg recognizes unsuccessful-terminal assignments with a pending linked
  retry as recovery-eligible, routed through the launcher's
  recovery/replacement mode;
- regressions for BOTH states above (completed-aggregate skip AND
  retry-refusal) plus: no duplicate executor, no repeated external effects,
  linked-retry semantics preserved, failed history preserved.

Design decisions within these constraints belong to the worker; the host
review-report's source map (queue_state.rb, retry_cmd.rb,
assignment_executor.rb, work_on_orchestrator.rb 170-177, handoff_readiness.rb,
manager_binding.rb 120-128, dependency_readiness.rb,
resume_orchestrator.rb 71-75, assignment_snapshot.rb 36-49) is the authoritative
surface map. Source hashes are recorded in the review-report.

## Constraints

- Normal product workflow: reproduction + regression tests + independent
  review/PR gates; ACE_TOOLCHAIN=installed for supervision; development/test
  dependency contract is the project's own.
- No host selector, no lower-level bypass, no faked predecessor states, no
  new credential sources.
- Live commission 8yf.t.1al stays untouched: its failed .030 stays recorded;
  once the reviewed fix is installed by the host, its re-entry happens through
  the FIXED managed path (not by hand).

## Acceptance

Both regression states reproduced in tests and green after the fix; failed
history and manager binding preserved in the tests; recovery launch carries
SessionEnvironment seeding (asserted); no duplicate executor/no repeated
external effects asserted; executed test suite per project contract; PR with
independent review verdict + formal approval; integrator merge gate.
