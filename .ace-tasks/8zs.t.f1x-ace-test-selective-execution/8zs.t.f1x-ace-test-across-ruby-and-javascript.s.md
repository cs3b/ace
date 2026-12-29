---
id: 8zs.t.f1x
title: ACE Test across Ruby and JavaScript
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:09"
estimate: TBD
dependencies: []
tags: [ace-test, selective-testing]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/README.md, ace-test-runner/docs/usage.md, .ace/test/suite.yml, docs/lab-flow.md]
needs_review: false
---

# ACE Test across Ruby and JavaScript

## Objective

Give developers and agents one predictable test command. Keep everyday feedback local and small. Make the test runner responsible for selecting the right packages, reporting the real failures and explaining what remains to be verified.

**Start with Ruby.** The current CLI can mark an empty selection as a success. The first deliverable proves that selecting a missing test cannot return green or start unrelated work. Complete the Ruby repair cycle before adding JS support. Qualify the installed mixed runner before integrating either consumer.

## Behavioral specification

A developer runs the global Fast check, opens only the card assigned to them, reproduces the failure, repairs it and checks affected consumers. The coordinator resumes unfinished work in the permitted scope. The project’s CI controller uses the same CLI for the protected test obligations. The operator can distinguish a passing diagnosis from a complete verification.

## Interface contract

See the [shared contract](contract.md) and [three usage scenarios](ux/usage.md). The common actions are `ace-test`, `ace-test <package>`, `ace-test --failed <run> --issue F01` and `ace-test --affected`. Additional cost requires an explicit target. The successful default output fits one line. The default failure output fits five lines. Both use at most 1,024 bytes.

## Success criteria and vertical slices

Each item is an ACE child with its own acceptance checks, context, dependencies and usage examples. Keep one checklist here. The references after “Requires” share the prefix `8zs.t.f1x`. Do not start a later stage on the strength of the earlier stage's design alone. A checked slice has implementation and acceptance evidence on the campaign branch. Each task records its delivery status separately.

### Stage 1 · A complete Ruby and Minitest repair cycle

- [x] [8zs.t.f1x.0 · Reject empty or misleading Minitest results](0-reject-empty-or-misleading-minitest/8zs.t.f1x.0-reject-empty-or-misleading-minitest-results.s.md) — An empty scope cannot appear green. Start here.
- [x] [8zs.t.f1x.1 · Run global Fast or one package](1-run-global-fast-or-one/8zs.t.f1x.1-run-global-fast-or-one-package.s.md) — Bare Fast stays cheap from every directory. Requires `.0`.
- [x] [8zs.t.f1x.2 · Report failures within one kilobyte](2-report-failures-within-one-kilobyte/8zs.t.f1x.2-report-failures-within-one-kilobyte.s.md) — Every failure has a card even when the terminal is full. Requires `.1`.
- [x] [8zs.t.f1x.3 · Rerun only failed Minitest methods](3-rerun-only-failed-minitest-methods/8zs.t.f1x.3-rerun-only-failed-minitest-methods.s.md) — Agents rerun just their assigned methods. Requires `.2`.
- [x] [8zs.t.f1x.4 · Check affected packages after repairs](4-check-affected-packages-after-repairs/8zs.t.f1x.4-check-affected-packages-after-repairs.s.md) — Final edits select new and affected consumers. Requires `.3`.
- [x] [8zs.t.f1x.5 · Resume incomplete runs across packages](5-resume-incomplete-runs-across-packages/8zs.t.f1x.5-resume-incomplete-runs-across-packages.s.md) — A second attempt only repeats unresolved or invalid work. Requires `.4`.

**Exit condition** · Demonstrate one complete multi-package repair and recovery with real methods through the Ruby command and suite. Preserve isolation and keep aggregate output bounded. Confirm source and candidate installation separately.

### Stage 2 · Native JavaScript and TypeScript support

- [x] [8zs.t.f1x.6 · Run native Vitest cases by workspace](6-run-native-vitest-cases-by/8zs.t.f1x.6-run-native-vitest-cases-by-workspace.s.md) — JS counts come from real project cases. Requires `.5`.
- [x] [8zs.t.f1x.7 · Repeat exact Vitest failures by identity](7-repeat-exact-vitest-failures-by/8zs.t.f1x.7-repeat-exact-vitest-failures-by-identity.s.md) — Reordered parameters cannot select the wrong case. Requires `.6`.
- [x] [8zs.t.f1x.8 · Distinguish Node subtests from script checks](8-distinguish-node-subtests-from-script/8zs.t.f1x.8-distinguish-node-subtests-from-script-checks.s.md) — Native cases and script exits stay distinct. Requires `.6`.
- [x] [8zs.t.f1x.9 · Select Playwright cases by browser project](9-select-playwright-cases-by-browser/8zs.t.f1x.9-select-playwright-cases-by-browser-project.s.md) — Browser, project and variant remain part of the selection. Requires `.7`.
- [x] [8zs.t.f1x.a · Recheck mixed projects after edits](a-recheck-mixed-projects-after-edits/8zs.t.f1x.a-recheck-mixed-projects-after-edits.s.md) — A single impact plan covers all engines without repeated work. Requires `.7`, `.8`, `.9`.
- [x] [8zs.t.f1x.b · Qualify installed runners in protected CI](b-qualify-installed-runners-in-protected/8zs.t.f1x.b-qualify-installed-runners-in-protected-ci.s.md) — A clean installed candidate handles a protected Full job. Requires `.a`.

**Exit condition** · Run a mixed fixture from an installed candidate with project-local dependencies. Confirm exact identities, fresh reruns, safe recovery, bounded output and refusal of unauthorized Full. Keep customer-specific rules outside the generic runner.

### Stage 3 · Nervus and PlayaGo.travel

- [ ] [8zs.t.f1x.c · Adopt local checks in Nervus](c-adopt-local-checks-in-nervus/8zs.t.f1x.c-adopt-local-checks-in-nervus.s.md) — Fast, modules, scripts and isolated checks work in Nervus. Requires `.b`.
- [ ] [8zs.t.f1x.d · Adopt local checks in PlayaGo](d-adopt-local-checks-in-playago/8zs.t.f1x.d-adopt-local-checks-in-playago.s.md) — Workspaces, SQL, coverage and scope holds remain accurate. Requires `.b`.
- [ ] [8zs.t.f1x.e · Verify Nervus on protected Forgejo main](e-verify-nervus-on-protected-forgejo/8zs.t.f1x.e-verify-nervus-on-protected-forgejo-main.s.md) — One main attempt retains all required checkpoints. Requires `.c`.
- [ ] [8zs.t.f1x.f · Verify PlayaGo in isolated Forgejo jobs](f-verify-playago-in-isolated-forgejo/8zs.t.f1x.f-verify-playago-in-isolated-forgejo-jobs.s.md) — Sanitized parameter diagnostics survive VM teardown. Requires `.d`.

**Exit condition** · For each project, record the installed version, consumer change reference, matched native and ACE inventories, actual resource measurements, failure recovery and remaining release obligations. Each project can proceed independently once `.b` passes. Consumer changes follow their own task and PR policies. A comparison alone cannot establish that the consumer switched. Record pilot, adoption and any operator-controlled gate transition separately.

## Verification plan

- Unit · Check selector intersections, outcome precedence, report truncation and reuse eligibility. Preserve repeated names and distinguish planned, executed, reused, failed, skipped and unstarted work.
- CLI · Use `bin/ace-test ace-test-runner` for focused Fast verification and `bin/ace-test ace-test-runner feat` for explicit integration coverage as appropriate. Compare the CLI with suite workers and an installed candidate on isolated repositories.
- Recovery · Inject unrelated failures, shared setup failure and interruption. Delegate using cards. Change a shared input after repair. Verify the recomputed union and reject stale identities.
- Consumers · Compare the same revision, inputs and environment before changing the default path. Prefer two interpretations of a single run to duplicating expensive checks. Retain the current gate on divergence. Record review and executed tests under the governing repository’s rules.

## Concept inventory

| Concept | Introduced by | Removed by | Status |
|---|---|---|---|
| Global Fast and explicit cost boundary | `.1` | — | Retained |
| Bounded report and issue references | `.2` | — | Retained |
| Exact retry, affected selection and resume | `.3–.5` | — | Retained across engines |
| Protected Full through the installed command | `.b` | — | Retained |
| Minitest command wrappers standing in for JS cases | Existing PlayaGo behavior | `.d` after parity | Scheduled for retirement |

## Scope and resolved questions

Large orchestrator. Each child owns its user-visible result. Keep project locks, evidence and release decisions in their current owners. No autonomous assignments, duplicate state stores or release actions are included. The initial performance targets in the shared contract are proposals to measure. A faster run with missing cases is a failure.

## References

- `ace-test-runner` owns the executable. `ace-test` owns test guidance. Package Rake tasks and `ace-assign` must request their package explicitly. Align `ace-task` instructions and project docs with the new CLI semantics. Respect the state owners in `docs/lab-flow.md` and the repository decisions in `docs/decisions.md`.
- Historical comparison points include ACE `9c189b13`, Nervus `777fe14d` before PR #331 merged at `46e1424c`, and PlayaGo.travel `44971de7` before the pilot fixes merged at `c0baea8e3`. Neither source repository registered a Forgejo workflow as part of those changes. Refresh source identities and inventories at implementation time.
- Related ACE work `8xb.t.k3v.1` and `8xb.t.k3v.7` consumes reporting and verification evidence. Keep those decision boundaries separate.

## Skills Applied

Used `as-task-draft` to define the slices and `as-task-review` to check the commands, consumer assumptions, dependency order and failure paths. Implementation and release are separate activities.
