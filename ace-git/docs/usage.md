---
doc-type: user
title: ace-git CLI Usage Reference
purpose: Command reference for ace-git
ace-docs:
  last-updated: 2026-03-22
  last-checked: 2026-03-22
---

# ace-git CLI Usage Reference

Reference for `ace-git` commands, options, and configuration.

## Installation

```bash
# In Gemfile
gem 'ace-git'

# Or install directly
gem install ace-git
```

## Command Overview

`ace-git` ships the following commands:

- `diff` for filtered or formatted git diffs
- `status` for repository context and PR activity
- `branch` for current branch and tracking state
- `pr` for the forge-neutral pull request lifecycle (`show`, `create`, `update`, `ready`, `merge`)
- `version` for the installed package version

`ace-git` with no arguments shows help. Git range shorthand such as `HEAD~5..HEAD` routes to `diff`.

## Commands

### `ace-git --help`

Show formatted command help and examples.

```bash
ace-git --help
ace-git -h
```

`ace-git` with no arguments also shows help.

### `ace-git diff [RANGE]`

Generate git diff with configurable filtering and formatting.

```bash
# Smart defaults (unstaged changes OR branch diff)
ace-git diff
ace-git diff --since "7d"

# Specific range
ace-git diff HEAD~10..HEAD
ace-git diff origin/main...HEAD

# Range shorthand (routes to diff)
ace-git HEAD~5..HEAD
ace-git HEAD

# Time-based filtering
ace-git diff --since "1 week ago"
ace-git diff --since "2025-01-01"

# Path filtering (glob patterns)
ace-git diff --paths "lib/**/*.rb" "src/**/*.js"
ace-git diff --exclude "test/**/*" "vendor/**/*"

# Save to file
ace-git diff --output changes.diff
ace-git diff HEAD~5..HEAD --output /tmp/my-changes.diff

# Summary format (human-readable)
ace-git diff --format summary

# Grouped stats format (package/layer grouped)
ace-git diff --format grouped-stats

# Raw unfiltered diff
ace-git diff --raw
```

**Options:**

- `--format, -f` - Output format: `diff` (default), `summary`, `grouped-stats`
- `--since, -s` - Changes since date/duration (e.g., "7d", "1 week ago")
- `--paths, -p` - Include only these glob patterns
- `--exclude, -e` - Exclude these glob patterns
- `--output, -o` - Write diff to file instead of stdout
- `--config, -c` - Load config from specific file
- `--raw` - Raw unfiltered output (no exclusions)

### `ace-git status`

Display comprehensive repository context including current branch, associated PR information, recent commits, and PR activity (merged/open PRs).

```bash
# Full status output (markdown)
ace-git status

# Skip PR lookups (faster, local-only)
ace-git status --no-pr
ace-git status -n

# Control recent commits shown
ace-git status --commits 5    # Show 5 recent commits
ace-git status --commits 0    # Disable recent commits

# JSON output
ace-git status --format json

# Include PR diff in output
ace-git status --with-diff
```

**Options:**

- `--format, -f` - Output format: `markdown` (default), `json`
- `--no-pr, -n` - Skip PR metadata and activity lookups (faster)
- `--commits N` - Number of recent commits to show (default: 3 from config)
- `--with-diff` - Include PR diff in output

**Output includes:**

- Current branch name with git status -sb output
- Remote tracking status (ahead/behind)
- Detected task pattern (from branch name)
- Recent commits (configurable count)
- Associated PR metadata (if found)
- PR activity: recently merged PRs and open PRs

### `ace-git branch`

Display current branch name and remote tracking status.

```bash
ace-git branch
# Output: 140-feature-name (tracking: origin/140-feature-name)

ace-git branch --format json
# Output:
# {
#   "name": "140-feature-name",
#   "detached": false,
#   "tracking": "origin/140-feature-name",
#   "ahead": 2,
#   "behind": 0,
#   "up_to_date": false,
#   "status_description": "2 ahead"
# }
```

**Options:**

- `--format, -f` - Output format: `text` (default), `json`

### `ace-git pr`

Forge-neutral pull request lifecycle over the configured forge servers
(`git.servers`). Every subcommand accepts `--server NAME` / `--default-server`
(mutually exclusive; with neither, the configured repository remote is
resolved) and `--format json`. Server, provider, and the exact head SHA are
part of every result; failures are classified and exit nonzero.

```bash
# Show normalized PR evidence (number, owner/repo#number, or URL)
ace-git pr show 25
ace-git pr show cs3b/ace#25 --with-body --format json
ace-git pr show https://forge.example.com/cs3b/ace/pull/25 --server forgejo-lab

# First attempt only. Create a draft PR for a pushed branch.
# The pushed head SHA is proven against the PR; draft is the default.
ace-git pr create --head feature --base main \
  --expected-head "$(git rev-parse HEAD)" \
  --title "Add feature" --body-file /tmp/body.md --format json

# Fork PRs name the source repository explicitly; the base repository is
# always the selected configured server. No fork inference happens.
ace-git pr create --head feature --head-repo https://forge.example.com/fork/ace \
  --base main --expected-head SHA --title "Fork PR" --draft

# Recover an uncertain create without sending another mutation.
# Use pr show instead if the PR number is known.
ace-git pr reconcile --head feature --head-repo https://forge.example.com/fork/ace \
  --base main --expected-head SHA --format json

# Update title/body after head verification
ace-git pr update 25 --expected-head SHA --title "New title" --body-file /tmp/body.md

# Mark a draft ready (provider capability; unsupported providers fail classified)
ace-git pr ready 25 --expected-head SHA

# GitHub can additionally require the reviewed base branch and commit.
ace-git pr ready 25 --expected-head SHA --base main --expected-base BASE-SHA

# Merge with provider-side expected-head enforcement; no default method
ace-git pr merge 25 --expected-head SHA --method squash
```

**Behavior guarantees:**

- An initial create checks for an existing match first. A single matching open
  draft returns `idempotency: existing`. Multiple matches conflict. An empty
  lookup can trigger a write, so never repeat create after an uncertain response.
- `pr reconcile` makes up to three reads one second apart when the result is
  empty, then reports `unknown_outcome`. It rechecks one exact draft by number.
  Stale or incomplete evidence fails closed. On GitHub, a filtered list reaching
  the 200-result limit is inconclusive. Use `pr show NUMBER --with-body` to
  compare remote content, which recovery never updates.
- GitHub ready checks an open PR and the expected head. Use both base options
  to require the reviewed target. A matching ready PR needs no second write.
  The read after a write must show the same open PR, repositories, refs, head
  and base commits, and an explicit non-draft result. This detects a race
  without undoing a write. Unverified results require inspection by number.

- `merge` requires the provider to enforce `--expected-head` atomically;

  providers without that capability return an unsupported-capability failure
  instead of racing.

- A create request whose outcome is unknown (transport failure after send)

  reports an unknown outcome with the exact identity to reconcile; it never
  retries automatically.

- With `--format json`, a failed operation prints the classified error as

  JSON on stdout (`{"error": {"category": ..., "message": ...}}` -- e.g.
  `expected_head_conflict`, `unsupported_capability`, `unknown_outcome`)
  before the nonzero exit; text mode explains the same failure on stderr.

Provider notes (Forgejo): the delivery lifecycle rides the repository-bound
Forgejo API v1 and requires Forgejo >= 8.0 (probed before mutations; the
provider refuses below the documented capability floor). Drafts use the
forge's WIP-title convention (`draft: true` creates a `WIP:`-prefixed
title; `pr ready` strips it and proves the ready state by read-back).
Same-server fork sources are supported via the declared `--head-repo`
URL; cross-host sources refuse before any mutation.

### `ace-git version`

Print the installed `ace-git` version.

```bash
ace-git version
ace-git --version
```

## Configuration

ace-git uses the ACE configuration cascade:

- **Global config:** `~/.ace/git/config.yml`
- **Project config:** `.ace/git/config.yml`
- **Example config:** `ace-git/.ace-defaults/git/config.yml`

### Example Configuration

```yaml
# .ace/git/config.yml
diff:
  exclude_patterns:
    - "vendor/**/*"
    - "node_modules/**/*"
    - "*.lock"
  exclude_whitespace: true
  exclude_renames: false
  max_lines: 10000
```

### Configuration Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `exclude_patterns` | Array | See below | Glob patterns to exclude from diff |
| `exclude_whitespace` | Boolean | `true` | Ignore whitespace-only changes |
| `exclude_renames` | Boolean | `false` | Exclude renamed files from diff |
| `exclude_moves` | Boolean | `false` | Exclude moved files from diff |
| `max_lines` | Integer | `10000` | Maximum lines in diff output |
| `timeout` | Integer | `30` | Command timeout in seconds |
| `grouped_stats.layers` | Array | `["lib","test","handbook"]` | Preferred layer grouping order |
| `grouped_stats.collapse_above` | Integer | `5` | Collapse markdown groups above this file count |
| `grouped_stats.show_full_tree` | String | `collapsible` | Tree rendering strategy hint |
| `grouped_stats.dotfile_groups` | Array | `[".ace-tasks",".ace"]` | Dot-directories to prioritize in grouping |

**Default exclude_patterns** (from `.ace-defaults/git/config.yml`):

- Lock files: `**/*.lock`, `package-lock.json`, `yarn.lock`, `Gemfile.lock`
- Vendored deps: `vendor/**/*`, `node_modules/**/*`
- Build artifacts: `coverage/**/*`, `dist/**/*`, `build/**/*`, `.cache/**/*`
- Test fixtures: `**/fixtures/**/*`, `**/testdata/**/*`

Note: `test/**/*` and `spec/**/*` are NOT excluded by default - test changes are typically important to review.

## Exit Codes

- `0` - Success
- `1` - Error (configuration error, git error, etc.)

## Testing Contract

`ace-git` uses the `fast` / `feat` / `e2e` model:

- `ace-test ace-git` - default deterministic suite (`test/fast/`)
- `ace-test ace-git feat` - deterministic feature/contract suite (`test/feat/`)
- `ace-test-e2e ace-git` - scenario workflow suite (`test/e2e/`)
- `ace-test ace-git all` - full package suite

## Related Tools

- **ace-git-commit** - Smart git commit generation
- **ace-git-worktree** - Git worktree management
- **ace-bundle** - Load ACE workflow instructions directly
- **ace-nav** - Discover workflow and template protocol paths

## Provider Packages

> **Planned (L5.5):** the forge-neutral worker/integrator role rules and the
> attempt-bound PR delivery workflow are not available yet. The old protected
> `service create|update|ready|merge` receiver handlers are not part of the
> file-based flow and are not a requirement for opening or reviewing a PR.
>
> Use the ordinary `ace-git pr` commands documented above for now; they create
> or reconcile a PR for the pushed branch.

`ace-git` is forge-neutral. It defines the server registry (`Ace::Git::ServerRegistry`),
the provider contract (`Ace::Git::Providers::Base`), and normalized evidence types;
provider packages own all forge CLI behavior:

- **ace-git-github** - GitHub behavior via the `gh` CLI (PR lookups, diffs, issue

  tracking operations). Registers under the `github` provider type.

- **ace-git-forgejo** - Forgejo behavior via the `fj` CLI. Registers under the

  `forgejo` provider type.

Both providers implement the same issue-tracking contract (issue lookup, comment
create/update/delete, label add/remove, state transitions) so task issue
synchronization stays forge-neutral; `ace-task` owns the sync orchestration.

Configure servers in `.ace/git/config.yml` under `git.servers`, then
resolve them by name, by default, or from a git remote URL. Every failure path is
classified (missing CLI, unauthenticated, unreachable, malformed output, object
not found) with no silent fallbacks.


### Formal provider approval

```sh
ace-git pr approve 25 --expected-head FULL_SHA --body-file accepted-review.md --correlation review-123 --server forge --format json
ace-git pr approval 25 --expected-head FULL_SHA --review-id 99 --server forge --format json
```

`approve` publishes an already accepted independent review under the configured
provider identity; it does not invoke a model or decide the review verdict. The
UTF-8 report must be nonempty, contain no reserved approval marker, and fit in
64KiB. The PR must be open, ready and at the full lowercase expected SHA; its
author cannot approve it. GitHub and Forgejo return a verified effective formal
approval, including exact repository/PR/head, reviewer ID/login, review ID/URL,
evidence SHA256, correlation, and `created|existing`. Forgejo additionally checks
official review status. A comment or `pr ready` is a separate operation.

`approval` is read-only and verifies the current effective approval identified by
the numeric provider review ID. Integrators compare its receipt with the accepted
reviewer artifact; they do not mint a substitute review. Existing server selection
and JSON error categories apply. Role instructions confer no provider permission;
credentials remain with the deployment-configured account.

Correlation is scoped to the selected provider/server/repository/PR. Reusing it
with changed visible evidence conflicts. A same-account local per-PR flock serializes all correlations/worktrees
for concurrent publication; this is not a distributed uniqueness service. Provider
visibility may hide another account's pending reviews, and separate hosts do not
share this lock. No success is inferred for invisible evidence. Save the receipt
in the existing review/assignment artifacts; there is no new journal.

After an unknown direct-create outcome, explicitly resume the same publication
to reconcile provider state first. Mutations are never automatically retried.
Changed head, stale/dismissed/nonofficial approval, unavailable evidence or
unsupported capability withholds success rather than using a comment, another
identity, or weaker branch protection. Actual provider/account acceptance remains
a separate deployment proof from deterministic package tests.


Formal approval requires a **dedicated automation reviewer identity and one
writer per actor/repository/PR**, supplied by deployment. All local correlations
share a private per-PR lock in the system temporary directory, independently of
worktree/TMPDIR. Another host or manual client sharing that identity violates
the supported execution contract: neither provider offers a pending-review CAS
through this path. This precondition must be verified before live use; role
instructions and topology discovery do not establish it.

Both adapters directly create approval with the accepted full commit ID.
Forgejo 11+ preserves that explicit ID; its pending-submit route instead rebinds
to current HEAD and is never used. Direct create can reuse pending, so visible
unrelated pending refuses before mutation. A matching, comment-free own pending
can resume through Forgejo's verified direct-create path. Pending with comments
or an unverified safe recovery path (including current GitHub pending recovery)
is retained with an explicit refusal. Lost direct-create replies reconcile the
submitted review, without a second automatic POST. No claim of server-atomic
pending isolation or cross-host mutual exclusion is made.

GitHub actor proof uses authenticated GraphQL viewer login/databaseId under the
same configured PAT, App user or App installation token. REST `/user` is not
used for installation credentials. Unavailable/unverifiable viewer or integration
access refusal is a truthful capability/authentication failure before approval,
never a guessed bot identity, borrowed token or apparent network outage. Live
App/account/public-review proof remains separate from deterministic fixtures.
