# Implementation plan

- [x] Resolve manifest names and declared JavaScript targets through the existing test-runner configuration. Plan exact package, project and file intersections before launch.
- [x] Run the local Vitest 4 API in a bounded child with a private result channel. Verify collection, test identity, process exit and cleanup. Publish through the package report and suite completion owners.
- [x] Verify native result parity in standalone, workspace and split-root examples. Exercise misconfiguration, noisy assertions, missing runtime and expensive-target markers. Document the consumer configuration.
