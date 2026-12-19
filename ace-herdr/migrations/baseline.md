---
id: ace-herdr.baseline
revision: 1
introduced_in: "0.11.3"
published_in: "0.11.4"
title: Distinguish agent readiness from task progress
---

For projects that launch agents in Herdr panes, a ready pane may still be waiting for its first prompt. Consider tracking the response to that prompt separately from pane creation. Retain the selected native executable and session environment when checking a running worker.
