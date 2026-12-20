---
id: ace-search.baseline
revision: 1
introduced_in: "0.26.6"
published_in: "0.26.7"
title: Make the search scope match the change
---

A review helper scanning every file may include generated artifacts or miss the difference between staged and unstaged edits. `ace-search --staged` can focus commit checks, while `--tracked` suits repository-wide references. Include newly created files separately when they belong to the change.
