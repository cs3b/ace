---
id: ace-support-cli.baseline
revision: 1
introduced_in: "0.6.11"
published_in: "0.6.12"
title: Keep the selected ACE toolchain across launches
---

A project binstub can shadow a separately installed ACE executable. For an explicitly installed toolchain, compare the effective launcher and gem paths in the parent and child processes. Preserve `ACE_TOOLCHAIN=installed` across resume. Ordinary project-local Bundler use can keep its own selection.
