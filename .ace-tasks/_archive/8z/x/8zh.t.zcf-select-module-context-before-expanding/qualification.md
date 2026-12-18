# Stage 1 qualification

This check covers the first part of #324. The project owns the map and approves
the commands it contains. The release work and downstream activation are separate.

## Behavior

- Install the built gems in an empty consumer. Give the site and editor distinct
  sources and commands. The site imports a shared package. The editor consumes
  it only during publication. A normal site change executes only the site's
  command. A preview of the shared contract selects all three and executes none.
  The explicit full preset still contains its unique source.
- Run the same candidates against a separate downstream lockfile in a disposable
  worktree. The mapped site view included the exact page and its design decision.
  The print path included the correct decision and README, excluding a different
  decision with the same numeric prefix. An admin marker and command stayed out.
  Removing a required source produced its exact path before the command ran.
- A public entry point selected its admin consumer via a package manifest.
  A separate declared publication edge selected the site without a package
  dependency. Every advertised link in the sample resolved. An ordinary edit
  inside the package stayed local.

## Output size in one downstream checkout

The table measures file bytes available to an agent, excluding chunk indexes.
No model was called for this measurement. Command results vary with time and
working tree state. The map is a sample, not the downstream project's policy.

| Input | Bytes | What was verified |
| --- | ---: | --- |
| Previous standalone full preset | 388,360 | Two chunks |
| Candidate without map | 388,369 | Same static content |
| Explicit full preset with map | 388,396 | Only command results differed |
| Previous assignment start | 4,290 | Existing base preset remains available |
| Mapped start | 5,893 | Rules, working state and navigation |
| Site UI by module | 13,704 | One expansion, no subsequent file lookup |
| Same view after restart | 13,704 | Byte-identical |
| Same view by changed path | 13,818 | Includes ownership evidence |
| Print edit | 33,507 | Both required documents in one expansion |
| Planning authority | 47,649 | Unchanged |
| Review authority | 47,649 | Unchanged, identical to planning authority |

The mapped start read one required source (5,035 bytes) and one status command.
It read a 1,580-byte map. The site view read three sources (12,677 bytes)
and the status command. Starting from the directory and then requesting the
site takes one additional CLI call and repeats the rules. Start directly with
the known module when possible. The existing assignment base was smaller.
Planning and review still duplicate the complete authority block. This stage
does not change assignment dispatch, review policy or cross-session reuse.

The previously pinned task protocol could not resolve the trial task. The new
set returned the full 1,324-byte specification byte for byte. Restoring the
original environment and removing the map restored the pinned base load.

## Verification and release

Ruby 3.4.8 built the gems. A clean installation and Ruby 3.4.9 downstream used
the same bundle archive. Bundler resolved an isolated copy of the downstream
lock with all constraints enabled. The downstream review gem stayed at 0.62.1.

| Package suite | Passed | Skipped |
| --- | ---: | ---: |
| ace-bundle | 391 | 1 |
| ace-assign | 695 | 3 |
| ace-task | 555 | 2 |
| ace-support-nav | 159 | 0 |
| ace-git | 618 | 0 |
| ace-git-github | 104 | 0 |
| ace-git-forgejo | 198 | 0 |
| ace-support-test-helpers | 104 | 1 |
| ace-coworker | 433 | 0 |

All suites had zero failures and errors. The isolated installed assignment
recovery test (38 assertions) and tmux retained-shell test (8 assertions)
passed separately. The PR recovery test confirmed one write after two
resumptions. The optional native Herdr coordinator flow remains unverified
in this run. No deployment or registry write was part of these tests.

Before release, verify the registry and rebuild from the accepted revision.
The scoped publisher dry run selected nine packages in six waves.

1. ace-support-test-helpers 0.14.8
2. ace-git 0.34.0 and ace-support-nav 0.28.9
3. ace-git-forgejo 0.9.1 and ace-git-github 0.6.0
4. ace-bundle 0.46.0 and ace-task 0.42.0
5. ace-assign 0.74.1
6. ace-coworker 0.10.2

The last package is outside the downstream application.
The bundle and assign releases include the earlier unpublished patches.

After publication, update downstream pins and generated guidance in a separate
review. Keep the map inactive pending project approval. To roll back, remove
the opt-in map, restore the previous lock and matching generated skills, and
repeat the base and task probes. Preserve project-specific overrides.
