---
id: 8zs.t.f1x.b
title: Qualify installed runners in protected CI
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:37"
estimate: TBD
dependencies: [8zs.t.f1x.a]
tags: [ace-test, selective-testing, javascript]
parent: 8zs.t.f1x
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/ace-test-runner.gemspec, ace-test-runner/test/feat/installed_runtime_subprocess_test.rb, ace-test-runner/test/feat/hermetic_environment_test.rb, ace-test/handbook/workflow-instructions/test/verify-suite.wf.md, docs/lab-flow.md]
needs_review: false
---

# Qualify installed runners in protected CI

## Objective

Prove that a clean consumer can run the mixed suite with an installed ACE candidate and that only its trusted controller can request protected Full.

## Behavioral specification

The same CLI works with the project's pinned environment locally and on an isolated Linux worker. It locates all shipped runner assets without an ACE source checkout. A pure Ruby consumer needs no Node installation. A JS consumer uses its own locked tools. The controller supplies the eligible scope, identity and lifecycle checks through the existing project boundary.

## Interface contract

`ace-test full --plan` describes required groups and unavailable prerequisites without executing tests. `ace-test full` under the protected controller compares required identities with actual execution and admissible proofs. An ordinary local invocation, including one with `CI=1`, refuses Full before resource allocation.

## Success criteria

- [x] Install the candidate in clean Mac and Linux environments. Exercise Ruby-only and mixed fixtures with supported Node 22 and 24, project-local Vitest 4 and explicit Playwright. Record exact package, toolchain, platform and fixture versions separately from source results.
- [x] Use one authorized run to compare the expected inventory against engine observations and the ACE report. Zero missing, extra or double-counted cases. Include skips and retry history. Reusing an eligible group cannot grant release authority.
- [x] Keep the protected controller and its acknowledgements outside the untrusted test process. Exercise an authorized job with explicit fixture values and poison ambient `NODE_OPTIONS`, service tokens and project settings. Only the required fixture values reach tests. A child message alone cannot grant execution, publish a result or override a failed exit.
- [x] Reject missing packaged assets, changed inventory, foreign or local proofs, a lost controller acknowledgement and a worker failure after a green report. Preserve the relevant diagnosis without exposing secrets.
- [x] Help, packaged workflows and user documentation demonstrate the four daily actions, CI entry point, capabilities and refusal behavior. Exercise the installed help and shipped examples in the mixed fixture. Retire instructions that automatically escalate to a whole suite after a local fix.

## Vertical slice and resolved questions

Large · Completion of the JS stage. Require an actually installed candidate. Public distribution and consumer rollout remain separate decisions. The ACE repository retains its executed-test and independent-review policy. This task does not make its own CI a merge gate.

## Verification plan

- Unit · Check authorization, mismatched identities and the exit/summary matrix.
- Integration · Exercise [usage scenarios](ux/usage.md) inside disposable consumer roots, with no inherited provider configuration. Compare source and installed selections.
- Failure · Interrupt during cleanup and attempt a replay with a different tree. No completion proof may be accepted.

## Verification recorded

- Installed ace-test-runner 0.28.5 and the ace-test 0.7.6 workflow package with frozen Bundler locks and no ACE source in either consumer runtime. The runner artifact SHA-256 was 7c343e70ed01ad32a086a1d28efe147dbba9cec259240a3e1909b6d30a9dd653.
- macOS 26.7.3 arm64, Ruby 3.4.8 and Node 22.22.3 and 24.22.3 produced four mixed Fast cases on each Node version. A separate Ruby-only invocation ran with Node absent from PATH. The mixed consumer exercised installed help, exact failure replay, affected planning and execution, converged resume, an opaque operation, and Playwright 1.62.1 with Vitest 4.1.12 in the locked app.
- A clean Ubuntu 24.04 arm64 fixture with Ruby 3.4.8, Bundler 2.6.9 and Node 24.22.3 used an unprivileged worker and a separate root controller. The authorized Full run recorded five exact cases and one operation in 4.27 s wall time, with zero skips or retries and five matching acknowledgements. Actual case and operation multiplicity matched the independent manifest. Pure Ruby passed with Node absent from PATH.
- Poison ambient NODE_OPTIONS, a synthetic service token and a project setting stayed out of the test processes. Only approved fixture values reached the tests. Local CI, changed checkout, changed inventory, local proof and missing admission or checkpoint acknowledgement returned 2. Losing a checkpoint left three groups pending and granted no passing group result.
- Withholding the installed Playwright reporter asset produced an incomplete result. Ten source feature cases verified the shared worker-exit and receipt contract, including nonzero exit after a passing receipt.

## Scope and references

Use the shared contract and existing installed-toolchain rules. Record evidence with this task. No production credentials, live release, global toolchain replacement or changes to the two consumer repositories.

## Installed worker pinning follow-up

A shared cache exposed a suite worker selecting a newer runner than its
invoking Bundler lock. Workers now activate the exact installed specifications
selected by the supervisor along with its Ruby defaults. They check that
the resolved executable remains inside the installed runner gem.

With the intentionally failing newer `0.29.0.pre.f1x11` available, a
two-package suite passed 2/2 on macOS with the locked
`0.29.0.pre.f1x10`. The previous candidate selected the intentional failure.
The installed Linux fixture passed the protected protocol on the same
candidate with both versions available.

## Installed help and workspace examples

The documentation candidate `0.29.0.pre.f1x12` showed the default Fast
scope, explicit targets and report options in installed help. In a Vitest 4
workspace, `@demo/editor --list` discovered both projects and
`@demo/editor frontend --plan` selected only the UI project. Both reports
recorded `executed: false`. Selecting one Fast file and running bare
`ace-test` from the nested package each passed 1/1. The workspace's
explicit UI target contained a deliberately failing test body.

## Dependency selection in installed workers

Commit `23806cdb2` activates each selected dependency before its
dependents. With two copies of the same version available, the worker
now loads the selected path. An already activated conflicting copy
still stops the worker. Both nested subprocess tests also run from
source using an isolated copy of the selected CLI library.

At `d5389a389`, Fast passed 219/219 and Feat passed 132/132 with no
skips. The local candidate `0.29.0.pre.f1x15` had SHA-256
`27a3534eceea9ee6c4d357916dd5ce6ebacd289c2aade4fd0f74d091525bc0e4`.
All 169 tracked runner files matched the build inputs except the
prerelease version override. Each frozen bundle used Ruby 3.4.8 and
Bundler 2.7.2. The installed subprocess checks passed 2/2 with 30
assertions on macOS (`5ce07d2d-552a-4540-ad0e-9fafe91d92ae`) and on
network-disabled Linux arm64 as UID 1001
(`49225d55-7354-46dd-bc2a-98a8efc0c196`). The consumer pilots remain
pinned to `0.29.0.pre.f1x10`.
