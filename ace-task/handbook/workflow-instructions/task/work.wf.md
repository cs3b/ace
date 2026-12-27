---
name: task-work
description: Execute task implementation against behavioral spec using pre-loaded plan
allowed-tools: Bash, Read, Write
assign:
  sub-steps:
  - onboard-base
  - task-load
  - work-on-task
  - pre-commit-review
  - verify-test
  - release-minor
  - create-retro
  context: fork
doc-type: workflow
purpose: Execute task implementation from plan with quality gates
ace-docs:
  last-updated: '2026-12-19'
---

# Work on Task

## Start State

You have context sources already loaded from prior sub-steps:
- **Project** (`project-base`) — vision, architecture, CLI tools, conventions, and repo-level onboarding context
- **Task** (`ace-bundle task://<ref>`) — behavioral spec, success criteria, interface contract
- **Plan** — derived inline in this session (same-agent planning; see below) from the task spec and the approved plan file the task names, when it names one
- **Pre-commit review** runs after implementation and before verification when enabled
- **Verification** runs in-tree per-package only via `verify-test` before subtree release; no full suite is executed at this level

### Same-Agent Inline Planning

Plan in this session, yourself. There is no external planner and no planning
command: never run a plan generator and never start another model or session
to plan for you — the project model policy refuses both before any model call.

Before expanding a pending task's legacy bundle, inspect its raw spec under
project access rules. Keep explicit requirements and return incidental
full-project presets to task preparation. Preserve independent review.
On resume reuse the current inline plan. Never overwrite an approved plan.

1. Read the task spec (`ace-bundle task://<ref>`). When the task names an
   approved plan file, read that file directly and follow it.
2. Otherwise derive the implementation checklist here: concrete steps with
   `path:line` anchors, dependencies between steps, per-step verification
   commands, and any behavioral gap in the spec. Write it into the task
   folder (for example `<task>/implementation-plan.md`) so it survives the
   session and later steps can read it.
3. When implementation reveals the spec is materially wrong, stale, or
   missing an adoption path, stop and either update the spec or add a
   follow-up task before continuing.

## Primary Directive

Work through the plan checklist, step by step:
1. Mark task in-progress: `ace-task update <ref> --set status=in-progress`
2. For each plan step: implement → verify → commit → mark corresponding task checkbox done
   - Plan steps include `path:line` anchors to spec sections — when satisfied, mark the corresponding Success Criteria or Deliverables checkbox as `[x]`
3. Leave task in-progress for final delivery: `ace-task update <ref> --set status=in-progress` (final delivery step is sole owner of `done` and archive)

### When changing an ACE gem

Could an existing project benefit from doing something after the update?
If so, include a short `migrations/<b36ts>-<topic>.md` (draft with `ace-config modernize new GEM TOPIC`) in the gem in this PR.
Follow an existing tip for the YAML header (`id`, `revision`, `introduced_in`,
`published_in`, `title`). Describe when the suggestion helps and what the
project could change, leaving adoption to the project. Give independent tips
separate files. If there is no useful advice, skip this without recording anything.

## Principles

**Spec adherence:**
- Success Criteria are acceptance tests — every criterion must pass before done
- Interface Contract defines inputs, outputs, and boundaries — don't invent outside it
- If the spec says X, implement X — don't gold-plate, don't simplify away requirements
- If spec and plan conflict, spec wins — the plan is a HOW, not a WHAT
- If the spec is ambiguous or incomplete: stop and ask, don't assume
- If runtime work materially changes a promised public contract (flags, naming, fallback behavior, proof surface, ownership boundary), do not silently drift. Update the task/spec or create a follow-up task before release or demo cleanup.
- If implementation reveals the plan targets only a symptom/consumer package for a shared primitive, stop and re-plan at the owner layer before editing. The owner layer is the package that creates, names, persists, routes, or navigates the primitive; adapters and consumers should reuse owner APIs instead of duplicating policy.

**Prior implementation awareness:**
- Before creating new modules, search for existing implementations of the same concern
- If a sibling task produced prototype or exploratory code, refactor and promote it rather than creating parallel "production" versions
- Check dependency task reports and the task folder for prior work artifacts
- When plan file paths point to locations where code already exists, integrate rather than duplicate

**Execution discipline:**
- Commit incrementally — one logical step per commit, use `ace-git-commit`
- Test after every change — run `ace-test`; don't accumulate untested code
- If a test fails: fix it before moving to the next step
- If a test failure is undiagnosable after one attempt: stop and report

**Diagnostic reruns and contract corrections:**
- Before rerunning a failure, state the hypothesis and the observation that will distinguish it. Verify the runner's actual selected tests/count, effective configuration path and seed from its report or a narrow configuration probe; command arguments alone are not proof that options reached the child.
- Resolve configuration against the runner's actual working directory. If it changes directories, use a verified absolute path. A reproduction with a different seed or zero selected tests does not satisfy the intended check.
- Add bounded diagnostics at the failing boundary before repeating an opaque failure. Preserve earlier failures and distinguish product fixes, fixture corrections and diagnostic-only changes; do not rerun merely to obtain green output or silently increase deadlines.
- Poll an owned live test handle to its terminal result. Quiet output is not a reason to start a duplicate run. After a meaningful fix or new hypothesis, rerun only the affected checks, then broaden when integration risk requires it.
- When a contract changes, revise its current authoritative spec and consumer obligations together. Keep superseded decisions in history rather than leaving competing current addenda. A partial source commit cannot close an unverified acceptance criterion.

**Task lifecycle:**
- `draft` status: warn the user that the spec hasn't been reviewed, then continue only with explicit confirmation. In unattended/fork contexts where interactive confirmation is not possible, proceed after marking in-progress -- the assignment creation layer is responsible for blocking draft tasks before they reach this point.
- Mark in-progress before first change, done after last verification
- Never modify task frontmatter directly -- use `ace-task update <ref> --set key=value`
- If implementation reveals the reviewed draft structure is materially wrong, update the affected task specs or add follow-up tasks before continuing with misleading assumptions.

## Code Conventions

- Follow established project patterns -- don't introduce new abstractions or styles
- 2-space indentation (Ruby); keep lines under 120 characters
- Write tests for all new logic; run `ace-test` before committing

## Task Folder

**Documents:** Task-specific docs (reports, findings, usage docs) go in the task folder -- never in the project root.

**Codemods** (scripts that transform files): create in `{task-folder}/codemods/`, never in `bin/`

**Temporary files**: create in the system temp directory (`/tmp/`), never in the project root or task folder

## Done

All plan steps checked, all success criteria pass:

1. **Verify working tree is clean** -- no uncommitted changes:
   ```bash
   git status --short
   ```
   If dirty, commit remaining changes with `ace-git-commit` before proceeding.

2. Keep task status as in-progress (final delivery owns marking status=done):
   ```bash
   ace-task update <ref> --set status=in-progress
   ```
