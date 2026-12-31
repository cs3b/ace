# Implementation plan

- [x] Make ordinary CLI invocations and the suite use one bounded formatter. Keep explicit progress, JSON and profiling available. Test the combined byte and line limits, including refusal and errors.
- [x] Put complete issue cards and a stable index inside the current report directory. Collect failures from real case results. Group setup failures with the selected scope they block, and keep unrelated timeouts separate.
- [x] Publish suite reports through the existing report storage and link the actual child evidence. Verify saved and unsaved runs, 100 independent failures, and output sanitization without depending on the latest symlink.

## Verification

- Runner Fast passed 210 tests with the compact default.
- The reporting and suite-evidence run passed 16 tests, including 100 linkable issues, a 40-case setup failure, distinct timeouts, redaction, output limits, duplicate suite entries and unsaved runs.
- The timeout regression passed a focused run after distinguishing a time limit from missing completion evidence. The larger fixture run also exercised package routing, hermetic execution and the opt-in detailed formats.
