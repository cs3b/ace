# Implementation plan

- [x] Resolve a saved run by its exact ID or unique prefix in the current checkout's report storage. Reconcile package, suite entry, target, recorded result and issue provenance before preparing any work. Refuse missing evidence, mixed targets and foreign directories.
- [x] Reconcile each observed Ruby method with a unique current declaration. Submit exact selectors through the maintained Ruby selection and verification path. Construct a fresh attempt linked to its source and require the original explicit target for a costly run.
- [x] Run a deliberate multi-file failure fixture with similarly named passing siblings. Assert precise execution markers with one selected issue and with all failures. Exercise ambiguous and stale references and confirm preflight stops before any file loads.

## Verification

- Runner Fast passed 210 tests with no skips.
- The focused feature run passed 22 tests. It exercised exact one-issue and all-failure replay across files and duplicate suite entries, seed preservation, shifted declarations, corrupt evidence, ambiguous prefixes, foreign checkouts and explicit Feat scope.
