# Implementation plan

- [x] Record the requested package groups, actual toolchain, fixture policy and source inputs in each run. Retain the completed child receipts when a later group is interrupted. Use the existing report directory for the interruption result.
- [x] Resolve a resume against exact saved evidence and the original target. Reuse complete groups only when current fingerprints and the later attempt history agree. Schedule unresolved groups once and retain lineage in the new result.
- [x] Verify the interruption, dependency change and converged resume on source and installed candidates. Update CLI and handbook guidance and record timed Fast observations separately from installed acceptance.
