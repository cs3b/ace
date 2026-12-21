---
id: ace-test-runner.baseline
revision: 1
introduced_in: "0.28.3"
published_in: "0.28.4"
title: Make fixture dependencies explicit
---

A fixture that worked only in a developer shell may depend on inherited environment variables or a global executable. Compare its needs with the runner's isolated environment. Prefer narrowly scoped fixture settings and keep live provider credentials out of ordinary package tests.
