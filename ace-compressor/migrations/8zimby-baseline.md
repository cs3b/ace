---
id: ace-compressor.baseline
revision: 1
introduced_in: "0.25.5"
published_in: "0.25.6"
title: Identify consumers of compressed context
---

Older scripts may treat compressed Markdown as prose. The current ContextPack/3 format carries pipe-delimited records. A consumer that needs verbatim commands, exact quotes or identifiers can use the original document for those sections and keep the compact output for navigation.
