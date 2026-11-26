Commission (ACE project overseer, Captain goal 8xd.t.w9b.7 — host-authorized bounded recovery, 2026-11-26): work as the ACE worker on task 8yp.t.isu, the confirmed Eyes delegation-gate defect that blocks `ace-overseer work-on` on the deployed runtime (ace-overseer 0.31.5 + ace-wake 0.6.0). This direct Herdr brief is the Captain's authorized exception because work-on is unusable; every other gate stays: reproduce with a failing test first, implement, package suite green through the installed runtime (`ace-test ./ace-overseer …`, `git diff --check`), independent reviewer and integrator legs follow.

OPERATING CONSTRAINTS (read first):
- Your pane's cwd is /lab/ace and its environment carries PROJECT_ROOT_PATH=/lab/ace. ALL work happens in the task worktree /lab/ace/.ace-wt/ace-t.isu (branch isu-ace-overseer-eyes-readiness-gate-…, based on canonical origin/main 12baedeb). Start with `cd /lab/ace/.ace-wt/ace-t.isu` and run every ace command there with `PROJECT_ROOT_PATH=/lab/ace/.ace-wt/ace-t.isu` (e.g. `PROJECT_ROOT_PATH=$PWD ace-assign drive --assignment 8ypkha`); never operate on the main checkout.
- Keep ACE_TOOLCHAIN=installed: installed ace-* commands only, no bin/ace-* or bundle exec.
- Read the task file first: /lab/ace/.ace-wt/ace-t.isu/.ace-tasks/8yp.t.isu-ace-overseer-eyes-readiness-gate/8yp.t.isu-ace-overseer-eyes-readiness-gate-refuses-delegation.s.md (defect analysis, required behaviour, scope, tests, reproduction script under repro/).
- Commit path-scoped with ace-git-commit; no version bump and no gem publication in this leg (publishing follows the merge under the overseer's release leg). No secrets in task text or reports.
- Delivery: push the branch tip non-forced to the fork (`git push fork <sha>:refs/heads/<branch>`) and open a NON-DRAFT PR -> cs3b/ace main on Forgejo (`ace-git pr create --head-repo https://forgejo.tail6c0887.ts.net/lab-builder/ace.git`); record PR number, URL and exact head SHA in the task file and in your completion report. If PR routing misresolves, use explicit fj/git flags; do not re-investigate routing.
- Technical blockers: ace-hitl create (report/question) rather than reopening decisions; then end your turn.
- Report with: PROJECT_ROOT_PATH=/lab/ace/.ace-wt/ace-t.isu ace-coworker report --config /lab/ace/.ace-wt/ace-t.isu/.ace-local/coworker/prepare/worker.yml --assignment 8ypkha

Rendered coworker brief (ace-coworker start):
Coworker brief
  toolchain:         installed
  runtime rule:      keep ACE_TOOLCHAIN=installed; use installed ACE commands and packaged generic instructions, never project binstubs or bundle exec
  project context:   retain domain instructions/tasks/config; source-development launch advice does not select this runtime
  role:              worker
  instructions:      wfi://coworker/worker
  instructions src:  /opt/ace/releases/12baedeb15edce74cf9aaa81380373e610bfd6b7/bundle/ruby/3.4.0/gems/ace-coworker-0.10.1/handbook/workflow-instructions/coworker/worker.wf.md
  start prompt:      Work as the worker on task 8yp.t.isu: drive assignment 8ypkha to a verified change, reporting to the overseer at overseer.
  task:              8yp.t.isu (/lab/ace/.ace-wt/ace-t.isu/.ace-tasks/8yp.t.isu-ace-overseer-eyes-readiness-gate)
  assignment:        drive with --assignment 8ypkha
  assignment state:  paused (0/3 done)
  overseer:          overseer (channel: hitl, delivery: adapter)
  on failure:        report
  report with:      ace-coworker report --config /lab/ace/.ace-wt/ace-t.isu/.ace-local/coworker/prepare/worker.yml --assignment 8ypkha
  project root:      /lab/ace/.ace-wt/ace-t.isu
