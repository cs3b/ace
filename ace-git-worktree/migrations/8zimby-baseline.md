---
id: ace-git-worktree.baseline
revision: 1
introduced_in: "0.27.4"
published_in: "0.27.5"
title: Separate checkout creation from worker setup
---

Projects that provision worktrees from a coordinator may assume setup hooks have already run. Where setup is deferred to a worker, place project bootstrap in the worker's environment and account for a branch reattached after interruption. Check for existing outputs before repeating a costly setup hook.
