---
id: 8zs.t.f1x.f
title: Verify PlayaGo in isolated Forgejo jobs
status: in-progress
priority: medium
created_at: "2026-12-29 10:02:40"
estimate: TBD
dependencies: [8zs.t.f1x.d]
bundle:
  files: [.ace-tasks/8zs.t.f1x-ace-test-selective-execution/contract.md, ace-test-runner/lib/ace/test_runner/models/environment_policy.rb, ace-test-runner/test/feat/installed_runtime_subprocess_test.rb]
tags: [ace-test, selective-testing, playago]
parent: 8zs.t.f1x
needs_review: false
---

# Verify PlayaGo in isolated Forgejo jobs

## Objective

Give the PlayaGo.travel operator a comparable Forgejo result and actionable failure evidence that survives disposable worker cleanup. Keep the existing Mac audit, holds and release authority intact during qualification.

## Behavioral specification

Compare Mac and Linux at the same main revision, baseline and dataseed gitlink. The first pilot at `44971de7` stopped after 25 minutes 10 seconds on two editor timeouts. Its trace omitted a parameter row. The Mac completed in 59 minutes 8 seconds. Compare total duration only when both executions finish.

Preserve the trusted controller's application and independent reference checks. ACE accounts for actual tests while the controller retains installation, audit, builds, smoke checks and cleanup. Keep temporary raw output private and export only approved sanitized diagnostics before destroying the worker.

## Interface contract

The controller selects the pinned toolchain before invoking Bundler on the worker. Use `mise exec -- bundle exec ace-test` in a developer checkout.

The isolated operator job runs `bundle exec ace-test full` under the [shared contract](../contract.md). Report the exact source identities, stage, attempt and status. Every pilot result retains `qualifiesRelease: false`. Neither agent credentials nor live deployment settings enter the test environment.

## Success criteria

- [ ] Use the operator-only manual pilot described by `scripts/verification/forgejo/pilot.yml.example`. Invoke ACE for the pilot’s test obligations inside the existing verification stages. Keep the shared `pinned.py` Mac behavior and stage order unchanged. Prove one execution of each required check. Register no workflow in the source repository.
- [x] Prove frozen-lock installation of Ruby, Bundler and the ACE test group on the Linux image alongside Node 24. Verify Chromium, PostgreSQL, process ownership inspection and MP4 metadata access before loading source.
- [ ] Compare case identities and mandatory steps for SQL, ordinary Vitest, frontend V8, integrations, builds, both smoke checks and independent references. Reconcile platform-specific skips explicitly. Avoid duplicate execution of shared checks.
- [x] An editor failure identifies file, suite, exact parameter, timing and permitted diagnostic rerun. Missing identity or independence prevents case replay. Only an explicit local file or group may then be suggested. Pilot reports cannot authorize local reruns as protected work. No private fixture content reaches Forgejo logs.
- [x] Preserve the audit ledger and holds on success, failed setup, interruption and rollback. Demonstrate reversion to the prior approved invocation without launching another release.

## Vertical slice and resolved questions

**Large subtask.** Deliver an independently reviewable pilot through PlayaGo's sequential worktree and PR process. Change active guidance or gates only after parity and a separate operator decision. No deployment, hold removal or new automated dispatch.

## Verification plan

- Extend `python3 -B scripts/verification/test-forgejo-pilot.py -v` to check source drift, duplicate case IDs, stage execution counts, redaction and missing terminal reports. Verify that the Mac invocation is unchanged.
- Exercise `bundle exec ace-test full` inside an authorized disposable pilot. Compare complete results, timings, queue wait and peak memory to matched Mac evidence.
- Reproduce a parameterized assertion failure (ACE exit 1) and unavailable test infrastructure (ACE exit 2). A separate failed host probe must stop before ACE starts. Verify teardown and absence of release proof in each case.

## Scope and references

Read PlayaGo.travel `docs/runbooks/forgejo-pilot.md`, `docs/runbooks/changed-main-audit.md` and `scripts/verification/{pinned.py,forgejo_pilot.py,forgejo/Dockerfile}`. Inspect the host probes added in `c2de9ebb4` and editor change `875b24c04` merged with PR #729 (`c0baea8e3`).

[Usage scenarios](ux/usage.md)

## Installed pilot implementation evidence

The local PlayaGo task is `8zs.t.iv6`, based on
`c0baea8e36538223b271b47aa6bd0c7f8b93e016` and the workspace integration
`431a4773a00f7bb9faf17185c4840bec3fb70558`. Consumer implementation
commit `43e87ebea` records the route and local tests. The inert workflow example
uses the explicitly admitted route. The project still uses the original
application stage for native coverage, five builds and both smoke checks.
The existing Mac replay and independent references keep their prior owners.

The worker locks `0.29.0.pre.f1x10` and checks its archive against SHA-256
`009448deac08b79dde7ccf9d9fdb7ca7a05980e70acc7cce6ff18ba5540f5beb`.
An offline Linux probe running the installed gem passed separate root-controller
and UID 1001 worker checks. Synthetic receipts returned 0 for all four phases,
1 for the asserted phase prefix, 2 for an inventory mismatch and 130 for
interruption. The project passed 13 local pilot tests and 28 audit tests.
A representative case on PostgreSQL 16 passed with a native SQL receipt
and verified cleanup of its disposable cluster.
The project lock also installed offline on Linux arm64 under UID 1001
with Ruby 3.4.8 and Bundler 2.7.2. All 64 locked archives were available
from the sealed fixture cache. The candidate printed its pinned version
and the lockfile remained byte-identical.

The project worker image and full same-revision Mac and Forgejo comparison
still need qualification. They require a synchronized published revision,
the sealed independent case inventory and the provisioned operator runner.
A local image based on the existing pilot passed all tool probes through
Chromium. Its container policy refused the Bubblewrap network namespace
before the pilot could stage source.

The local pilot branch was rebased onto `d73d2ca7c`. It retains the
upstream Bubblewrap binding for `/dev/null` and the existing Traveler
smoke fix. The 13 pilot tests passed after the rebase, and
`scripts/verification/pinned.py` matches the new baseline byte for byte.
Commit `4af10c264` carries the shared skip policy. A network-disabled
Linux Node 24 fixture verified that the launcher allows the macOS-only
case to be skipped and requires the Linux case when it is selected.

Commit `9d929dd7` adds the operator's independent manifest preparation.
It collects registrations in a clean approved Linux checkout and records
the exact Git and runner identities. The controller checks that the
admitted artifact matches the digest used by the frozen install.
The updated branch passed all 14 local pilot tests and the scoped
TypeScript check. A sandboxed macOS sample reconciled 34 cases across
the four phases, including the three approved editor labels. The
standalone frontend configuration and a prior real PostgreSQL receipt
matched the collected identities. The complete Linux collection and
operator dispatch remain pending.

A controlled native editor run on `9d929dd7` matched all 21 cases
against independently collected registrations. Twenty passed and the
planted `experience/media` failure exported its file, suite, parameter
and duration. The pilot formatter emitted a local file command and kept
the planted diagnostic sentinel in the private report.

An offline Linux capacity fixture used the frozen consumer bundle,
Node 24.22.3 and the current controller at `9d929dd7`. With 9,000
synthetic identities, the installed runner and independent controller
accepted all four phases and 363 expected skips. The sealed job was
3.55 MB, the private report was 4.83 MB and the controller verified
the terminal checkpoint in 0.485 seconds. The failure prefix retained
6,300 identities and left integration pending. A mismatched identity
returned 2, and interruption returned 130. Both produced incomplete
application evidence.

Commit `80c561a5` handles cancellation of the protected worker. An isolated
Linux UID 1001 exercise sent SIGTERM while installed ACE was running a
synthetic native operation. The wrapper exited 130 in 0.41 seconds,
removed its scratch checkout, and left no native process or controller
socket. The root controller received verdict 130 with no case inventory
and the summary kept `qualifiesRelease: false`. All 15 local pilot tests
passed, including a real detached-process regression test. The shared
Mac `pinned.py` matches the baseline byte for byte.

The archived macOS B1 witness from `0b965490` let us check full-volume
scope projection without importing tests again. The pilot converter
kept 7,656 application registrations and left 1,043 independent cases
outside the application phase. The retained scopes were 363 active SQL
cases, 4,189 active and one skipped Node case, 1,437 active frontend
cases, and 1,303 active and 363 skipped integration cases. All 363
normal SQL skips had an active counterpart. The witness omits native
suite and parameter metadata. The manifest generator refused it as
input, and the structural projection used synthetic metadata only.

Commit `e687487c` compares the ordered application receipt with the
canonical release-unit list and offline context. The regression accepts
the exact SQL, full checks, five builds and both smoke phases. It
rejects an unrelated build in place of Admin, a scoped check in place
of the full check, and a smoke from a different context. The focused
installed Node run `b772cb0c` passed 6/6 and all 15 Python pilot tests
passed. Qualification with the actual Linux manifest remains open.

The local operator handoff for `e687487c` includes
`playago-ace-f1x10-frozen-gems.tar.gz`. It contains the byte-identical
Gemfile and lock, the 64 locked Ruby archives, Bundler 2.7.2 and a
checksum manifest. The archive excludes the older candidate used as
a decoy during the Linux pinning test. Its SHA-256 is
`ddd561a7225528b3543d9ecbe06607bfc18c5cf76a23b8ccc5bddbe0a6749135`.

The pilot branch at `2fe33f21` carries the two latest local-adoption
commits for queue guidance and the affected-plan instructions. The
four changed files match the adoption branch. Its frozen lock,
protected application bridge and shared Mac invocation match
`e687487c`. Installed Node run `36a928ff` passed the 21 combined
planner and application cases. Full plan `77c70ffb` lists one protected
application operation, all four case phases and the controller's
separate browser and reference obligations.

## Verified pilot draft

[Draft PR #732](https://github.com/cs3b/st-playago-travel/pull/732) is open
at `63cabd1fd06e9cf862a1a47ffd92b623db13c226` against published main
`d73d2ca7cfe3f61f648c97e8480ddec9192fbfdf`. It includes the local
runner adoption from draft #731 and the protected bridge. The frozen
archive contains the same Gemfile and lock bytes as the draft. All
15 controller tests passed on the draft checkout.

Local app gate job 777 passed 363 SQL cases and recorded one timeout
in an unchanged frontend gallery case. The installed file run
`f5b3ddcd` passed that case in 6.765 seconds. Job 779 reused the
verified SQL receipt on the same candidate and passed 4,190 Node,
1,437 frontend and 1,303 ordinary integration cases. It recorded one
platform skip and 363 ordinary SQL skips. All five builds and both
browser smokes passed. The queue waited 146.932 seconds and the local
gate took 1,781.915 seconds. Assignment `8zsivq` records the successful
gate, the earlier failure and the verified draft identity.

The admitted Linux job, its independent native inventory, and release
qualification still require an operator-approved published revision.

A fresh development bundle check on the draft's exact Gemfile and
lockfile found the prerelease runner unavailable from RubyGems. In an
isolated scratch directory, adding only the checksum-matched runner
to `vendor/cache` made frozen `bundle install` succeed. The lockfile
remained byte-identical and installed ACE reported `0.29.0.pre.f1x10`.
The protected pilot still requires its separate root-owned bundle cache.

## Pilot image and native host regression

[Draft #732](https://github.com/cs3b/st-playago-travel/pull/732) advanced
to `77408935ed4f1a6a2dc858c19ee7a4f0b70df4f6`. The Dockerfile-specific
ignore list had excluded both new ACE worker modules. A network-disabled
BuildKit exercise reproduced the missing input, then copied all five
modules byte for byte after the fix. The local Linux probe image loaded
the modules as UID 1001. The build step also exposes the system tools
that dpkg requires. Its dry run failed without them and passed with the
corrected build path.

The native host check still works with its original three Python files.
The ACE route exits 2 when the protected bridge is missing. Both
regressions failed before the repair. All 17 pilot tests passed after it.
A temporary projection with release work at `8fa20d8d` passed 18 tests.
Applying only the pilot delta on top of #731 produced the exact #732 tree
`da8d5d70b751528fc9a030b5a86a80f387eae53d` without changing either branch.
The Mac controller file `pinned.py` matches main.

Job 779 covers the earlier application candidate `63cabd1f`. The current
draft needs independent review and the final application gate on the
reviewed revision. The isolated copy check does not qualify the operator
image or replace the admitted Linux comparison.

## Controller and diagnostic verification

[Draft #732](https://github.com/cs3b/st-playago-travel/pull/732) at
`ed45935bc970c160fa49ad245397926c6abcaa13` checks that native Vitest
outcomes agree with the phase prefix and the application operation.
The controller reconciles all five checkpoint counts with the native
report. Regression tests reproduced acceptance of a failed case under
a passing verdict, a failed phase with no failed case, and inconsistent
skip and retry counts before the fix. All 22 pilot tests and 28 Mac
audit tests passed. The Mac replay file still matches main.

A network-disabled Linux arm64 fixture exercised the frozen project
bundle and the installed `0.29.0.pre.f1x10` runner. With a controller
umask of `0077`, UID 1001 could read each sealed job at mode `0440`,
owner root and group 1001. Synthetic success, frontend assertion,
changed inventory and interruption returned 0, 1, 2 and 130 respectively.
The assertion left integration pending. The diagnostic included the
approved editor label, duration and a local file command. It omitted
private fixture strings. The command selected exactly one Admin file
and passed 21 cases in 23.75 seconds (run `cafa9c8b-45fd-4427-8cb4-7e8e32d652cf`).

Applying the pilot changes to #731 at `4d57d4d4` in a temporary index
produced the exact #732 tree `5da25f88106537480d6eb3e958f111c1a9d881fe`.
A separate temporary combination with #733 at `8fa20d8d` passed 23 pilot
tests. Neither projection changes the source branches. The final gate,
independent review and the same-revision operator comparison remain open.

## Local image preflight

The tracked Dockerfile at `ed45935b` built on Linux arm64 with a local
Ruby 3.4.8 stage and Bundler 2.7.2. The image ID was
`sha256:1a1458e81487e6eb762c5ed3c3594ce1bdb8db9079487d2890ef4df61d4e1876`.
All five controller modules matched Git. The 588-entry package inventory
had SHA-256 `1b4795a0e562ba3d3bbff28c2eeb1b33de77cf1b9af773945f58c9ebc269b07a`.
UID and GID 1001 passed the Ruby, Bundler, Node 24.22.3, npm 11.6.2,
PostgreSQL 16.16, process, MP4 and Chromium checks. Bubblewrap could
not create an unprivileged network namespace. The host check returned
2 with `qualifiesRelease: false` before staging any project source.
The operator needs an isolated VM that permits this sandbox.

The local projection with the newer #733 at `2f3967b5` also built.
All six Python modules matched that projected tree, and the worker
imported the ACE controller and independent references as UID 1001.
These probes do not authorize a dispatch.

## Terminal report verification

At `d58d63af3f74513cdf931c8de42c5835f11068a2`, PlayaGo draft #732
checks the package run ID and report SHA-256 from the original controller
before exporting results. It requires the fresh case and operation totals
to agree at package and suite level. Before the fix, ten altered summary
variants passed this check. All 25 pilot tests and 28 Mac audit tests
passed after the fix. The Mac replay file stayed byte-identical to main.
A temporary integration with #733 at `617decc7` passed 26 pilot tests.

On Linux arm64 the installed `0.29.0.pre.f1x10` fixture returned 0 for
success, 1 for the editor assertion, 2 for inventory mismatch and 130
for interruption. Changing the native report after acknowledgement and
losing the final controller reply each returned 2 without publishing
case results. This fixture used synthetic inputs and the two controller
modules from the new revision. The rebuilt image matched all five Git
modules and still stopped at the Bubblewrap host check. The admitted
same-revision operator comparison remains open.

## Local checks on the comparison candidate

[PlayaGo #732](https://github.com/cs3b/st-playago-travel/pull/732) at
`1f2f4d60a5be3ba67955cb084dd3cd5e00a80b67` adds the Mac comparison.
The local Linux arm64 image
`sha256:beda77d3fcbced6007ab25910eee5c92a21879b723af159af41dfc43d0b543ee`
matched all five tracked Python modules. UID 1001 verified the tool
versions and fixture probes listed above. Bubblewrap refused the network
namespace before loading source. Separate network-disabled fixtures on
this image installed and checked the frozen bundle with the approved
runner digest, leaving the project lock byte-identical.

Vitest 4.1.12 collected and executed four synthetic editor parameters
on macOS in jsdom. Two assertions failed. The project reporter and
native stage reader produced the frontend results. On Linux the installed
runner processed that receipt with stub SQL and Node phases. Exit 1
left integration pending. The summary preserved the file, suite, duration
and approved `experience/media` label. The unlisted parameter stayed
private. Both diagnostics allowed only the local file command verified
above. No case was independently selectable. A missing dependency
returned 2 without publishing case results.

The pilot CLI exercised ten offline scenarios against temporary Git
repositories and a SQLite audit ledger. For both an audit hold and a
manual hold, success, setup failure, SIGTERM and runner unavailability
left the ledger and hold unchanged. Only a separate invocation without
`--ace` after scratch removal ran the prior application command, once
per rollback. Host and application commands were substitutes. All
attempts kept `qualifiesRelease: false`. The Mac controller and scheduler
match the base revision.

Sandboxed Mac collection found 8,701 registrations, including 1,043
independent cases. An offline projection matched all 7,658 application
registrations and 364 expected skips after applying the two platform
rules. Four altered summaries failed comparison. No application tests
ran during collection. The operator must still exercise the manual job
and compare all stages against a Mac run at the same published inputs.

## Reviewed application and pilot changes

Independent review of [PlayaGo #731](https://github.com/cs3b/st-playago-travel/pull/731)
identified a missing frontend scope for an explicit workspace-wide request.
The corrected head `292d79d442490ff5cedba4069bb1836fb2a6fbaa` passed the
16 focused checks, two Admin cases and three Design cases. The 24 global
plan entries retained their file sets and one coverage operation. The
reviewer accepted the delta.

[PlayaGo #732](https://github.com/cs3b/st-playago-travel/pull/732) includes
that change and two corrections to source verification. The controller
checks the sealed paths, modes and blob contents of both repositories.
It observes tracked writes through delivery and worker validation of
the receipt, then checks the sources before confirming the result.
The worker exports only the snapshot already validated in memory.
The final review of `9b3d17c5664d0e2df6ff473ecb0ba215771a940d`
reported no further findings.

The local manifest included 12,739 tracked entries, including 5,626
dataseed files. Three Linux watch tests passed. The Mac run passed
30 cases and skipped the Linux-only check. Six network-disabled Linux
fixtures used the installed runner and the controller socket. A pass
and an assertion returned 0 and 1. Restored writes in the application,
in dataseed and during receipt delivery each returned 2. A lost
confirmation also returned 2. None of those four attempts exported a
result.

The updated local arm64 image
`sha256:f32e54dc2e05f69ec82ccc5ee7e0c9785a23159163f3b374bd5a2e181c7efb3a`
matched all six Python modules. Bubblewrap still refused the host probe
before source admission. The operator comparison remains open. The
earlier application gates cover their original revisions only.

Both drafts target main. A direct merge of the topic branches conflicts
in `scripts/ace-test-scopes.ts` and `.ace/test-runner/config.yml`.
Applying the 24-path pilot delta to the reviewed #731 tree in an isolated
Git index reproduced the exact #732 tree
`34d468a307bae684e8b143d52f788c3eb2cc431d`. Recheck those identities
before integration.

## First operator run with the ACE bridge

PlayaGo [#731](https://github.com/cs3b/st-playago-travel/pull/731) and
[#732](https://github.com/cs3b/st-playago-travel/pull/732) landed in order
at `3fe4f431d` and `a434c78aa`. Their pre-merge application checks passed.
After the dependency repair in #739, a single private Forgejo job ran
on 31 December 2026 UTC with these inputs.

| Input | Value |
| --- | --- |
| Main | `a0d18ce100d8d1880b7f7a6200c4af06d94fc799` |
| Mac baseline | `c26879263e7159a9ae8958a5c168b97c44f2968c` |
| Dataseed | `dfce5b19cbb87cd9a14ff1a6c7c46481a6ac768c` |
| Runner | `0.29.0.pre.f1x10` |
| Attempt | `5ee1167792ee4af2ad07c1cc4d2bb506` |

The Linux collector registered 7,676 cases across four phases, including
367 expected skips. The operator verified 12,775 Git entries. The job
waited 2 seconds and ran for 69 seconds. Installation, the browser probe
and source admission succeeded. The application returned `incomplete`
with exit 2 before a verified checkpoint. The controller observed a closed
channel. No application case count or reference result can be claimed.
The runner, VM, scratch, operator and staging copies were removed.
The job had no release authority.

A separate input check on the pinned checkout reproduced an ACE blocker.
The old fingerprint rejected the first of five tracked links to directories
inside the repository. The protected suite requires a fingerprint to start
a group. The fix records the link and verifies that the current selection
includes the destination's source entries. A Linux ARM64 fixture with the
same paths and manifests confirmed the failure with the installed f1x10
gem and successful fingerprinting with the local candidate. That check
executed no application tests.

The consumer still pins f1x10. Adoption of a reviewed replacement and a
separately approved pilot with matching Mac evidence remain open. No
comparison of completed runs is available.
