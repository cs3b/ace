---
id: ace-support-nav.baseline
revision: 1
introduced_in: "0.28.9"
published_in: "0.28.10"
title: Check local task protocol registrations
---

Older projects may supply their own `task://` registration because the protocol once lived in the checkout. The gem now ships a resolver using `ace-task show --require-unique` from ace-task 0.42.0 or later. Compare the winning registration with the packaged one and preserve intentional local routing.
