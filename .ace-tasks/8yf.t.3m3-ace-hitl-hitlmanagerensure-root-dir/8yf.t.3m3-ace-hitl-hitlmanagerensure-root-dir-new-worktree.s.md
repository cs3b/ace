---
id: 8yf.t.3m3
status: in-progress
priority: high
created_at: "2026-11-16 02:40"
estimate: 0.5d
dependencies: []
tags: [ace-hitl, privacy, defect, permissions]
roles: [worker, reviewer, integrator]
worktree:
  branch: 3m3-ace-hitl-hitlmanagerensurerootdir-new-worktree-hitl-event-roots-created-world-traversable-0755-must-be-private-0700-at-creation-time
  path: .ace-wt/ace-t.3m3
  created_at: "2026-11-16 02:25:23"
  updated_at: "2026-11-16 02:25:23"
  target_branch: main
---

# ace-hitl HitlManager.ensure_root_dir: new-worktree HITL event roots created world-traversable 0755 — must be private 0700 at creation time

Bounded package-repair commission (root completion-audit finding; routed by
the Lab coordinator). Generic implementation defect = ACE product work via the
overseer delegation chain; normal PR/approval/integrator gates; the host
installs the reviewed published result when needed.

## Finding (root audit evidence)

`HitlManager.ensure_root_dir` uses `mkdir_p`, so new-worktree HITL event roots
are created uid1000 mode **0755** (world-traversable). Root audit observed:
`/lab/overseer-lab/.ace-wt/t.380/.ace-local/hitl` and
`/lab/overseer-lab/.ace-wt/t.380-proof/.ace-local/hitl` were 0755 at audit.
(The coordinator has since chmod'd those existing trees 0700 as a bounded
domain correction; delivered records untouched.)

## Required outcome

`ensure_root_dir` creation semantics must produce PRIVATE **0700** event roots
— creation-time mode, not post-hoc fixes — preserving all existing
guard/privacy semantics; NO behavior change for already-private roots.

## Acceptance (evidence required)

1. Regression test: fresh worktree event-root creation via ensure_root_dir
   asserts mode 0700 (creation-time, not chmod-after).
2. Already-private roots: unchanged behavior (no recursion, no content
   changes, no mode flips on roots that are already private).
3. Existing guard/privacy semantics preserved (full suite executed per
   project contract on the candidate; no green full-suite claims beyond the
   executed scope).
4. Path-scoped commits; PR with independent review verdict + formal approval;
   integrator merge gate. The host installs the reviewed published result
   when needed (report any host-owned step explicitly).

## Constraints

- Actual worker + independent verifier via the overseer delegation chain;
  scoped session credentials; ACE_TOOLCHAIN=installed for supervision.
- No secrets in task text/reports; no host/source toolchain substitution.
- Locate the owner file via the HitlManager source (ace-hitl gem/workspace);
  keep the change minimal and semantics-preserving.
