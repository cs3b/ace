---
id: ace-llm.baseline
revision: 1
introduced_in: "0.42.0"
published_in: "0.42.1"
title: Distinguish provider discovery from execution
---

A provider listed by `ace-llm --list-providers` may still lack usable credentials. Where project policy permits live checks, a small query with `--no-fallback` can isolate a selected role. Keep any normal fallback policy separate from this diagnostic so a substitute cannot mask a broken selection.
