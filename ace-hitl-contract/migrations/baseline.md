---
id: ace-hitl-contract.baseline
revision: 1
introduced_in: "0.3.0"
published_in: "0.3.1"
title: Keep delivery addresses paired
---

Custom HITL adapters using component-level `Ref.validate!` can move to `Ace::Hitl::Providers::Ref.new` for the whole address. A native tmux session such as `$0` pairs with a pane such as `%0`. Keep Herdr tokens in their own pairs and resolve live ownership separately.
