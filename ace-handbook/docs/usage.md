---
doc-type: user
title: Ace::Handbook Usage Reference
purpose: Practical command reference for ace-handbook workflows
ace-docs:
  last-updated: '2026-04-13'
  last-checked: '2026-04-13'
---

# ace-handbook Usage Reference

`ace-handbook` is a workflow package. Use `ace-nav` for discovery/resolution and `ace-bundle` to load executable workflow instructions.

## Discover workflows with `ace-nav`

```bash
ace-nav list 'wfi://handbook/*'
ace-nav resolve wfi://handbook/manage-guides
ace-nav resolve wfi://handbook/review-workflows
ace-nav list 'guide://*'
ace-nav list 'cookbook://*'
ace-nav resolve cookbook://setup-starting-an-astro-project-with-ace
ace-nav list 'tmpl://*'
ace-nav list 'skill://*'

```

Use discovery when you need available paths or exact protocol references.

For `cookbook://` discovery, wildcard listings now deduplicate overlapping source registrations by canonical file
path. If the same cookbook is exposed through multiple sources, `ace-nav list 'cookbook://*'` returns one entry for
that file and keeps the highest-priority source ordering.

## Project handbook extensions (`.ace-handbook/`)

For ordinary projects (outside the ACE monorepo), use `.ace-handbook/` as the canonical root for project-specific
handbook assets:

```text
.ace-handbook/
  workflow-instructions/
  cookbooks/
  guides/
  templates/
  skills/
```

Typical setup:

```bash
mkdir -p .ace-handbook/workflow-instructions/handbook
mkdir -p .ace-handbook/cookbooks
mkdir -p .ace-handbook/guides
mkdir -p .ace-handbook/templates
mkdir -p .ace-handbook/skills
```

Protocol resolution (`wfi://`, `guide://`, `tmpl://`, `skill://`) uses the merged project context, so these
project paths are discovered alongside installed package handbooks.

## Load workflows with `ace-bundle`

```bash
ace-bundle wfi://handbook/init-project
ace-bundle wfi://handbook/manage-guides
ace-bundle wfi://handbook/manage-cookbooks
ace-bundle wfi://handbook/review-guides
ace-bundle wfi://handbook/review-cookbooks
ace-bundle wfi://handbook/manage-workflows
ace-bundle wfi://handbook/review-workflows
ace-bundle wfi://handbook/manage-agents
ace-bundle wfi://handbook/update-docs

```

Use bundle output as source-of-truth instructions.

## Test Commands

Use the package test contract:

```bash
ace-test ace-handbook
ace-test ace-handbook feat
ace-test ace-handbook all
ace-test-e2e ace-handbook

```

Notes:

- `ace-test ace-handbook` targets deterministic tests in `test/fast`.
- `ace-test ace-handbook feat` is only needed when feature-layer deterministic tests exist in `test/feat`.
- `ace-test-e2e ace-handbook` is reserved for scenario workflows in `test/e2e`.

## Workflow command matrix

| Protocol | Typical use |
| --- | --- |
| `wfi://handbook/init-project` | Initialize handbook project structure |
| `wfi://handbook/manage-guides` | Author/update guide files |
| `wfi://handbook/manage-cookbooks` | Author/update cookbook files |
| `wfi://handbook/review-guides` | Validate guide quality and standards |
| `wfi://handbook/review-cookbooks` | Validate cookbook quality and standards |
| `wfi://handbook/manage-workflows` | Author/update workflow instructions |
| `wfi://handbook/review-workflows` | Validate workflow quality |
| `wfi://handbook/manage-agents` | Manage `.ag.md` agent definitions |
| `wfi://handbook/update-docs` | Refresh package docs from implementation state |
| `wfi://handbook/parallel-research` | Coordinate parallel research flows |
| `wfi://handbook/synthesize-research` | Merge parallel findings |
| `wfi://handbook/perform-delivery` | Drive delivery orchestration |

## Demo workflow assets

Create and record terminal demo assets:

```bash
ace-demo create ace-handbook-getting-started --desc "Show handbook workflow discovery" -- "ace-nav resolve wfi://handbook/manage-guides"
ace-demo record ace-handbook/docs/demo/ace-handbook-getting-started.tape --output ace-handbook/docs/demo/ace-handbook-getting-started.gif

```

## Add one skill to an existing project

After updating the project's ACE gems, an agent can read the packaged modernization instructions immediately and
install just that skill for future sessions.

```bash
bundle exec ace-config modernize skill
bundle exec ace-handbook sync --skill as-ace-modernize
```

`--skill NAME` checks registered sources first, then looks for that name in active gems. It adds a missing
`.agents/skills/NAME/SKILL.md` and reports any differing local copy. It leaves existing files, other skills,
prompts and extensions alone. Use `--provider` to choose another supported destination.

Full sync still prunes skills outside the registered inventory. For projects that run full sync, register the
desired source under `.ace/nav/protocols/skill-sources/`. For example, `modernize.yml` can select only this skill.

```yaml
name: ace-handbook
type: gem
config:
  relative_path: handbook/skills/as-ace-modernize
  pattern: SKILL.md
```

## Sync completeness and rerun guidance

`ace-handbook sync` prints projection counts and inventory source counts. By default it writes `.agents/skills/`.
The default `agents` projection is the neutral ACE skill surface: common workflow skills that target the legacy full
provider set (`claude`, `codex`, `gemini`, `opencode`, `pi`) are included there based on their canonical target
declaration, even when the corresponding provider integration manifests are not installed. Projects do not need to
restore provider-native folders such as `.codex/skills/` to receive these skills. Use `--provider` when a harness needs
its native tree. If sync
reports only one source (for example `ace-handbook`), you may have synced before installing the full ACE stack. After
installing additional packages, rerun:

```bash
ace-handbook sync
ace-handbook sync --provider codex
ace-handbook status --provider codex --format json
```

`ace-handbook status` also reports neutral-projection coverage. For the `agents` provider, table output includes
`POLICY` and `EXCLUDED` columns, while JSON includes `projection_policy`, `excluded_count`, and `policy_reason`.
`projection_policy: complete` means every canonical skill is in the effective default projection. When provider-specific
targeting intentionally narrows the neutral projection, status reports `projection_policy: curated`, the excluded count,
and the reason instead of presenting the file-level projection as a complete canonical mirror.

Unknown provider IDs are a public error contract and should fail with a non-zero exit plus an `Unknown provider: ...`
message:

```bash
ace-handbook status --provider definitely-not-a-provider
```

## Notes

- Keep command invocations direct (`ace-*`) without shell post-processing.
- Treat loaded workflow bundles as canonical instructions.
- Keep README concise and move detailed reference content into `ace-handbook/docs/`.
- For multi-package releases, use `wfi://release/rubygems-publish` to publish, then run `ace-test-e2e ace-monorepo-e2e TS-MONO-001` to record the propagation proof result (`SAFE`, `LAG_DETECTED`, or `METADATA_BROKEN`) with mitigation guidance when lag is detected.
- See `ace-handbook/docs/release-rubygems-proof.md` for the proof contract consumed by onboarding docs.
