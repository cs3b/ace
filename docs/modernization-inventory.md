# ACE modernization inventory

The first review covered all 52 gemspecs at `59a8db3b1`. The [Application profile](quick-start.md#install) reaches 29 ACE gems including runtime dependencies at that snapshot. The existing application pilot includes those 29 plus five more. The first wave therefore covers 34 distinct gems, including packages unchanged in the most recent release.

This is a planning snapshot. A project's actual bundle can differ by platform, group or version. Use the gems selected for that project when assessing it.

## First wave

Thirty gems have project-facing advice. Each link points to a baseline for the version shown. Its publication version can be later than the snapshot it describes. Consider local overrides and existing decisions before applying any suggestion.

| Gem | Snapshot | Topic |
| --- | --- | --- |
| `ace-bundle` | 0.46.0 | [Keep project context proportional to the task](../ace-bundle/migrations/8zimby-baseline.md) |
| `ace-compressor` | 0.25.5 | [Identify consumers of compressed context](../ace-compressor/migrations/8zimby-baseline.md) |
| `ace-docs` | 0.34.5 | [Make documentation maintenance selective](../ace-docs/migrations/8zimby-baseline.md) |
| `ace-git` | 0.34.0 | [Recover an interrupted draft creation](../ace-git/migrations/8zimby-baseline.md) |
| `ace-git-forgejo` | 0.9.1 | [Use full commit IDs for Forgejo readiness](../ace-git-forgejo/migrations/8zimby-baseline.md) |
| `ace-git-github` | 0.6.0 | [Bind readiness to the reviewed GitHub base](../ace-git-github/migrations/8zimby-baseline.md) |
| `ace-handbook` | 0.37.0 | [Protect local skills when refreshing projections](../ace-handbook/migrations/8zimby-baseline.md) |
| `ace-herdr` | 0.11.3 | [Distinguish agent readiness from task progress](../ace-herdr/migrations/8zimby-baseline.md) |
| `ace-hitl` | 0.28.0 | [Keep unanswered decisions resumable](../ace-hitl/migrations/8zimby-baseline.md) |
| `ace-hitl-contract` | 0.3.0 | [Keep delivery addresses paired](../ace-hitl-contract/migrations/8zimby-baseline.md) |
| `ace-idea` | 0.21.6 | [Preserve the boundary between ideas and tasks](../ace-idea/migrations/8zimby-baseline.md) |
| `ace-llm` | 0.42.0 | [Distinguish provider discovery from execution](../ace-llm/migrations/8zimby-baseline.md) |
| `ace-llm-providers-cli` | 0.36.3 | [Retain deliberate CLI provider overrides](../ace-llm-providers-cli/migrations/8zimby-baseline.md) |
| `ace-retro` | 0.18.8 | [Choose a retrospective template for the source](../ace-retro/migrations/8zimby-baseline.md) |
| `ace-runtime` | 0.4.3 | [Distinguish unknown process state from a stopped worker](../ace-runtime/migrations/8zimby-baseline.md) |
| `ace-search` | 0.26.6 | [Make the search scope match the change](../ace-search/migrations/8zimby-baseline.md) |
| `ace-support-cli` | 0.6.11 | [Keep the selected ACE toolchain across launches](../ace-support-cli/migrations/8zimby-baseline.md) |
| `ace-support-config` | 0.18.4 | [Separate local intent from default drift](../ace-support-config/migrations/8zimby-baseline.md) |
| `ace-support-core` | 0.32.0 | [Keep project rules in starter guidance](../ace-support-core/migrations/8zimby-baseline.md) |
| `ace-support-items` | 0.15.17 | [Account for incomplete item inventories](../ace-support-items/migrations/8zimby-baseline.md) |
| `ace-support-models` | 0.12.4 | [Keep local model choices during catalog refresh](../ace-support-models/migrations/8zimby-baseline.md) |
| `ace-support-nav` | 0.28.9 | [Check local task protocol registrations](../ace-support-nav/migrations/8zimby-baseline.md) |
| `ace-task` | 0.42.0 | [Disambiguate task references in automation](../ace-task/migrations/8zimby-baseline.md) |
| `ace-test` | 0.7.4 | [Keep test skills and executables aligned](../ace-test/migrations/8zimby-baseline.md) |
| `ace-test-runner` | 0.28.3 | [Make fixture dependencies explicit](../ace-test-runner/migrations/8zimby-baseline.md) |

The existing application also uses these five gems.

| Gem | Snapshot | Topic |
| --- | --- | --- |
| `ace-assign` | 0.74.1 | [Recover interrupted assignment steps](../ace-assign/migrations/8zimby-baseline.md) |
| `ace-git-commit` | 0.26.7 | [Separate ordinary commits from Git recovery](../ace-git-commit/migrations/8zimby-baseline.md) |
| `ace-git-worktree` | 0.27.4 | [Separate checkout creation from worker setup](../ace-git-worktree/migrations/8zimby-baseline.md) |
| `ace-review` | 0.62.3 | [Keep review evidence tied to the candidate](../ace-review/migrations/8zimby-baseline.md) |
| `ace-tmux` | 0.19.0 | [Keep shared layouts portable](../ace-tmux/migrations/8zimby-baseline.md) |

[Module context](../ace-bundle/migrations/8zimby-module-context.md) is a separate choice. A project can refresh onboarding and keep its existing presets without activating a map.

## Reviewed with no baseline action

These four dependencies are in both profiles. The changes reviewed here give ordinary consuming projects no separate migration step. Revisit that judgment if a future release changes a project-facing contract or a project uses the underlying API directly.

| Gem | Snapshot | Reason |
| --- | --- | --- |
| `ace-b36ts` | 0.14.11 | The release adjusts packaging and dependency floors. Existing timestamp IDs and the chosen epoch can stay in place. |
| `ace-support-fs` | 0.3.4 | The patch only updates version metadata and the changelog. Earlier test layout changes concern the package itself. |
| `ace-support-markdown` | 0.3.6 | Dependency floors and package tests changed. Existing project Markdown needs no conversion. |
| `ace-support-test-helpers` | 0.14.8 | The stricter provider receipt assertions concern adapter test suites. Ordinary application tests do not implement that contract. |

## Later wave

These 18 gems are outside both pilot sets. The next review can use a consumer of each feature to distinguish useful adoption advice from internal changes.

| Area | Gems | Review focus |
| --- | --- | --- |
| Managed execution | `ace-coworker`, `ace-lab`, `ace-overseer`, `ace-wake` | Runtime selection, worker recovery and observation ownership |
| Harness integrations | `ace-handbook-integration-claude`, `ace-handbook-integration-codex`, `ace-handbook-integration-gemini`, `ace-handbook-integration-opencode`, `ace-handbook-integration-pi` | Local prompts, skill targets and extension ownership |
| Delivery adapters | `ace-hitl-hermes`, `ace-support-mac-clipboard` | Local routing decisions and platform dependencies |
| Development checks | `ace-git-secrets`, `ace-lint`, `ace-test-runner-e2e` | Existing hooks, rule overrides and sandbox configuration |
| Creative and research tools | `ace-demo`, `ace-design`, `ace-prompt-prep`, `ace-sim` | Capture presets, prompt composition and provider selection |
