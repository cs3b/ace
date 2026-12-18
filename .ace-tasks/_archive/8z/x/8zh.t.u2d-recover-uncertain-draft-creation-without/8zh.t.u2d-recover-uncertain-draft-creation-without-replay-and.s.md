---
id: 8zh.t.u2d
status: done
priority: medium
created_at: "2026-12-18 20:02:39"
estimate:
dependencies: []
tags: [ace-git, ace-git-github]
---

# Recover uncertain draft creation without replay and verify ready readback

## Outcome

After a connection drops during draft creation, an operator can find the exact
draft without risking a duplicate. A successful GitHub ready receipt proves the
same open PR, head and base survived the transition and the PR is no longer a draft.

## Contract and implementation checklist

- [x] Use the selected server and the existing read-only reconciliation API. Add
  `ace-git pr reconcile --head REF --base REF --expected-head SHA [--head-repo URL]`.
  Read a known PR by number. If discovery is empty, bound the read retries.
  Never create or update from recovery. Fail on missing, conflicting, stale,
  unavailable, or incomplete evidence. Show the observed identity and state.
- [x] Verify GitHub create receipts and reject incomplete lookups. Keep the
  initial create distinct from recovery. Verify ready before and after the
  transition including the applicable base. An exact already-ready PR
  requires zero writes. Treat unproven effects as uncertain.
- [x] Correct the canonical recovery instructions. Preserve server selection,
  provider ownership, review policy and merge authorization. No new persistent
  store, change to release policy, merge or publication.
- [x] Exercise the CLI and shared contracts with local fixtures using ace-test.
  Count writes for a lost reply, delayed visibility, two resumptions, stale or
  ambiguous results, unavailable reads, already-ready and still-draft responses.
  Check Forgejo parity. Build isolated baseline and candidate packages in
  temporary repositories and prove removing registration breaks recovery.
  Repeat with read-only data from an independent consumer PR. Keep actual
  provider writes out of failure simulations. Record limitations separately.

## Verification

Compared `253cce0cf` and `b2066b8f7` with Ruby 3.4.8, one disposable Git
repository per revision, separate homes and gem stores, and the same scripted
GitHub responses. Both builds resolved the executable and provider from
`<store>/gems/ace-git-0.33.0/exe/ace-git` and
`<store>/gems/ace-git-github-0.5.0/lib/ace/git/github/provider.rb`.
These are local builds of the recorded commits. No release was published.

| Case | Baseline | Candidate |
|---|---|---|
| Initial draft | One create | One create |
| Lost response, one empty read, then two recoveries | Recovery unavailable | One create across all three sessions, same draft twice |
| Ready still reports draft | Succeeded incorrectly | Reported unknown outcome and observed draft |
| Repeat ready | Two writes | One write, then one read |
| Sanitized independent open draft | Read by number | Same identity by number and reconciliation, zero writes |

With the candidate, a stale reviewed base prevented a ready write. Removing
the installed recovery command registration failed before any provider call.
Restoring it returned the matching draft. The tests simulate timing and
transport failures. Post-write verification detects a race and cannot undo it.

Executed `ace-test all` for ace-git (618 cases) and ace-git-github (103).
The shared ready receipt assertion failed against the former GitHub fixture
and originally passed against Forgejo without a provider change (197 cases).
Independent review then found a difference on invalid input. A new shared
test reproduced a Forgejo read on a short SHA. Both providers now reject it
before any read. The new contract case brings the GitHub and Forgejo suite
counts to 104 and 198 respectively.
The helper package had one skipped Git mock fixture among 105 cases. Loading
the ACE core dependency explicitly and running all 105 in direct mode passed
without skips.
Independent assessment and delivery status belong to the PR workflow.
