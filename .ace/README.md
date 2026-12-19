# ACE Configuration Directory

This directory contains the project-owned configuration for the ACE (Agentic
Coding Environment) development system. Files here are tracked in Git; machine
or user overrides live under `~/.ace/`.

The canonical state-owner map and local flow are in
[docs/lab-flow.md](../docs/lab-flow.md). This directory holds configuration
only; it is not a state store.

## Directory Structure

```
.ace/
├── assign/                # ace-assign (config.yml)
├── bundle/                # ace-bundle (config.yml, presets/)
├── core/                  # ace-support-core (settings.yml)
├── demo/                  # ace-demo (fixtures/, tapes/)
├── docs/                  # ace-docs
├── e2e-runner/            # ace-test-runner-e2e
├── git/                   # ace-git, ace-git-commit, ace-git-worktree
├── git-secrets/           # ace-git-secrets (config.yml, gitleaks.toml)
├── handbook/              # ace-handbook (sync providers)
├── lint/                  # ace-lint (kramdown.yml)
├── llm/                   # ace-llm (providers/, presets/)
├── nav/                   # ace-nav (protocols/)
├── prompt-prep/           # ace-prompt-prep
├── review/                # ace-review (config.yml, presets/)
├── task/                  # ace-task (config.yml; task root and special folders)
├── test/                  # ace-test-runner (runner.yml, suite.yml)
└── tmux/                  # ace-tmux (panes/, windows/)
```

## State owners (not config)

Task and workflow state is never stored in `.ace/`. The owners are:

| Information | Write location | Owner |
|---|---|---|
| Project task specs and progress | `.ace-tasks/` | `ace-task` |
| Private overseer task list | `.ace-tasks/_overseer/` (gitignored) | overseer via `ace-task list --in _overseer` |
| Assignment plan and step reports | `.ace-local/assign/` | `ace-assign` |
| Coworker run configuration (L3) | `.ace-local/coworker/` | reserved in L3 |
| HITL agent events | `.ace-local/hitl/` | `ace-hitl` |
| Project task worktree | `.ace-wt/<task>/` | `ace-git-worktree` |

The lab does not add a journal, queue engine, authority/admission layer,
listener/daemon, topology registry, or extra state cache. tmux, Herdr, and
Hermes are transports only.

## Configuration Cascade

Configuration resolves with nearest-wins precedence:

1. CLI flags for this invocation
2. Project `.ace/` (this directory, committed)
3. User `~/.ace/`
4. Gem `.ace-defaults/` (shipped defaults)
5. Environment variables `ACE_NAMESPACE_KEY` override all

```ruby
resolver = Ace::Support::Config.create
config = resolver.resolve_namespace("git", filename: "commit")
```

Hashes deep-merge down the cascade; arrays are replaced by the nearer tier
(`merge_strategy: :replace`). A project role list is an array, so it
overrides the gem-default and user lists completely. Separately,
`llm/providers/*.yml` files are replaced wholesale by the nearer tier.

```bash
# Example: project override for commit generation
# .ace/git/commit.yml
model: "role:commit"
```

## Model policy

Captain 8zhsjs (2026-12-18): every ACE role, every nested independent review
and every startup selection in this project runs **Pi `zai/glm-5.4` with
thinking `medium` requested** (Pi maps medium to high as the effective
level). Only. There is no alternate model and no fallback to another
provider.

The policy lives in versioned project configuration:

| Setting | File | Resolves to |
|---|---|---|
| The policy itself: the one model every selection may resolve to, and inline planning | `llm/config.yml` | `policy.model: pi:zai/glm-5.4`, `policy.planning: inline` |
| Every `llm.roles.*` role (one candidate each, no chain) | `llm/config.yml` | `pi:zai/glm-5.4:medium` (`@ro` for review/planning, `@yolo` for execution, no preset for utility) |
| Active providers / fallback | `llm/config.yml` | `providers.active: [pi]`, `fallback.enabled: false` |
| Pi model list and `pi`/`glm` aliases | `llm/providers/pi.yml` | `zai/glm-5.4` |
| Reviewer position in every preset, feedback synthesis | `review/config.yml`, `review/presets/*.yml` | `role:review-default`, `role:review-synthesizer` |
| Overseer start profile (`start.profile: overseer-default` and the profile itself) | `overseer/config.yml` | `harness: pi`, `model: zai/glm-5.4`, `thinking: medium` |
| Forked assignment driver | `assign/config.yml` | `role:assign-executor` |
| tmux work-on-task driver pane | `tmux/panes/work-on-task-driver.yml` | `ace-llm role:assign-executor …` |
| E2E runner/verifier/reporter | `e2e-runner/config.yml` | `role:e2e-runner`, `role:e2e-verifier`, `role:e2e-reporter` |
| Commit, prompt enhancement, docs analysis, task doctor/planner | `git/commit.yml`, `prompt-prep/config.yml`, `docs/config.yml`, `task/config.yml` | `role:commit`, `role:prompt-enhance`, `role:docs-analysis`, `role:doctor`, `role:planner` |

Nested selections (an `ace-review` round spawned by a reviewer session, the
feedback synthesis, an `ace-assign fork-run` driver, a tmux pane) resolve
through the same roles at invocation time, so they inherit the policy even
when the calling session was started differently. Role names that other
packages still reference (`review-codex`, `review-astra`, `review-claude`,
`review-gemini`, `e2e-executor`, the `_utility`/`_assign-worker` anchors)
point at the same single target: no role name can select another provider.
A failing Pi call fails the round (the orchestrator does not retry the same
model); the failure surfaces to the caller and it never downgrades.

### Process enforcement (Captain 8zhsjs/8zilvs, 2026-12-19)

`llm.policy` makes the order executable: the tool that selects a model
refuses a non-compliant selection before any provider request or subprocess,
so a caller that selects wrongly (or a branch that predates the policy) cannot
start another model:

| Owner | Refuses, before any model call |
|---|---|
| ace-llm (`QueryInterface`, hence every `ace-llm`/`ace-review`/`ace-task doctor`/`ace-git-commit` call) | a selector — or any role fallback candidate — that resolves to another provider or model; any query while fallback is enabled (configuration, `ACE_LLM_FALLBACK_ENABLED`, or a per-call `fallback:` override) |
| `ace-task plan` | the command itself under `planning: inline`; agents plan inline in their own session and read the plan the task names |
| `ace-assign fork-run` | a provider that is not the policy model; forking a planner subtree (`as-task-plan`, `wfi://task/plan`) under inline planning |
| ace-overseer executor launches (worker, reviewer, integrator, bootstrap-worker, bootstrap-verifier; first launch, dead-executor resume and terminal replacement) | a checkout whose `llm` configuration is not exactly the policy (every role one policy-model candidate, Pi the only active provider, no fallback, policy declared) and a resolved launch model that differs from the policy model |

Each refusal names `llm.policy` and the configuration file it read, so the
fix is a reviewed change to the versioned policy, never a host edit. Only the
offending call is held; the calling session continues.

Still host-owned and outside the project cascade: the installed session
runtime that starts Pi sessions (`/etc/lab/ace-lab/install.yml` →
`session_runtime`) — its model is verified against the policy at every
executor launch — the toolchain and transport the host selects
(`ACE_TOOLCHAIN`, `ACE_RUNTIME` / `--runtime`), and the overseer start scope
and start instructions (`start.scope`, `start.instructions`). Per-invocation
CLI flags and the `ACE_LLM_PROVIDERS_ACTIVE` / `ACE_LLM_FALLBACK_ENABLED`
environment overrides are refusals under the policy, not exemptions.

### Startup selection under a conflicting user tier

`overseer/config.yml` names the start profile (`start.profile:
overseer-default`) and defines it; it sets no start scope, no start
instructions, no runtime and no toolchain (decision 8zhvql32: those belong
to the host). Naming the profile is what keeps the startup selection on the
policy under a conflicting user tier (host 8zhwek): the project tier sits
above `~/.ace/`, so a user tier that edits `overseer-default` cannot change
its harness, model or thinking, and a user tier that names another profile
in its own `start.profile` loses to the project value. Without the key the
first-run bootstrap (or the user tier) selected whatever profile it named —
a synthetic `user-local` profile resolved to another model.

With the installed ace-overseer 0.31.6 any `start` key selects the explicit
start path: `start.scope` and `start.instructions` come from the host tier
(`~/.ace/overseer/config.yml`), `--scope` must agree with that scope or the
start refuses explicitly, and a start from a checkout whose host declares no
scope refuses with `start section key 'scope' is required` instead of
selecting a model — a safe refusal, not a fallback. Declare the host scope
at the host tier to proceed.

`ace-monorepo-e2e/test/fast/startup_profile_policy_test.rb` proves the
effective selection with the installed `ace-overseer start --dry-run` in
an isolated checkout under a conflicting named user profile: the selected
profile is `overseer-default`, the foreground plan's Pi argv carries
`--model zai/glm-5.4 --thinking medium`, host transport/toolchain values
pass through untouched, and the no-host-scope start refuses explicitly.

### Readback

Run from any checkout with the installed ACE gems on `GEM_PATH` to see what
each role and nested selection resolves to (the reviewer runs this
independently):

```bash
GEM_HOME="$ACE_GEMSET" GEM_PATH="$ACE_GEMSET" ruby -e '   # ACE_GEMSET = installed bundle/ruby/<version>
  require "ace/llm"; require "ace/review"
  parser = Ace::LLM::Molecules::ProviderModelParser.new
  cfg = Ace::LLM.configuration
  cfg.roles.each { |name, _| parsed = parser.parse("role:#{name}"); puts "#{name}: #{parsed} fallbacks=#{Array(parsed.role_fallbacks)}" }
  puts "active=#{cfg.active_provider_names} fallback=#{cfg.get("llm.fallback.enabled")}"
  Ace::Review::Molecules::PresetManager.new(project_root: Dir.pwd).resolve_preset("code-valid")[:models].each { |m| puts "code-valid: #{m} -> #{parser.parse(m)}" }
'
```

Expected: every line resolves to `pi:zai/glm-5.4:medium…` with
`fallbacks=[]`, `active=["pi"]`, `fallback=false`. The same expectation is
enforced by `ace-monorepo-e2e/test/fast/project_model_policy_test.rb`
(`ace-test ace-monorepo-e2e all`), which also plants a conflicting
`~/.ace/` user tier to prove the project tier wins.

## Namespace Conventions

Each `ace-*` gem owns its configuration namespace under `.ace/<namespace>/`.
Overrides are explicit; there is no hidden per-gem fallback file.

| Gem | Namespace | Main file(s) |
|---|---|---|
| ace-support-core | `core/` | `settings.yml` |
| ace-assign | `assign/` | `config.yml` |
| ace-bundle | `bundle/` | `config.yml`, `presets/` |
| ace-demo | `demo/` | `fixtures/`, `tapes/` |
| ace-docs | `docs/` | `config.yml` |
| ace-git | `git/` | `config.yml`, `commit.yml`, `worktree.yml` |
| ace-git-secrets | `git-secrets/` | `config.yml`, `gitleaks.toml` |
| ace-handbook | `handbook/` | `config.yml` |
| ace-lint | `lint/` | `kramdown.yml` |
| ace-llm | `llm/` | `config.yml`, `providers/`, `presets/` |
| ace-nav | `nav/` | `protocols/` |
| ace-prompt-prep | `prompt-prep/` | `config.yml` |
| ace-review | `review/` | `config.yml`, `presets/` |
| ace-task | `task/` | `config.yml` |
| ace-test-runner | `test/` | `runner.yml`, `suite.yml` |
| ace-test-runner-e2e | `e2e-runner/` | `config.yml` |
| ace-tmux | `tmux/` | `panes/`, `windows/` |

## Task root and the private `_overseer` folder

`ace-task` roots tasks at `root_dir` in `.ace/task/config.yml` (`.ace-tasks/`):

```yaml
task:
  root_dir: .ace-tasks
```

The private overseer list is an ordinary folder inside that same task tree:
`.ace-tasks/_overseer/`. The lab prepares the folder and its `.gitignore`
entry; `ace-task` treats it like any other existing folder and has no
overseer-specific behavior:

- `ace-task list --in _overseer` lists private tasks; the default `ace-task
  list` is the ordinary root view.
- `ace-task` derives tracking behavior from Git's ignore rules for the actual
  path: `--git-commit` is refused for Git-ignored tasks, and completed ignored
  tasks are neither auto-archived nor moved by `doctor --auto-fix`.

## Usage

```bash
bin/ace-task status            # project task view (.ace-tasks/)
bin/ace-task list --in _overseer
bin/ace-assign status          # assignment plan (.ace-local/assign/)
bin/ace-review --help          # review config and presets
bin/ace-test-suite             # root suite configuration
```

## Best practices

1. Keep project configuration in version control.
2. Document custom settings inline in the YAML file.
3. Start minimal; override only what differs from shipped defaults.
4. Verify changes with a dry-run option where available.
5. Do not mix namespaces or put task/HITL/assignment state in `.ace/`.
6. Select models through `llm.roles` only; never pin a provider or model in
   another namespace (see [Model policy](#model-policy)).
