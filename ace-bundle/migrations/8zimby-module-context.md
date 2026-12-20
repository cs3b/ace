---
id: ace-bundle.module-context
revision: 2
after: [ace-bundle.baseline]
introduced_in: "0.46.0"
published_in: "0.47.0"
title: Offer module context without changing onboarding defaults
---

A project with distinct modules can try a map in `.ace/bundle/context.yml`. `ace-bundle --preview --changed path/to/file --format json` shows selection metadata before reading source bodies or running commands. Compare ownership and direct consumers with a real change.

With no map, `ace-bundle --onboard` uses the ordinary `project` preset. Explicit named presets such as `project-base` keep their meaning. A trial map can remain outside the committed configuration until the project chooses to activate it.

Before creating a map, run `ace-bundle --propose-map` with your project prefix. Review every source and gap, including inline rules, status commands and inherited presets. The proposal executes no section commands and writes no files. Keep project-only requirements even if a starter exists. Try the reviewed draft in isolation and compare default, local and full loads. Get project approval before activation. Recording this tip does not enable the map.
