---
doc-type: workflow
title: Update a pull request
purpose: Update the exact forge-neutral PR and record current delivery evidence
---

# Update a pull request

## Goal

Update the recorded PR description for the current candidate and preserve provider identity through readiness and integration handoff.

## Prerequisites

An assignment with a recorded PR, or an explicit local PR scope. Reuse the original forge selection and complete fork/canonical provenance; changed configuration or identity is a conflict. A new committed candidate, including task-only changes, requires renewed tests and independent review.

## Steps

1. Inspect the committed changes and accepted test/review evidence. Prepare the final description with the concrete behavior, executed test results, independent verdict, and actual limitations. Save it as a local file; do not put credentials or terminal dumps in the assignment report.
2. Update the PR with the configured forge command:

   ```sh
   ace-git pr update IDENTIFIER --server NAME --expected-head CANDIDATE-SHA --body-file DESCRIPTION --format json
   ```

   Use the retained default/remote selection instead of `--server NAME` when applicable. In this repository invoke the source `bin/ace-git` entrypoint.
3. After an interrupted update, read the exact remote title and body with `ace-git pr show IDENTIFIER --server NAME --with-body --format json`. Compare both with the prepared content. Identical values confirm the update. A missing field or an unreadable response leaves it unresolved. A retry is a new write and requires a confirmed difference on the same head.
4. Mark ready only after tests and independent review pass on the exact head and applicable base. Record that evidence. On GitHub, supply the reviewed base branch and commit together.

   ```sh
   ace-git pr ready IDENTIFIER --server NAME --expected-head CANDIDATE-SHA --base BASE-REF --expected-base BASE-SHA --format json
   ```

   On Forgejo, verify the applicable base separately and use `pr ready` with `--expected-head` only. Missing, stale, or self-approved evidence cannot authorize readiness. Red CI alone does not veto valid executed tests and review.

   Require a fresh read of the same open PR, repositories, branches and commit with `draft: false`. GitHub skips a write for an already-ready match and checks the base before and after a transition. A race can be detected but cannot be undone by this read. If confirmation fails, report what was observed and check by number before taking further action. Never claim readiness from a successful write alone.
5. Merge is a separate authorized operation for the exact candidate. The authorized executor runs:

   ```sh
   ace-git pr merge IDENTIFIER --server NAME --expected-head CANDIDATE-SHA --method METHOD --format json
   ```

   with the retained selection (or `--default-server`, otherwise remote resolution). Both the expected SHA and the authorized squash/merge/rebase method are required; there is no default method. Credentials or caller assertions grant no permission.
6. An unknown merge remains an unresolved effect. Inspect the authoritative selected remote and the actual executor evidence; never retry blindly. Changed head or scope blocks acceptance. Merge does not authorize publication, deployment or synchronization.

## Success criteria

The exact remote outcome and the locally recorded evidence agree. Real artifacts, current executed tests and an independent verdict gate completion. Preserve unresolved history and distinguish the candidate head from evidence commits.
