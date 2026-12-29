# Implementation plan

- [x] Resolve the local comparison commit and collect staged, unstaged, untracked, removed and renamed paths. Verify explicit bases and missing local history without fetching.
- [x] Map paths to current and previous package owners. Read literal gem dependencies on both sides, expand transitive consumers and explain each inclusion. Stop on unresolved cross-package scope.
- [x] Produce a read-only impact plan with Fast and deferred obligations. Execute only the admitted Fast checks through the existing suite runner. Use a disposable three-package Git fixture to compare planned and executed scope.

## Verification

- The affected, failure replay and scoped Fast fixtures passed 14 tests. They covered a staged rename, an index-only edit, an untracked test, old and new dependency graphs, a transitive consumer, an unrelated package and a deferred Feat target. The same plan and execution recorded the exact local base.
- Missing local history, an unknown owner and a dynamic dependency each stopped before execution. The empty plan returned no execution proof.
- A plan against the campaign base in the ACE worktree listed 53 packages without loading tests.
