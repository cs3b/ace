---
id: ace-handbook.baseline
revision: 1
introduced_in: "0.37.0"
published_in: "0.38.0"
title: Protect local skills when refreshing projections
---

Compare `ace-handbook status --format json` with the project's skill sources and the contents of `.agents/skills/`. A full sync can remove directories missing from the selected inventory. Preserve custom skills and verify that project workflows still win resolution before refreshing the generated copies.
