---
id: 8yf.t.xnx
status: in-progress
priority: high
created_at: "2026-11-16 22:26:36"
estimate: 
dependencies: []
tags: [ace-assign, bug, managed-recovery, process-defect]
roles: [worker, reviewer, integrator]
worktree:
  branch: xnx-ace-assign-recoveryeligible-normal-pending-steps-downstream-of-a-linked-retry-wrongly-defeat-recovery-eligibility-queuestate-modelsqueuestaterb175
  path: .ace-wt/ace-t.xnx
  created_at: "2026-11-16 22:27:23"
  updated_at: "2026-11-16 22:27:23"
  target_branch: main
---

# ace-assign recovery_eligible?: normal pending steps downstream of a linked retry wrongly defeat recovery eligibility (QueueState models/queue_state.rb:175)

## Defect (host-verified live, 2026-11-16)

`ace-assign 0.73.4` `QueueState#recovery_eligible?` (lib/ace/assign/models/queue_state.rb
lines 175–182) requires `pending.count == pending_linked_retries.count` — i.e. EVERY pending
step must be a linked retry. Real workflow shape violates this: a leg with a failed step,
its linked retry pending, AND a legitimate downstream normal pending step (e.g. reviewer
leg: 010 failed, 011 done, 012/013 pending linked retries of 010, 020 publish-approval
pending normal) yields 3 != 2 → ineligible → `recovery_eligible_snapshot?` false in
ace-overseer `coworker_launcher.rb` → managed recovery refuses an honestly-failed leg that
has a valid retry. Verified live on assignment 8yfgs61 (fg3 commission): status JSON
`failed / recovery:false / no active`, handoff/work-on refuse.

## Required outcome (smallest correction)

`recovery_eligible?` returns true when:
1. at least one failed step exists, no active steps (unchanged), and
2. at least one pending linked retry exists, and
3. every pending NON-retry step sorts strictly AFTER the FIRST pending linked retry in
   step-sequence order (those are downstream steps legitimately gated behind the retried
   work — they do not defeat recovery).

Still false when any pending non-retry step precedes the first pending linked retry (that
shape means the queue is not simply "failed step retried, downstream waiting").

## Regressions + boundaries

- Regression tests: (a) failed + retry + downstream normal pending → eligible; (b) normal
  pending BEFORE the retry point → ineligible; (c) no linked retries → ineligible;
  (d) failed empty or active steps present → ineligible (existing behavior).
- Preserve failed history; NEVER remove/mark-done approval gates to make the gate pass.
- Downstream steps (e.g. publish-approval) keep their gate semantics; recovery only
  unblocks the LAUNCH of the retry session.
- Package ace-assign only; version bump belongs to the release train, not this commission.
- Normal worker → independent reviewer (author≠reviewer) → integrator gates; ace-review
  executed sessions with real ids; formal exact-head approval; then release train pickup.
