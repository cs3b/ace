---
id: ace-handbook.baseline
revision: 2
introduced_in: "0.37.0"
published_in: "0.39.1"
title: Protect local skills when refreshing projections
---

Compare `ace-handbook status --format json` with the project's skill sources and the contents of `.agents/skills/`. A full sync can remove directories missing from the selected inventory. Preserve custom skills and verify that project workflows still win resolution before refreshing the generated copies.

For existing projects, record this entry point in the project's upgrade instructions for every run, including when no tips remain. Read and follow `ace-config modernize skill` from the installed bundle after updating. Report verified adoption and deferred decisions separately from reviewed revisions.

Named sync preserves differing files, including old stock copies of as-ace-modernize. Check which source wins. Refresh a verified stock projection through the project's normal generation process. Preserve custom or uncertain copies and use the packaged entry point alongside local rules. Verify the route again with an empty list.
