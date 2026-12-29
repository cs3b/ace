# Implementation plan

- [x] Refuse invalid arguments, invalid configuration and empty selections before dispatch in the CLI argument parser, config loader and test orchestrator. Exercise both argument orders, unsupported selectors and the missing-config path via the feature CLI tests.
- [x] Collect Minitest case results on the actual run path in the batch, per-file and direct executors. Bind observed cases to the worker exit and distinguish skips, assertion failures and incomplete results. Extend the execution-verdict tests with independent body and cleanup markers.
- [x] Carry the same verdict through the existing completion evidence, report and suite monitor, including repeated suite entries, unsaved runs and expected fail-fast stops. Verify through the suite evidence feature fixture.

## Verification

- Runner Fast passed 208 tests and 678 assertions without skips.
- The selected CLI feature run passed 37 tests and 647 assertions without skips. It covered invalid selectors, false counts in stdout, deliberate fail-fast stops, allowed and unexpected skips, direct and subprocess outcomes, stale suite receipts and failure during fixture cleanup.
