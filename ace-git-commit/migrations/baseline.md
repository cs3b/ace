---
id: ace-git-commit.baseline
revision: 1
introduced_in: "0.26.7"
published_in: "0.26.8"
title: Separate ordinary commits from Git recovery
---

Older hooks may call `ace-git-commit` during a rebase, merge or cherry-pick. The helper now declines to prepare the index during active native operations. Let the existing Git recovery procedure handle those cases and keep the helper for ordinary path-scoped commits.
