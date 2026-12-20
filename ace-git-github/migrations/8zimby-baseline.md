---
id: ace-git-github.baseline
revision: 1
introduced_in: "0.6.0"
published_in: "0.6.1"
title: Bind readiness to the reviewed GitHub base
---

A custom integration that guards only the PR head can miss a change to the target branch. `ready_pull_request_at_base` can compare the reviewed base ref and commit too. For projects that pin both sides, preserve the full lowercase commit IDs from review instead of resolving fresh branch tips during approval.
