---
id: ace-assign.resume-evidence
revision: 1
after: [ace-assign.selective-context]
introduced_in: "0.75.0"
published_in: "0.75.0"
title: Resume from a pinned assignment and inspect reports on demand
---

Check any local override of wfi://assign/drive. Preserve local ownership, project-base, access and review rules. Keep protected workers inside their approved packet.

- Pin the original ID including any @scope. Start with `ace-assign status --mode resume --assignment TARGET`. Load wfi://assign/drive-forks for scoped or parallel work.
- Read only the evidence needed with `ace-assign step NUMBER --report --assignment TARGET`. Verify decisions against the current task, checkout, test results and remote PR before reuse. Stop on uncertain effects or ownership.
- For authorized task work, preview mapped requirements and load missing inputs. Keep explicit bundles and mandatory exceptions.

Rehearse on a copy of a completed assignment. Confirm the summary omits report bodies, one selected report is readable and the queue stays unchanged. No conversion of previous assignments is needed.
