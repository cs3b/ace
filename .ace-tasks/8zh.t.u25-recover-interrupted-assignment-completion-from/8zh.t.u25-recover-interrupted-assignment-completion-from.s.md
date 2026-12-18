---
id: 8zh.t.u25
status: in-progress
priority: medium
created_at: "2026-12-18 20:02:24"
estimate:
dependencies: []
tags: [ace-assign, recovery]
---

# Recover interrupted assignment completion from existing step reports

## Outcome

After interrupted completion, an operator can reconcile the recorded effect, then finish the same assignment and step twice without overwriting evidence, rerunning the action or advancing other work. Keep reports and steps as the only completion records.

## Scope and proof

- [x] Prepare both files before publishing the report and then the done step. Interrupt on both sides of each write.
- [x] Diagnose absent, unreadable and mismatched evidence in live and captured reads. Keep incomplete evidence visible without dispatching a worker.
- [x] Match the original attempt, guard live workers, reconcile only eligible ancestors, and distinguish unresolved failures from successful linked retries. Keep failed attempts.
- [ ] Exercise the installed CLI in an isolated consumer, including an interruption and two restarts. Record versions and results.

Changing external services, publishing gems, merging and adding a recovery journal are excluded.
