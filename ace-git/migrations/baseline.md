---
id: ace-git.baseline
revision: 1
introduced_in: "0.34.0"
published_in: "0.34.1"
title: Recover an interrupted draft creation
---

If a wrapper retries PR creation after a timeout, consider `ace-git pr reconcile` with the original repository and branch selectors. For a known PR, `ace-git pr show --with-body` exposes the recorded description. A missing or ambiguous match leaves the outcome open and another creation could duplicate the draft.
