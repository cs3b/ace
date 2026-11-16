---
id: 8yf.t.imq
status: in-progress
priority: high
created_at: "2026-11-16 12:25:16"
estimate: 
dependencies: []
tags: [ace-eyes, ace-overseer, process-defect, context-budget, captain-commission]
roles: [worker, reviewer, integrator]
worktree:
  branch: imq-ace-eyes-wake-process-reports-output-delta-digest-instead-of-full-pending-map-json-dump-context-burn-on-coordinator-sessions
  path: .ace-wt/ace-t.imq
  created_at: "2026-11-16 22:07:11"
  updated_at: "2026-11-16 22:07:11"
  target_branch: main
---

# ace-eyes wake + process-reports output: delta digest instead of full pending-map JSON dump (context burn on coordinator sessions)

## Captain commission (2026-11-16, SUPERSEDES record-only designation — executable work)

Implementation belongs to Lab workers, independent reviewer and integrator — never
host-side package edits. Root operations stay with the host. Roles worker → reviewer →
integrator, normal PR/approval/integration/release path, deployed Lab validation.

### Problem

`ace_eyes` returns full pending/deadline maps via `JSON.stringify(details)` for ordinary
actions; wakes include internal keys/revisions. Users and agents need meaningful concise
text, not bookkeeping.

### Required behavior

- Unchanged observation: no notification/model wake. Explicit unchanged poll: one sentence
  "No changes".
- Changed state: only the semantic delta, with readable task name, result and necessary
  next action. Ignore timestamp/counter churn. Repeated unchanged observations must not
  repeat the delta.
- Explicit full status: compact current overview of working/blocked/decision-needed items
  and observation health, grouped when large. Default at most 10 lines / ~2KB; single
  change normally 1–3 lines. Indicate omitted count and allow targeted details; never
  silently hide critical blockers/observation failures.
- An action returns only its outcome. Ack/process-reports must not dump the full pending
  map. Operational failure clearly distinguished from quiet success.
- Plain readable text by default across wake, ace_eyes status/action outputs, /eyes,
  process-reports and any tool metadata reaching the model. No full JSON hidden in another
  model-visible field. JSON remains only in explicit diagnostics or required machine
  interfaces.
- Keep internal event keys/hashes/revisions internal. At most one short task reference
  when needed for an actual next action. Resolve exact event acknowledgements inside the
  tool; preserve revision correctness, report acceptance and failure/retry semantics. Do
  not mark handled merely because a notification was displayed; unresolved events remain
  available in compact status. Ambiguous targets must not acknowledge the wrong event.
- Preserve resume/delivery/source-health correctness without duplicate effects. No new
  observation framework, daemon or storage redesign.

### Examples

- "Login fix: review finished; 2 findings need correction."
- "Lab: 2 working, 1 awaiting review. Decision needed: publication scope. Observation
  healthy."

### Acceptance

Actual Lab idle, one semantic change + repeats, large backlog/full status, ack and
process-reports runs, failed source, resume and normal worker-reviewer progression. Show
short before/after real outputs and model-visible byte/token measurements (labeled
estimates; raw session log MB is not provider context usage). Avoid superficial UI-only
truncation; the payload itself must be bounded.

### Delivery

Source implementation, independent review (author≠reviewer), normal integration/release
path, deployed Lab validation. Request host deployment/root help when needed; no
installed-runtime hot patches. Record concise result to main and Captain through native
HITL. Original record-only designation retained as history above this line's subject
matter only; superseded by this commission.
