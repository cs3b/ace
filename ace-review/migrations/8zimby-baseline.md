---
id: ace-review.baseline
revision: 1
introduced_in: "0.62.3"
published_in: "0.62.4"
title: Keep review evidence tied to the candidate
---

Look for scripts that reuse a prior review after the candidate changes. Pair each review with the exact commit and the preset that selected its inputs. Session artifacts in `.ace-local/review/` may be absent in another checkout, so retain a verifiable reference in the PR and reassess changed inputs.
