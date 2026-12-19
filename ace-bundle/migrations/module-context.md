---
id: ace-bundle.module-context
revision: 1
introduced_in: "0.46.0"
published_in: "0.46.1"
title: Offer module context without changing onboarding defaults
---

A project with distinct modules can try a map in `.ace/bundle/context.yml`. `ace-bundle --preview --changed path/to/file --format json` shows selection metadata before reading source bodies or running commands. Compare ownership and direct consumers with a real change.

With no map, `ace-bundle --onboard` uses the ordinary `project` preset. Explicit named presets such as `project-base` keep their meaning. A trial map can remain outside the committed configuration until the project chooses to activate it.
