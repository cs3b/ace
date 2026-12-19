---
id: ace-hitl.baseline
revision: 1
introduced_in: "0.28.0"
published_in: "0.28.1"
title: Keep unanswered decisions resumable
---

A timeout on `ace-hitl wait` ends that wait and leaves the question open. A wrapper can retain the original case ID and resume instructions rather than creating a second approval request. A delivery receipt indicates delivery only, so the recorded human answer remains the basis for dependent work.
