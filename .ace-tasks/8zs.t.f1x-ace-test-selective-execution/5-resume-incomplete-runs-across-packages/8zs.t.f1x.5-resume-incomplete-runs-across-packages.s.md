---
id: 8zs.t.f1x.5
title: Resume incomplete runs across packages
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:32"
estimate: TBD
dependencies: [8zs.t.f1x.4]
tags: [ace-test, selective-testing, minitest]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb, ace-test-runner/test/feat/installed_runtime_subprocess_test.rb, ace-test-runner/test/feat/hermetic_environment_test.rb, ace-test-runner/docs/usage.md, ace-test/handbook/workflow-instructions/test/fix.wf.md]
needs_review: false
---

# Resume incomplete runs across packages

## Objective

Finish an interrupted or failed Ruby check without repeating valid work. Prove the complete agent workflow from the source checkout and an independently installed candidate before starting JavaScript adoption.

## Behavioral specification

Reconcile the original request against current inputs and authorization. Keep compatible completed successes. Rerun failed, incomplete, unstarted and invalidated groups, including the whole isolation unit when required. Report fresh, reused and outstanding work with reasons. Preserve earlier outcomes and the link to the new attempt.

## Interface contract

`bin/ace-test --resume RUN` resumes Fast. `bin/ace-test feat --resume RUN` explicitly resumes Feat. Neither can expand the original authorization. A changed scope requiring additional work outside that boundary is reported separately. SIGINT preserves completed groups and exits 130.

## Success criteria

- [x] Interrupt B after A succeeds and before C starts. Unchanged resumption executes B and C only. Changing A's dependency also reruns A.
- [x] A later failure or interruption invalidates an earlier pass for the same inputs. Missing proof, incomplete cleanup, changed runtime, inventory or configuration cannot grant reuse.
- [x] Source and installed commands agree on actual identities, status, compact output and diagnostic lineage. Installed children retain fixture isolation without borrowing source dependencies.
- [x] Maintained help, package usage and agent workflows demonstrate Fast, scoped repair, affected verification and resume with concrete report paths. Update `ace-test` guidance, `ace-task` bug repair instructions and `docs/tools.md` to reflect the new defaults. Retain the explicitly commissioned package and suite `all` checks in `ace-assign/handbook/workflow-instructions/assign/verify-test-suite.wf.md`.
- [x] Report cold and warm timings separately. Compare p95 with proposed 60 s global Fast and 10 s warm edit goals only after 20 comparable observations per scenario. Explain misses without dropping cases.

## Vertical slice and resolved questions

Large subtask closing Ruby acceptance. Existing evidence owners determine eligibility. A missing, expired or foreign run exits 2. A second resume of a fully satisfied run reports zero fresh cases, all compatible groups reused and exit 0. Publishing packages is outside this task.

## Verification plan

- Unit · Compare proof eligibility across dependency, environment, seed and case changes.
- Real CLI · Run `bin/ace-test ace-test-runner feat test/feat/installed_runtime_subprocess_test.rb` and repeat the three-package interruption and repair exercise on the installed toolchain.
- Failure · Interrupt during cleanup, corrupt a report and remove an installed dependency. Verify honest incomplete outcomes and no source fallback. Compare a repeat after convergence with a fresh request and check their reported origins.

## Verification recorded

- Source CLI passed 30 focused feature cases and 210 package Fast cases. The former covers failed, interrupted and converged requests alongside process exit and affected scopes.
- The installed candidate ran the same three-package fixture without a source load path. After SIGINT, it ran two groups and reused one. The next resume reused all three with zero test bodies. An edit to the shared dependency scheduled all three. Removal of a required gem failed before any test body.
- The installed command passed both dedicated subprocess fixture cases in direct mode, which activates the installed gem in the host before those cases exercise their own isolated children. Running that checkout-specific file in the per-file subprocess mode skips both probes because the test file loads the checkout implementation.
- On a MacBookPro18,2 with macOS 26.7.3, the installed three-package fixture took a median of 1.417 s and p95 of 1.480 s across 20 independent cold report directories. One edited package took a median of 0.893 s and p95 of 1.055 s across 20 warm affected checks. The two samples meet the 60 s and 10 s goals for this fixture. The full ACE package inventory has no comparable performance series for this slice.

## Scope and references

Keep assignment tracking and integration policy with their owners. [Shared contract](../contract.md) · [Usage scenarios](ux/usage.md)
