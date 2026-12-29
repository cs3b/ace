---
id: 8zs.t.f1x.e
title: Verify Nervus on protected Forgejo main
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:39"
estimate: TBD
dependencies: [8zs.t.f1x.c]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/molecules/execution_evidence.rb, ace-test-runner/test/feat/installed_runtime_subprocess_test.rb]
tags: [ace-test, selective-testing, nervus]
parent: 8zs.t.f1x
needs_review: false
---

# Verify Nervus on protected Forgejo main

## Objective

Let the Nervus operator verify a pinned main revision on Forgejo through the same installed ACE command used locally, while the existing protected controller retains all release decisions.

## Behavioral specification

PR #331 (`46e1424c`) supplied controller interfaces and offline fixtures. It installed no workflow or runner. Check the actual operator environment at adoption time. The earlier local qualification took 20 minutes 20 seconds on a previous candidate. Its successful result cannot qualify a different commit or a Linux worker.

The trusted controller admits one heavy attempt, independently checks the required inventory and observes execution through cleanup. Keep the controller’s `beforeRun` and `checkpoint` acknowledgements before execution and after each verified group. Exercise the real channel with the worker’s isolated environment. A lost acknowledgement leaves dependent results unconfirmed. Keep application, CLI, browser and supplemental obligations visible separately.

## Interface contract

The controller selects the pinned toolchain before invoking Bundler on the worker. Use `mise exec -- bundle exec ace-test` in a developer checkout.

`bundle exec ace-test full --plan` describes obligations without granting execution. Only a protected main job can invoke `bundle exec ace-test full` successfully. Preserve the [shared contract](../contract.md). A local environment flag conveys no authority.

## Success criteria

- [x] Integrate the installed command at the protected pilot worker boundary. Map Full to the existing feedback entry in protected `auto` mode. Keep the explicit CI marker, read-only `/run/nervus-feedback/job.json`, receipts and supervisor callbacks. No bare local `npm run feedback` or source-repo workflow registration can qualify this path.
- [x] Prove the locked Ruby, Bundler, runner and Node 22 installation on Linux without ACE source, developer credentials or production secrets. Identify the approved source, environment and artifact for each attempt.
- [ ] Compare native and ACE selections at identical inputs, including Vitest multiplicity, required script checks, browser shards, WebKit and conditional CLI obligations. Explain all expected skips, retries and reuse. No missing or extra cases.
- [ ] A controlled failure retains acknowledged independent successes. Recovery runs incomplete or invalidated groups. Local reports cannot replace protected grants. Preserve the existing refresh policy and release lock.
- [ ] Record queue time, execution time, peak resources, compact output and sanitized issue evidence. Demonstrate fallback to the previous controller path without concurrent heavy attempts.

## Vertical slice and resolved questions

**Large subtask.** Qualify the test path in a non-promoting pilot. Production traffic, versioning, notification delivery and policy changes remain outside the pilot. Changing guidance or gates requires parity and a separate operator decision.

## Verification plan

- Exercise offline fixtures for missing or stale tickets, a stripped CI marker, lost acknowledgements, mismatched case inventories and failed cleanup. Refuse execution without any fallback to local mode. Offline results cannot qualify the Linux pilot.
- Exercise `bundle exec ace-test full` on an authorized pinned main pilot. Compare both interpretations of one execution where possible. Interrupt a later group and recover under the same controller.
- Refuse a local request with only `CI=1` and a missing checkpoint channel. Exit 2 publishes no passing proof.

## Scope and references

Read Nervus `guide://nervus/technical-architecture`, `docs/ops/local-deploy.md`, `docs/ops/feedback-main.md`, `scripts/feedback.mjs` and `scripts/feedback-pipeline.mjs`.

[Usage scenarios](ux/usage.md)

## Status of operator qualification

The local candidate now exposes a protected feedback operation. Its
controller adapter invokes installed Full with the same pinned checkout and
native Nervus grants, and returns the native per-attempt summary after
cleanup. The existing controller owns application group acknowledgements,
supplemental checks, both browser shards and conditional CLI obligations.

Offline checks exercise the exact command, matching attempt and ticket,
duplicate titles, the Unix observation channel, rejected checkpoint, loss
of acknowledgement and refusal without a protected job. A local
`CI=1 bundle exec ace-test full` returned exit 2 before creating any
passing evidence. The runbook's operator setup still needs a synchronized
source, an approved Linux runner and independently observed artifacts.
The installed generic Linux exercise from slice b is distinct from this
project's qualification. No project workflow or job has been registered.

Consumer commit `03fe7d52` now locks `0.29.0.pre.f1x10`. The installed
Full plan and all four controller adapter cases passed locally on that pin.

The exact consumer Gemfile and frozen lock from that commit installed
offline on Ubuntu arm64 under UID 1001. The proof used the 70 locked
archives, Ruby 3.4.8, Bundler 2.7.2 and Node 22.22.3. The installed runner
passed one native `node:test` case in a disposable fixture. The lock remained
byte-identical with SHA-256
`7956336373d4afb92a6faad8ec51a55bbce18ba3abc71941c356fdd1b166da15`.
The fixture contained no Nervus source or credentials. Project scope and
controller observations still require the admitted Forgejo job.

An offline fixture composed the real Nervus supervisor and ACE adapter
over an attempt-owned Unix socket. It interrupted the second group after
the first group's checkpoint was acknowledged. The next attempt reused
the acknowledged group and ran the unconfirmed group. The subsequent
refresh admission issued no grants and ran both groups. The fixture
observed one active attempt at a time and verified the expected Chromium
and WebKit project identities.

On candidate `03fe7d52`, native Playwright collection registered 392
Chromium cases, including one expected skip, and one WebKit voice case
in 65 files. The controller's offline dry selection assigned all 393
case identities to two disjoint shards under both CLI build decisions.
Installed Full plan `298abca7` recorded the browser matrix, conditional
CLI check and supplemental checks as controller obligations. A local
`CI=1` execution request on the same pin refused with exit 2 before
creating a run.

## Joint pilot ownership

The [Nervus Forgejo workstream](codex://threads/01a28bce-17fd-7831-8c5e-9aff0c75a25c)
owns the Linux runner, PostgreSQL fixture, independent native inventory
and native feedback optimizations. This task owns installed ACE and the
`io.feedback` adapter. Both workstreams agreed to preserve the existing
feedback invocation, group keys and checkpoint protocol through the
native collection optimization.

The Forgejo workstream confirmed an available runner with one job slot
and archived job #5 under Nervus's
`.ace-wt/.ace-local/evidence/forgejo-09-job5/`. The five evidence files
matched the recorded SHA-256 sums. Job #5 supplies the earlier native
timing and exact 50-case comparison on `1dbd6dd5`.

The local preflight packet records the candidate tree, frozen lock and
archive digests, the two controller channels, independent obligations and
required timing and process observations. The workstreams will use one
shared pilot after approval of the synchronized published revision
containing the adapter. The current published source remains
`1dbd6dd5`; the local implementation is `03fe7d52`.

The Forgejo workstream will operate the single job, provide the existing
supervisor and observe the worker's exit and cleanup. The ACE adapter
provides `io.feedback` with the same group keys and acknowledgements.
Both workstreams will compare the same 50 cases from the pilot evidence.

The offline handoff `nervus-ace-f1x10-frozen-gems.tar.gz` contains both
Gemfiles, 71 archives including Bundler, and a checksum manifest. All
archives declare the Ruby platform and four build native extensions
from source. The archive was checked against the exact consumer lock and
the recorded gem digests. Its SHA-256 is
`a14c02547d1c58d02667835023d415e0feac29a9707138774703ca48b86e2bbc`.
The operator's Linux x64 image needs its own installation check.

An offline Debian Bookworm x64 preflight used the same archive with
Ruby 3.4.8, Bundler 2.7.2, Node 22.22.3 and the operator's worker UID 1100.
GCC 12.2 and libffi headers built the native extensions. The frozen lock
remained byte-identical and installed Fast passed one native Node case
in synthetic run `ca148db4`. The pinned image recipe, probe and result
are in the handoff's `x64-preflight` directory. The previous Forgejo
image uses Ruby 3.1. The target image still needs the pinned runtime,
the final published source and an operator-observed qualification.

On the native optimization draft PR 333 at `4775c361`, the Forgejo
workstream reported 119 passing focused cases and retained all 50
reference identities after its review fix. The adapter callback,
group keys and acknowledgement protocol still match the joint pilot
contract.

[Draft PR #334](https://github.com/cs3b/st-nervus-chat/pull/334) contains
the adapter at `1283bfb0f57d0c0a7a4b28d50a46d2731d8d03cc` on
`1dbd6dd5`. An isolated merge projection of the earlier adapter commit
`03fe7d52` and PR #333 at `4775c361` passed the four installed adapter
tests in run `23b8f1ea`. The projection combined the Unreleased
entries while preserving released text. The adapter draft then updated
two guides and removed trailing blank lines from three pilot scripts.
The four tests passed on that tree in run `341ae304`. The Forgejo
workstream received the final draft identity. Operator qualification
still requires the common published revision and target runner image.

The Forgejo workstream incorporated the exact adapter commit
`1283bfb0f57d0c0a7a4b28d50a46d2731d8d03cc` into
[combined draft #333](https://github.com/cs3b/st-nervus-chat/pull/333)
as a parent of `d889e72c`. The current combined draft observed at
`63e345cab8c0916cb76ef05583e505db3548c84b` retains that ancestry.
The workstream verified a clean frozen install with the checksum-matched
gem in the bundle cache. It owns the final shared qualification and the
single operator-run Forgejo pilot after publication. Draft #334 preserves
the adapter source used for the combined revision.

GitHub main now contains the combined result of PR #333 as
`b3ead9df9829f958dd9140279c2008fa49cbb320`. Its complete tree
`cb338d00d3c4a2fc316eba745910999addd2302b` matches the reviewed head
`63e345cab8c0916cb76ef05583e505db3548c84b` byte for byte. The runner
archive tracked in that tree matches the pinned SHA-256. At verification
time, Forgejo main still pointed to `1dbd6dd5`. The joint pilot remains
with the Forgejo workstream and needs the synchronized approved source.

A later read of both remote refs confirmed synchronized main at
`b3ead9df9829f958dd9140279c2008fa49cbb320`. The combined release-check ledger and original
Vitest phase logs confirm 4,727 passes across 412 files on the same
tree. Playwright passed 381 cases across two shards, with one expected
skip and no failed or flaky cases. The native CLI baseline was reused.
This is the Mac reference. The operator's Linux job must supply its own
execution and case evidence.

## Forgejo task 592 · incomplete

The operator ran the joint pilot once on published main `b3ead9df`.
The separate pilot workflow was `414e7506e82017a9f393e051fc1b4690f18991ec`.
Linux amd64 image
`fbfb9ba966a28205fc68a3b72df2ba98d2bd2227c4b1440159d12e27bc7cf0c1`
checked the frozen bundle, Ruby 3.4.8, Bundler 2.7.2, the installed
`0.29.0.pre.f1x10` runner and Node 22.22.3. The isolated UID 1100
worker checked the sealed jobs and both supervisor sockets before
starting `bundle exec ace-test full` with `CI=1`. Its attempt was
`3569562c-cc9f-4d3e-856e-c02ea1eb78c5`.

The reference and native selection agreed on all 31 groups, 412
files and 4,727 Vitest cases, including nine repeated title occurrences.
The controller confirmed 14 groups covering 221 files and 2,161 cases.
Group 15, `server-core-integration`, reported 492 passes and 18 failures
in 510 cases. It did not receive a checkpoint. The remaining 16 groups
did not run. All 2,566 cases outside the confirmed groups still need
verification. No warm run took place.

ACE run `ff2e29c3-8345-44fd-994c-31ddc815d68a` returned exit 2
after 975.25 seconds. The three-line verdict identified the incomplete
operation and its report. The native lock wait was 67 ms. The observed
memory peak was 2,407,972,864 bytes at the sample. Six database drop
phases were observed. The operator's extractor invoked Podman twice
in one command and lost the final summary after ACE exited. The
operator corrected the command and exercised both exit paths offline.

Each failed title matched one reference entry. The 18 failures affected
two files. Fifteen shared the same list of 74 PostgreSQL guard errors.
Installed plans `6ca101da` and `53b55027` each selected a single server
file. The two diagnostic cards use the explicit `nervus-app feat`
file scope. This target disables individual case selection.

An offline check with the published controller code verified every
saved checksum, inventory and decision. The same ticket and environment
yielded 14 eligible groups. A changed environment, refresh, absent grant
or altered receipt yielded zero. Local copies confer no authority.
The partial run failed the qualification check. A protected recovery
still requires the supervisor to validate durable receipts and current
inputs. Full parity, the warm comparison and live fallback remain open.

## Coordinated recovery after task 592

The Nervus operator owns both affected files, the PostgreSQL investigation
and any protected recovery. [PR #335](https://github.com/cs3b/st-nervus-chat/pull/335)
at the initial draft `b98178e6bf5ad38ef6c7d23a93e2b5760dc29731` isolates discussion
fixtures and limits the competing publication transaction's lock wait.
The operator reports 37 publication cases and 29 discussion cases passing
in focused ACE runs after repairing three discussion failures. The
PostgreSQL guard, Vitest timeouts and retry policy remain unchanged.

No second Nervus run was started by the ACE team. The focused result
does not qualify Linux or grant reuse of the 14 earlier checkpoints.
The supervisor must evaluate the published revision and environment
before accepting any prior work.

## Published recovery and Forgejo task 604

PR #335 merged as `53e2a8c1746bf0d98f274c7a512eea6b034f1d92`.
Its tree `eb9b621079efe1853ac25cbfab1c037a0b9e3bf8` matches the reviewed
and qualified head `6fad5afab57f4db70fd0386e3939a0c52851bf63`.
The Mac check passed in 667.543 seconds. All four Vitest selections ran
under `10682594accc488c954d27c1925f3663`. The two server shards passed
1,456 and 1,331 cases, the client passed 1,933 and history passed 7.
That gives 4,727 cases in 412 files. Both Playwright shards completed
with 381 passes, one expected skip and zero failures or flaky tests.

The Nervus operator started one Forgejo pilot at 18:59:41 UTC on
2026-12-29 using workflow `c8d0a97fcc63b24ff41f4fe117e8ff423fb563a5`
and image `b63601cdd5b7f2eb49ec75c1611bce21d904b6a1662ad124694cb69060ed3be5`.
The changed environment authorized zero checkpoints from task 592.
The published revision and tree match the pilot reference.

## Forgejo task 604 · verified Vitest results

[Run 7](https://forgejo.tail6c0887.ts.net/mo/nervus-ci-pilot/actions/runs/7)
completed successfully in 28 minutes 41 seconds after approximately
four seconds in the queue. Both installed Full commands exited 0.
The worker used environment
`eedf3d7165cfebe79ead86f966c3a012fd444576cb67e1edc721188928e728f8`
for both passes. The supervisor admitted the second pass after the first
one completed. No deployment was eligible.

| Pass | Wall time | Executed | Reused | Lock wait | Databases removed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cold | 1,292.666 s | 4,727 | 0 | 82 ms | 22 |
| Warm | 410.659 s | 0 | 4,727 | 37 ms | 17 |

| Pass | ACE execution | Native execution |
| --- | --- | --- |
| Cold | `f74a10ac-bec1-443c-b0a7-d743b3395135` | `7f94a8a49a194719a7826068a4b53685` |
| Warm | `7296852e-aeb2-4657-9e08-39ad2c5d59bf` | `807c154237474f5e935fa841971a2b0d` |

The independent readback verified all 1,690 archive checksums, both
native summaries, 31 checkpoint payloads and their source identities.
Both selections matched the required 31 groups. The 412 file paths and
4,727 case titles including multiplicity matched the independent reference.
Every warm decision referenced the cold native run. All 37 publication
and 29 discussion cases passed, with no overlapping PostgreSQL client
use or transport errors. The last observed memory peak was 2,899,185,664
bytes. No OOM was recorded. The runner stopped and removed the container
after successful command exit.

The observed ACE success lines measured 242 and 241 bytes including the
newline. They report one script operation and `0/0` direct tests. Read
native counts from the controller report. The warm pass saved 882.007 s
(68.23%) in this one pair. Discovery consumed 342.125 s (83.31% of warm
time), led by server core unit (56.656 s) and integration (49.168 s).
One shared 22.942 s collection validated the 50 cases in six mini apps.

The Linux job selected Vitest only. Its required script and browser
lists were empty. The same-tree Mac check covered supplemental scripts,
380 Chromium passes, one expected remote AI skip and one WebKit voice
pass with no retries. It reused the unchanged CLI baseline. Linux
evidence for the other obligations and live fallback remains open.
Task 604 verified complete reuse on matching inputs and zero grants
from the invalidated run. Selective recovery after a controlled
interruption on unchanged inputs still has offline evidence only.
