# ACE Test · shared acceptance contract

This is the reviewed implementation scope for family `8zs.t.f1x`. Each child delivers its part of this contract. The examples describe future commands. Use `bin/ace-test` in the ACE source checkout and the project's pinned `mise exec -- bundle exec ace-test` in developer checkouts of consumer projects. Protected workers with the pinned toolchain already selected invoke `bundle exec ace-test`.

## Selection

| Request | What can run |
|---|---|
| `ace-test` or `ace-test fast` | All declared Fast checks across the repository, even from a subdirectory or with no changes |
| `ace-test <package>` | Just that package’s Fast checks. Use `--package` to disambiguate a target name |
| `ace-test <package> <target>` | One named scope of that package. `--module <name>` selects a functional area and its declared contracts in scope |
| `ace-test <target> path[:line]` | Exact diagnostic selection. The target must admit the file. A file alone has the Fast ceiling |
| `ace-test --list` | Discover available packages, modules, targets and supported selectors |
| `ace-test --affected --plan` | Explain all obligations, their reasons, current eligibility, deferred work and estimated cost |
| `ace-test --affected` | Run affected Fast checks for the final working tree, including dependent consumers |
| `ace-test --failed <run> [--issue F01]` | Execute only prior failed cases afresh. A group belongs to exactly one run |
| `ace-test --resume <run>` | Reconcile the original request with current inputs and finish unresolved work |
| `ace-test full` | Execute the complete required test plan under the protected project controller |

Fast has no database, browser, application build, coverage collection, live service, installation, release or deployment side effects, including during discovery. Local IPC needed by the test harness is allowed. Existing explicit Ruby categories stay useful. `all` is the explicit project-defined deterministic package scope. It cannot grant protected `full` execution. Project-specific targets such as `frontend`, `node`, `feat`, `sql` and `e2e` require an explicit choice. Repeating a heavier run requires its target again, e.g. `ace-test feat --failed <run>`. Reject mixed or ambiguous requests before doing partial work.

A project declares ownership, target membership, module boundaries and fixture requirements through the existing runner configuration and project selectors. The compact `--list` result names the inventory file. That file reports the effective package roots, available targets, declared modules and owner of each scope. Never infer that a command named `test` is safe for Fast. An otherwise unconfigured Ruby package retains the built-in Ruby patterns. A JS project without a safe Fast declaration gets a configuration diagnostic and an example for the detected engine. Neither discovery nor a missing configuration may start `npm test`.

For `--affected`, compare the final working tree against the merge base with local `origin/main` or directly against an explicit `--base <sha>`. Choose only one of `--affected`, `--failed` and `--resume`. An issue requires a failed run reference. A narrower selector must never add work outside that request. Reject `--base` without `--affected`, conflicting targets, empty values and unknown options before dispatch. `--resume` preserves the source run’s resolved base and scope. To compare against a different base, start a new `--affected` request.

Every argument must resolve. Reject empty, unmapped, stale, unsupported or ambiguous selections. A package declared integration-only can be excluded from global Fast with a reason. Asking for its Fast checks directly returns an actionable error. Never broaden on a miss. A valid list or plan may report no obligations. If safe planning lacks registration data, report the missing discovery action without importing arbitrary project code. A plan never proves execution.

## Execution limits

- Bound concurrent work across packages and nested engine workers together. Use the existing project limit and controller allocation, taking the smaller when both apply. In the absence of a declared limit use one worker. Report the effective limit and peak concurrency. Count active test workers separately from supervisors.
- A file or line selector narrows the target. An unqualified file can select only Fast cases. Validate the entire request before any test body starts. Keep whole files and line selections separate. Reject a mixed request, or a request that leaves any named file without an eligible case.
- Normal checks and `--failed` execute fresh. Reuse requires an explicit `--resume`, an affected check with compatible project evidence or protected controller admission. If nothing remains on a valid resume, return 0 with zero fresh cases, reused counts and the source run. This differs from a request that selected no cases.

## Results and handoff

- Default terminal output for a whole invocation, including all workers and both streams, is at most 1,024 UTF-8 bytes. One line for success, at most five for failure. Include outcome, scope, run reference, fresh and reused counts, failure and deferred totals where relevant, elapsed time and a usable report path. Put extensive details on disk. A refusal before dispatch names the offending selector and next action without creating a run or printing a fictitious path. Explicit progress, profiling, verbose and machine-readable modes are separate. A run with saving disabled must say so instead of printing a report path.
- Reports bind the actual repository, checkout, inputs, requested and authorized scopes, runtime, selected cases with multiplicity, observed exits, retries, skips, cleanup and child invocations. Distinguish tests, assertions, script operations and cached results. Keep full IDs and unique short references. Never select by mutable `latest`. An unreadable, expired or foreign report cannot direct a rerun.
- A failure card identifies the affected cases, likely shared cause, owner, first useful location, limited diagnostic, log reference and exact next action. Multiple failures in one fixture may belong together. Keep every case addressable. Treat test data as untrusted text. Do not copy secrets, execute command strings from reports or start agents.
- Exit `0` for a completed passing selection or valid informational result, `1` for a confirmed test failure, `2` for invalid input, unavailable infrastructure or unverifiable execution. Preserve interruption semantics including SIGINT `130`. When outcomes coexist, interruption takes precedence over incomplete evidence, then confirmed failures, then success. A deliberate fail-fast stop after a verified failure exits 1 if all started work is accounted for. Unstarted groups stay pending. A setup failure cannot turn downstream omissions into passed tests. A passing focused run cannot satisfy unrelated obligations.
- A selected skip is unexpected unless the project explicitly allows it for the present environment. Unexpected skips or an entirely skipped test scope exit 2. Report filtered-out cases separately. A declared script-only operation can complete with zero tests. An expected test inventory can never be satisfied by a script exit alone.
- `--failed` resolves every failed identity against the current inventory before running any of them. A request spanning independent Fast failures in different engines is valid. An unresolved identity or a required target outside the requested scope blocks the whole request. If an exact independent run cannot be established, give the smallest safe explicit alternative without starting it. `--resume` may rerun a whole necessary isolation group inside the original authorized scope. `--affected` recomputes impact after edits. Preserve earlier outcomes and the link to each new attempt.
- Use current project evidence owners for eligibility. Require complete, compatible results for engine, executable inputs, dependencies, configuration, fixtures, environment, case inventory and scope. A later failed or interrupted attempt for the same inputs invalidates reuse of an older success. Never copy a local diagnostic into release authority.

## Delivery boundaries

Develop the CLI in `ace-test-runner` and keep human and agent instructions in their canonical owners including `ace-test`. Do not introduce a second cache, queue, journal or permissions system. Keep project-specific selectors, locks, databases and release decisions with the projects. Workflows using ACE must use direct invocations and read concrete report files.

Measure queue, discovery, setup, run and cleanup time separately, plus peak memory, process count and terminal bytes. Proposed p95 goals are 60 seconds for global Fast and 10 seconds for a small warm edit on a named reference Mac. Report cold and warm samples separately with at least 20 comparable ordinary observations before claiming a p95. Expose a miss and its cause. No silent sampling, lost coverage, threshold reductions or repeated full qualifications to manufacture a benchmark.

Use current checkout inventories for acceptance. The historical examples in this family describe evidence available on 2026-12-29. They are diagnostic anchors, never constants to bake into the runner. Source checks, installation of a candidate, actual package publication and downstream adoption are distinct facts. This family grants no permission to publish gems, change active gates, merge projects or deploy.
