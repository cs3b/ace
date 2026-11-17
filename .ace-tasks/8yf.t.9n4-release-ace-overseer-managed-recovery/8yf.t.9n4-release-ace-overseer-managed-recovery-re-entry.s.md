---
id: 8yf.t.9n4
status: pending
priority: high
created_at: "2026-11-16 06:25:41"
estimate: 
dependencies: []
tags: [release, recovery-fix, 8yf.t.3ew, carried-forward]
role: worker
---

# release-ace-overseer-managed-recovery-re-entry-fix-version-bump-gem-publish

## Scope (carried forward from source-accepted commission 8yf.t.3ew)

Release the accepted recovery fix (PR86, merged main 542f925fe88c61514e499aba41127f358dd033c8,
exact approved head 5edb45118f0960235ca8fb56cec21ed7846637fe; source acceptance
/lab/overseer-lab/.ace-tasks/_overseer/ACCEPTANCE-3ew-source.md) per the
standing product workflow — same gate chain as release 8yf.t.7j0 (PR87):

1. SEQUENCING (retained): dispatch only AFTER release PR87 (ace-hitl
   0.28.0, head 92819fee8) merges to main.
2. RELEASE SCOPE (host dependency audit, 2026-11-16, exact-commit
   verified at 542f925fe): the accepted source ALREADY declares the
   complete recovery dependency closure — ace-assign 0.73.4 (floor
   ~>0.70, >=0.73.4), ace-coworker 0.10.1 (overseer floor >=0.10.1),
   ace-overseer 0.31.3. Measured publication state: published latest are
   assign 0.73.3 / coworker 0.10.0 / overseer 0.31.2 — all three
   recovery versions UNPUBLISHED. Release must publish exactly these
   three already-bumped versions built from accepted source — NO extra
   version bump is assumed or needed. ace-lab NOT in scope (published
   0.16.3 = installed; source 0.16.2 older — not a downgrade).
   ace-hitl 0.28.0 remains release 7j0's separate scope.
3. Worker: build release artifacts for the three packages from accepted
   source (542f925fe) on a fresh worktree; release PR only if repo
   bookkeeping (e.g. changelog consolidation) is still required — if
   the source needs no change, record that receipt instead of a
   synthetic PR; via fork (lab-builder/ace) for any push.
3b. ACE-LAB SOURCE-GRAPH DIVERGENCE (host audit correction, direct
   git-show, independently re-verified): f39 SOURCE ace-lab is 0.16.3
   (installed bundle carries ace-lab-0.16.3), while accepted recovery
   542f925fe AND privacy candidate 92819fee8 sources both show 0.16.2 —
   the 0.16.3 bump is NOT on the accepted main line. Published gem
   0.16.3 exists. Disposition: preserve published/installed 0.16.3; NO
   blind downgrade; ace-lab stays OUT of the recovery publication set.
   Release provenance must record the divergence (source commit,
   per-package versions, ace-lab note). The FINAL SOURCE FREEZE before
   successor acceptance must reconcile the ace-lab line (land the 0.16.3
   source on main with provenance, or successor re-bump with provenance)
   — explicit remaining gate, decided at freeze time, no mutation now.
4. Reviewer: full 3/2/10 rounds, executed pristine baseline comparison,
   fresh formal exact-head approval binding the measured PR head.
5. Integrator: exact-head merge gate (provider enforcement), durable
   evidence, outside project chain.
6. Publisher: gem push continuation with a FRESH Captain OTP routed to
   this publisher step only (never to dead worker panes); durable
   release receipt.
7. Post-publish: deployed-runtime proof remains the explicit final gate
   (original 8yf.t.1al recovery gate stays OPEN until actual deployed
   managed re-entry is proven).

## Preserved bindings

- 8yf5ht allocation binding: separate open acceptance gate (unchanged).
- No gem publication or deployed recovery may be inferred from source
  acceptance or merge receipts alone.
- ACE_TOOLCHAIN=installed; no operational gem installs by workers;
  fork-credentialed pushes only via worker role; reviewer cs3b/ace-scoped.
- Source acceptance record (read-only input):
  /lab/overseer-lab/.ace-tasks/_overseer/ACCEPTANCE-3ew-source.md
