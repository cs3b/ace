---
id: ace-support-config.baseline
revision: 1
introduced_in: "0.18.4"
published_in: "0.19.0"
title: Separate local intent from default drift
---

Use `ace-config diff` to identify copied defaults and deliberate overrides. `ace-config doctor --no-probe` can show setup findings without live provider requests. Compare a targeted sync preview with the project files before considering replacement, especially where a forced sync would overwrite local guidance.
