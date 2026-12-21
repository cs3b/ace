---
id: ace-task.baseline
revision: 1
introduced_in: "0.42.0"
published_in: "0.42.1"
title: Disambiguate task references in automation
---

Where scripts select the first matching task folder, `ace-task show --require-unique` can surface duplicate specifications or conflicting IDs. A full reference can disambiguate short names. Preserve existing links and inspect the original records before deciding whether any task needs renaming.
