---
id: ace-git-forgejo.baseline
revision: 1
introduced_in: "0.9.1"
published_in: "0.9.2"
title: Use full commit IDs for Forgejo readiness
---

For projects using a custom Forgejo adapter, look for a short display SHA passed as the expected PR head. The provider accepts a full 40-character lowercase hexadecimal commit ID. The reviewed revision is the appropriate source, even if a newer commit is now on the branch.
