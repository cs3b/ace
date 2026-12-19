---
id: ace-llm-providers-cli.baseline
revision: 1
introduced_in: "0.36.3"
published_in: "0.36.4"
title: Retain deliberate CLI provider overrides
---

Compare project provider YAML with the selected gem's `.ace-defaults/llm/providers/` entries. A copied provider definition can hide new adapter defaults. Keep deliberate executable choices, arguments and model preferences while considering whether unchanged fields can inherit from the package.
