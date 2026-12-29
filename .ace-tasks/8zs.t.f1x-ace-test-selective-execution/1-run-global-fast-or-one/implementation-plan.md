# Implementation plan

- [x] Discover the nearest project root and its existing suite inventory in the CLI dispatch path. Make bare and explicit Fast requests use that inventory. Bind suite workers, package Rake tasks and assignment verification to explicit packages.
- [x] Use the Ruby pattern resolver for package, target, file and module selection. Intersect narrower requests with the admitted set before loading tests. Use the same read-only selection in the plan and list commands. Include explicit Fast exclusions for integration-only entries.
- [x] Use the existing suite orchestrator to enforce the configured package limit and cap Ruby engine workers per commissioned entry. Check root and nested invocations, exact package markers, disallowed files and shared contract modules in a disposable two-package fixture.

## Verification

- Runner Fast passed 207 tests and 677 assertions. Assignment Fast passed 723 tests and 2,868 assertions.
- Suite monitor, evidence and repository scope checks passed 22 tests and 256 assertions after separating an incomplete worker from a test error. The fixture verifies marker parity from the root and a nested package, module contracts, exact scope and a peak of one package worker at a limit of one.
- The repository plan listed 53 packages and 1,119 files without loading test code. It contained no Feat or E2E paths.
