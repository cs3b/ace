---
id: 8zs.t.f1x.b
title: Qualify installed runners in protected CI
status: pending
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

- [ ] Install the candidate in clean Mac and Linux environments. Exercise Ruby-only and mixed fixtures with supported Node 22 and 24, project-local Vitest 4 and explicit Playwright. Record exact package, toolchain, platform and fixture versions separately from source results.
- [ ] Use one authorized run to compare the expected inventory against engine observations and the ACE report. Zero missing, extra or double-counted cases. Include skips and retry history. Reusing an eligible group cannot grant release authority.
- [ ] Keep the protected controller and its acknowledgements outside the untrusted test process. Exercise an authorized job with explicit fixture values and poison ambient `NODE_OPTIONS`, service tokens and project settings. Only the required fixture values reach tests. A child message alone cannot grant execution, publish a result or override a failed exit.
- [ ] Reject missing packaged assets, changed inventory, foreign or local proofs, a lost controller acknowledgement and a worker failure after a green report. Preserve the relevant diagnosis without exposing secrets.
- [ ] Help, packaged workflows and user documentation demonstrate the four daily actions, CI entry point, capabilities and refusal behavior. Exercise the installed help and shipped examples in the mixed fixture. Retire instructions that automatically escalate to a whole suite after a local fix.

## Vertical slice and resolved questions

Large · Completion of the JS stage. Require an actually installed candidate. Public distribution and consumer rollout remain separate decisions. The ACE repository retains its executed-test and independent-review policy. This task does not make its own CI a merge gate.

## Verification plan

- Unit · Check authorization, mismatched identities and the exit/summary matrix.
- Integration · Exercise [usage scenarios](ux/usage.md) inside disposable consumer roots, with no inherited provider configuration. Compare source and installed selections.
- Failure · Interrupt during cleanup and attempt a replay with a different tree. No completion proof may be accepted.

## Scope and references

Use the shared contract and existing installed-toolchain rules. Record evidence with this task. No production credentials, live release, global toolchain replacement or changes to the two consumer repositories.
