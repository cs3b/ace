---
id: 8zp.t.vce
status: in-progress
priority: high
created_at: "2026-12-26 20:53:46"
estimate: null
dependencies: []
tags: []
---

# Resume assignments with selective task context and evidence

[ACE #324](https://github.com/cs3b/ace/issues/324) stage 4, before review integration.

- [x] Give a returning driver a pinned, scoped, read-only view over existing assignment state. Identify task, current or next work, interrupted attempts, linked retries and recent evidence without expanding a task, running a command or writing new state.
- [x] Read a selected validated report without replaying the step. Fail closed on missing, inconsistent or out-of-scope evidence.
- [x] Route authorized tasks to the existing mapped preview and required inputs. Preserve explicit bundles, protected packets and inline decisions. Keep fork-only instructions out of sequential startup.
- [x] Exercise clean, interrupted, failed, retried and completed work, then rehearse on a copy of a real downstream assignment. Verify project changes, test receipts and remote outcomes at their source before reuse.
- [ ] Ship upgrade advice, review and release the ACE change, then verify the published update in PlayaGo.

No new persistence, external actions on resume, automatic dispatch, model selection or changes to review policy.
