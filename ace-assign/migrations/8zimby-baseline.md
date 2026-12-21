---
id: ace-assign.baseline
revision: 1
introduced_in: "0.74.1"
published_in: "0.74.2"
title: Recover interrupted assignment steps
---

A wrapper that retries on a missing completion flag can replay work that already succeeded. Compare the assignment status with its step report and the actual external effect. Where the report is verified, repeating the same finish with the same body can complete the step while retaining failed attempts. Keep any explicit onboarding preset in the project's step 000.
