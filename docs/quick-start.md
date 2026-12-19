# Quick Start

By the end of this walkthrough you will have captured an idea, turned it into a task spec, prepared and driven an implement-to-PR pipeline in an isolated worktree, and understood how to customize every part of it. Total time: about 15 minutes of reading, then one command to start real work.

## Install

Ruby 3.2+ required.

Choose one setup path:

- **Application (recommended default):** equips the core primitives plus standard capability skills (`ace-idea`, `ace-search`, `ace-docs`, `ace-hitl`, `ace-retro`, `ace-test`). Recommended for most users building or extending apps.
- **Minimal:** enough for task specs, context loading, provider access, root `AGENTS.md`, and the default `.agents/skills/` projection.
- **Full-stack:** includes assign/overseer/review/tmux/test/docs/retro/demo/git workflows.

### What this will create

Before setup commands run, expect:

- `.ace/` config overrides when project-local config is synced
- Root **`AGENTS.md`** (primary agent instructions) plus `docs/tools.md` for expanded guidance when you sync `ace-support-core` (existing user-maintained content is preserved)
- Default generated agent skills in **`.agents/skills/`**
- `Gemfile` and `Gemfile.lock` dependency updates

Optional harness-native trees (`.claude/skills/`, `.codex/skills/`, …) and `ace-handbook-integration-*` packages are covered separately in [Agent Harnesses](agent-harnesses.md)—they are not part of the default path.

### 1. Add the ACE tools you need

Minimal path:

```bash
bundle add --group "development, test" \
  ace-task ace-bundle ace-handbook ace-llm ace-llm-providers-cli
```

Application path (Recommended):

```bash
bundle add --group "development, test" \
  ace-task ace-idea \
  ace-bundle ace-handbook ace-search ace-docs \
  ace-hitl ace-retro ace-test ace-test-runner \
  ace-llm ace-llm-providers-cli
```

*Note on testing:* The `ace-test` package provides the agent skill surface and workflows, while `ace-test-runner` provides the actual `ace-test` and `ace-test-suite` binaries. Both must be installed together on the application path to avoid "can't find executable" errors.

Full-stack path:

```bash
bundle add --group "development, test" \
  ace-idea ace-task ace-sim \
  ace-overseer ace-assign ace-git-worktree ace-tmux \
  ace-bundle ace-handbook ace-search ace-docs ace-llm ace-llm-providers-cli \
  ace-review ace-lint ace-hitl ace-test ace-test-runner ace-test-runner-e2e ace-retro ace-demo \
  ace-git-commit ace-git-secrets ace-git
```

If you install only the minimal path, advanced workflow commands (like `ace-idea create`) in this walkthrough may be unavailable until you add the appropriate capability gems. In particular, `ace-git-commit` is part of the full-stack path, so the first-commit flow below includes a plain `git commit` fallback for minimal installs.

### 2. Install gems

```bash
bundle install
```

### 3. Sync CLI provider config (`ace-config` comes from `ace-support-config`, not a separate gem)

```bash
bundle exec ace-config sync ace-llm-providers-cli
```

### 4. Seed root agent guidance (`AGENTS.md`)

Sync `ace-support-core` project-root templates so the repository has primary agent instructions:

```bash
bundle exec ace-config sync ace-support-core
```

This creates compact root **`AGENTS.md`** (main instruction file) plus `docs/tools.md` for longer day-to-day guidance. If a `CLAUDE.md` starter is generated, it is a thin pointer to `AGENTS.md`, not a parallel primary guide. Expanded practices live in [`docs/tools.md#agent-engineering-practices`](tools.md#agent-engineering-practices).

Use `bundle exec ace-config sync ace-support-core --force` to refresh generated starter content.

Use `bundle exec` for this repo-local setup path so the copied commands run against the ACE gems installed in the current project instead of any global executable that may be older or configured differently. If you intentionally use binstubs, shell wrappers, or global installs, bare `ace-*` commands remain an advanced option.

Most ACE tools run from packaged `.ace-defaults`; sync additional package config only when you want project-local overrides.

### 5. Sync handbook skills to `.agents/skills/`

```bash
bundle exec ace-handbook sync
```

Full sync projects registered skills to **`.agents/skills/`**. A fresh project can have no registered sources. To install just the [ACE update skill](modernization.md) from the active bundle, run this after setup.

```bash
bundle exec ace-handbook sync --skill as-ace-modernize
```

In an existing project with custom skills, prefer the targeted command. Full sync prunes unregistered skills. See [source registration](../ace-handbook/docs/usage.md) to retain this skill during future full syncs.

### 6. Verify setup, providers, and project context

```bash
bundle exec ace-idea --help
bundle exec ace-search --version
bundle exec ace-test --version
bundle exec ace-test-suite --version
bundle exec ace-llm --list-providers
bundle exec ace-config doctor
bundle exec ace-bundle project
```

Treat these commands as separate checks with different purposes:

- `bundle exec ace-llm --list-providers` is the canonical provider discovery command for repo-local setup. It lists
  available providers and setup hints, but it does not prove your configured ACE roles can execute prompts.
- `bundle exec ace-config doctor` is the readiness check for the quick-start path. It validates generated local
  artifacts, ignored `.ace-local/` output, provider package availability, config hygiene, and provider execution
  readiness. Use `bundle exec ace-config doctor --no-probe` if you want to skip live provider probes during setup.
- `bundle exec ace-bundle project` confirms project context loading once setup is ready.

If CLI providers are unavailable in `--list-providers`, verify `ace-llm-providers-cli` is in your install list.
Missing credentials or local CLI account access should be treated as provider readiness issues, not ACE install
corruption. API-only usage remains valid even when unrelated CLI providers are inactive.

Default readiness does **not** require harness-native skill trees. If you need Claude/Codex/etc. projections, see [Agent Harnesses](agent-harnesses.md).

### 7. Optional assignment sanity check in plain projects

```bash
bundle exec ace-assign create --preset work-on-task --task <taskref>
```

If `bundle install` fails right after a large ACE release, run:

```bash
bundle install --full-index
```

Then return to normal `bundle install` once RubyGems propagation catches up.

### 8. First commit after setup

For the initial ACE setup snapshot, prefer a deterministic first commit before relying on provider-backed message
generation.

If you installed the full-stack path, use:

```bash
bundle exec ace-git-commit --only-staged --no-split -m "chore: set up ace tooling"
```

If you installed only the minimal path, use plain Git instead:

```bash
git commit -m "chore: set up ace tooling"
```

If you want to preview the LLM-backed path after readiness is confirmed, add the full-stack packages first, then run:

```bash
bundle exec ace-git-commit --dry-run -i "set up ace tooling"
```

Use this first-commit guidance when setup files are already staged or when a prior LLM-backed attempt failed after
staging. Check the current state with:

```bash
git status
```

Why this combination is recommended for the first setup commit:

- `--only-staged` commits the current index only, so unrelated unstaged changes stay out of the setup snapshot.
- `--no-split` forces one setup commit even if ACE detects multiple configuration scopes across root files and
  generated agent assets.
- `-m` bypasses LLM-backed message generation entirely, which keeps the first setup commit unblocked while provider
  readiness is still being verified.

Once `bundle exec ace-config doctor` passes, LLM-backed commit generation becomes an optional next step rather than a
setup prerequisite.

## 1. Capture an idea

```bash
ace-idea create "Add retry logic to webhook delivery" --tags reliability,webhooks
```

This creates a markdown file in `.ace-ideas/`:

```
.ace-ideas/8r2f4-add-retry-logic-to-webhook-delivery/
  8r2f4-add-retry-logic-to-webhook-delivery.idea.s.md
```

The file has YAML front matter (id, status, tags, timestamps) and a markdown body. Edit it directly — it's just a file in your repo.

```bash
ace-idea list                              # list all ideas
ace-idea list --in next --status pending   # filter by location and status
ace-idea show 8r2f4                        # show one idea
ace-idea update 8r2f4 --move-to next       # move between buckets
```

Idea locations: root scope is the virtual `next` queue; `_maybe/`, `_review/`, and `_archive/` are physical folders.

## 2. Draft a task from the idea

In Claude Code:

```
/as-task-draft
```

Or from the terminal:

```bash
ace-task create "Implement webhook retry with exponential backoff" \
  --tags reliability,webhooks \
  --priority high
```

This creates a task spec in `.ace-tasks/`:

```
.ace-tasks/8r/3/8r3.t.0k7-implement-webhook-retry-with-exponential-backoff/
  8r3.t.0k7-implement-webhook-retry-with-exponential-backoff.s.md
```

The spec file includes front matter (id, status, priority, dependencies) and structured sections:

- **Behavioral Specification** — what the feature does, expected behavior, success criteria
- **Scope of Work** — deliverables, affected packages
- **Verification Plan** — `fast` tests, `feat` tests, failure scenarios

Break large tasks into subtasks:

```bash
ace-task create "Add retry queue data model" --child-of 8r3
ace-task create "Implement backoff calculator" --child-of 8r3
```

```bash
ace-task list                      # list all tasks
ace-task show 8r3                  # show task details
ace-task show 8r3 --content        # show raw spec content
```

## 3. Review the spec

In Claude Code:

```
/as-task-review
```

This validates the spec for completeness, surfaces gaps in the behavioral specification, and flags missing success criteria or test scenarios.

Generate an implementation plan:

```
/as-task-plan
```

## 4. Run it in a worktree

The current lab is file-based: state owners and the exact local command order
(project task → plan → worktree → assignment → drive → tests/review → HITL
blockers → commit/PR → done) are documented in [Lab Flow](lab-flow.md). The
walkthrough below shows the orchestrated convenience path.

```bash
ace-overseer work-on -t 8r3
```

This does three things:

1. **Creates an isolated worktree** via `ace-git-worktree` — a separate checkout so your main branch stays clean
2. **Opens a terminal window** via the selected transport (`ace-tmux` or `ace-herdr`) — a dedicated session for the task
3. **Prepares an assignment** via `ace-assign` — expands the `work-on-task` preset into concrete steps under `.ace-local/assign/`

The assignment is prepared, not auto-started. Inside the terminal session, run `/as-assign-drive` in Claude Code (or the equivalent skill in your harness) to execute each prepared step.

Check on active worktrees:

```bash
ace-overseer status    # list active task worktrees
ace-overseer prune     # clean up finished worktrees
```

## 5. What happens inside the pipeline

The `work-on-task` preset ([source](../ace-assign/.ace-defaults/assign/presets/work-on-task.yml)) defines the step sequence. Here is what each phase does:

### Implement

- **onboard** (000) -- Load project context via `wfi://onboard`. Orients the agent on repo structure, conventions, and the task spec.
- **batch-tasks / work-on-{task}** (010) -- For each task in the batch, fork a sub-agent context and run `wfi://task/work`. This is where the actual code gets written; the batch parent auto-completes when all children are done.

### Verify and release

- **verify-test-suite** (012) -- Run `wfi://assign/verify-test-suite` across affected packages. Skipped for docs-only changes.
- **release-minor** (020) -- Bump versions and update package and root CHANGELOGs for modified packages only. Publishing remains a separate operation.
- **update-docs** (025) -- Run `wfi://docs/update` when public contracts changed.

### Ship

- **create-pr** (030) -- Create a draft pull request summarizing all tasks in the batch. The draft is marked ready only after the review completion rule is met.

### Review

- **review-pr** (170) -- Follow `wfi://review/pr`: at least 3 completed review rounds, the last 2 without confirmed P0/P1 findings. The reviewer fixes concrete defects, records rounds and dispositions, and commits do not reset the counters.
- **update-pr-desc** (180) -- Update the PR description with the final diff summary.
- **mark-pr-ready** (190) -- After review and required tests pass on the exact head, mark the draft PR ready.

### Finalize

- **reorganize-commits** (130) -- Rewrite history to group changes by concern (one commit per logical change).
- **push-to-remote** (140) -- Force-push (with lease) the cleaned-up history.
- **record-demo** (145) -- Record and attach a demo when the task has a demo scenario and VHS/FFmpeg are available; otherwise the step is skipped.
- **mark-tasks-done** (155) -- Mark completed tasks done and archive them.
- **create-retro** (160) -- Generate a retrospective capturing what went well and what to improve.

Other presets are available for different workflows: `fix-bug`, `quick-implement`, `release-only`, and `work-on-docs`.

## 6. The protocol system

ACE organizes all content — workflows, guides, templates, prompts, skills — through a protocol system. Each protocol maps to a file type:

| Protocol | Extension | Purpose | Example |
|----------|-----------|---------|---------|
| `wfi://` | `.wf.md` | Workflow instructions | `wfi://task/work` |
| `guide://` | `.g.md` | Guides and references | `guide://changelog` |
| `tmpl://` | `.template.md` | Templates | `tmpl://test-report` |
| `prompt://` | `.md` | LLM prompts | `prompt://git-commit.system` |
| `skill://` | `SKILL.md` | Agent skills | `skill://as-release` |

Each package ships content in its `handbook/` directory:

```
ace-review/
  handbook/
    workflow-instructions/review/
      run.wf.md
      apply-feedback.wf.md
    guides/
      review-presets.g.md
    skills/as-review-pr/
      SKILL.md
```

Load any resource:

```bash
ace-bundle wfi://task/work       # load a workflow
ace-bundle guide://changelog     # load a guide
```

Discover what's available:

```bash
ace-nav list 'wfi://*'           # list all workflows
ace-nav list 'guide://*'         # list all guides
ace-nav sources                  # show where resources come from
```

The nav system resolves protocols by scanning registered sources in priority order. When multiple packages provide the same protocol resource, the highest-priority source wins.

## 7. Customization

ACE uses a three-level configuration cascade. Higher levels override lower ones:

```
Gem defaults            (lowest priority)
  └─ User overrides     (~/.ace/, ~/.ace-handbook/)
       └─ Project       (.ace/, .ace-handbook/)    (highest priority)
```

### Override a commit prompt

Create a project-level prompt that replaces the gem default:

```bash
mkdir -p .ace-handbook/prompts
cat > .ace-handbook/prompts/git-commit.system.md << 'EOF'
You are a commit message generator.
Always use conventional commits format.
EOF
```

### Override config

Change settings for this project:

```bash
mkdir -p .ace/git
cat > .ace/git/commit.yml << 'EOF'
max_subject_length: 72
body_wrap: 80
EOF
```

### Verify cascade with public commands

Confirm the project overrides are visible without internal Ruby probing:

```bash
ace-config diff --file .ace/git/commit.yml
ace-bundle prompt://git-commit.system
```

### Add a custom workflow

Create a project-specific workflow that's immediately available as `wfi://deploy`:

```bash
mkdir -p .ace-handbook/workflow-instructions
cat > .ace-handbook/workflow-instructions/deploy.wf.md << 'EOF'
# Deploy Workflow

## Steps
1. Run the test suite
2. Build the container image
3. Push to registry
4. Update the deployment manifest
EOF
```

### Agent platform skills

Skills project to `.agents/skills/` by default via `ace-handbook sync`. For optional harness-native projections and `ace-handbook-integration-*` packages, see [Agent Harnesses](agent-harnesses.md).

## Next steps

- [Architecture](architecture.md) — how packages fit together and the ATOM pattern
- [Tools Reference](tools.md) — full command inventory for all 40+ packages
- [Agent Harnesses](agent-harnesses.md) — optional Claude/Codex/etc. skill projections
- `ace-bundle project` — load the complete project context bundle
- `ace-nav sources` — see all registered content sources
