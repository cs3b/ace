---
id: ace-runtime.baseline
revision: 1
introduced_in: "0.4.3"
published_in: "0.4.4"
title: Distinguish unknown process state from a stopped worker
---

Wrappers around managed executors sometimes treat a failed process query as an empty session. The runtime can report positive OS-session inventory. When a probe fails, preserve the existing ownership information and leave retirement undecided until the worker's state is known.
