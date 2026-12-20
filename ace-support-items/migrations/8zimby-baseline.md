---
id: ace-support-items.baseline
revision: 1
introduced_in: "0.15.17"
published_in: "0.15.18"
title: Account for incomplete item inventories
---

A scanner using accessible-only discovery can omit unreadable descendants. For reports claiming full coverage, distinguish missing access from an empty store and keep strict discovery where appropriate. Preserve the project's handling of special folders such as `_archive` when comparing counts.
