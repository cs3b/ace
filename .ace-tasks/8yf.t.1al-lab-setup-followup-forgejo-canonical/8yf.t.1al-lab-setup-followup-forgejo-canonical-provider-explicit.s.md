---
id: 8yf.t.1al
status: in-progress
priority: high
created_at: "2026-11-16 00:51:47"
estimate: 1d
dependencies: []
tags: [forgejo, config, git, hitl, lab-upgrade]
roles: [worker, reviewer, integrator]
worktree:
  branch: 1al-lab-setup-followup-forgejo-canonical-provider-explicit-push-fork-policy-retire-native-routejson
  path: .ace-wt/ace-t.1al
  created_at: "2026-11-16 00:52:34"
  updated_at: "2026-11-16 00:52:34"
  target_branch: main
---

# Lab setup followup: Forgejo canonical provider, explicit-push fork policy, retire native-route.json

Commission routed by the ACE project overseer under the Lab coordinator's
continuation order (Captain/host authority). Delegation chain: worker
implements → reviewer is the independent verifier (product review, PR gates)
→ integrator runs the merge gate. ACE_TOOLCHAIN=installed throughout.

## Outcomes (WHAT)

1. **Forgejo provider canonical/default.** Server registry (owner:
   `.ace/git/config.yml` `git.servers`) gains the Forgejo server:
   provider `forgejo`, repo `cs3b/ace`, host `forgejo.tail6c0887.ts.net`,
   marked `default: true` so default `--pr` resolution uses it. The existing
   `github-cs3b` entry is RETAINED with `default: false` (GitHub nondefault).
2. **Fork policy: explicit pushes only.** Worker fork `lab-builder/ace` is
   selected as the push target for EXPLICIT pushes; automatic task
   push/upstream/PR creation is DISABLED in project config. The worker
   discovers the owner config location via `ace-config list` / `ace-config
   diff` and gem example configs, and records the chosen location in the
   report.
3. **Preservation constraints (hard).** Do not modify Gemfile/Gemfile.lock
   (project development dependencies stay as-is); do not stash/reset/commit
   pre-existing dirty work; do not touch linked worktrees (including
   `.ace-wt/8xs-overseer-start`); no operational gem installs by any role;
   never substitute host or source toolchains for the installed runtime.
4. **Retire tracked `.ace/hitl/native-route.json`.** YAML/native-sync
   evidence is ALREADY satisfied (both projects' YAML Hermes sync clean; Lab
   acceptance report `8yf0rm` natively auto-delivered/imported). Remove the
   file and every code/config reference to it (worker greps for
   `native-route` across gems and `.ace/`), with executed tests proving the
   retirement. This is a product change: path-scoped commits, PR, independent
   review verdict, formal approval, integrator merge gate on current HEAD.

## Acceptance checks (evidence required)

1. Registry diff shows forgejo default + github-cs3b retained nondefault; a
   read-only resolution check (`ace-git status --no-pr` or equivalent owner
   command) evidences the forgejo default without live pushes.
2. Fork-policy config diff shows explicit-push fork `lab-builder/ace` and
   automatic task push/upstream/PR disabled; report names the exact config
   keys.
3. `git status` before/after: pre-existing dirty work and worktree list
   unchanged (except this task's own paths); Gemfile.lock byte-identical.
4. `native-route.json` gone from index and worktree; zero remaining
   references; `ace-test` / `ace-test-suite` executed green on the candidate
   HEAD; PR open with review verdict + formal approval; integrator gate
   recorded (ace-coworker gate) before merge.
5. Role delegation evidenced: per-role assignment + pane session records +
   reports delivered through native HITL (assignment/attempt identities in
   the manager task); panes closed after acceptance.
6. No secrets in task text, briefs, or reports; credentials only via scoped
   session environment.

## Out of scope

- The deferred standing-wake slice (`8xr.t.9o9`) and its manager task remain
  untouched.
- No new server credentials, no runtime changes, no worktree cleanup.
