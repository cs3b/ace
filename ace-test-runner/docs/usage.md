---
doc-type: user
title: Ace::TestRunner Usage Reference
purpose: Complete CLI reference for ace-test and ace-test-suite
ace-docs:
  last-updated: 2026-12-29
  last-checked: 2026-12-29
---

# ace-test Usage Reference

`ace-test` executes package tests. `ace-test-suite` runs monorepo-wide suite definitions.

## `ace-test`

```bash
ace-test [PACKAGE] [TARGET] [options] [files...]
```

- `PACKAGE` accepts a name such as `ace-bundle` or `@demo/editor`, or a package path.
- `TARGET` defaults to `fast`. Use `--list` to find available targets.
- File arguments narrow the selected scope. Use paths relative to the selected package and add a line where the engine supports exact selection.

File arguments narrow the chosen target. Without an explicit target, a file must belong to Fast.
Use `ace-test <package> feat path/to/test.rb` for a file admitted by Feat.

The Ruby default `fast` target includes every `test/fast/**/*_test.rb`,
including category directories and `test/fast/edge`, plus the existing
legacy category paths. Ruby `all` adds feature and legacy edge tests.
JavaScript package scopes follow their declarations. Overlapping patterns
execute each selected file once. After a fail-fast stop, reports identify
the groups that started and any pending scope.

### Repository and package selection

`ace-test` runs repository-wide Fast from the root or a nested directory. It uses
the packages in `.ace/test/suite.yml`. A standalone project uses its own Fast
targets. Specify `ace-test <package>` for just one package. Use `--package NAME`
and `--target NAME` when their names collide.

`--list` writes an inventory of packages, available targets and modules.
`--plan` writes the selected files, target cost and configured package limit.
Neither loads test files. The command prints the path to the inventory or plan.

A package may declare a module in its runner configuration. The glob list
includes the module and its required shared contracts.

```yaml
modules:
  editor:
    - test/fast/editor/**/*_test.rb
    - test/fast/contracts/editor_test.rb
```

Use `ace-test fast --module editor` to select this scope. For an integration-only
suite entry set `fast: false`, give a `fast_skip_reason`, and optionally declare
a `fast_skip_target` when the explicit target differs from `feat`.

### Global and execution options

- `-f`, `--format FORMAT` (`compact`, `progress`, `progress-file`, `json`)
- `--report-dir DIR`: root directory for saved reports
- `--save-reports`: persist full reports (default: true)
- `--fail-fast`: stop on first failure
- `--fix-deprecations`: patch deprecated test patterns when possible
- `--filter PATTERN`: run tests matching a name pattern
- `-g`, `--target TARGET` selects an explicit target from `--list`
- `--color` / `--no-color`
- `-c`, `--config-path FILE`: explicit configuration file
- `--timeout SEC`: positive execution timeout in seconds. A suite applies it to each package, subject to any shorter configured deadline. Parallel runs stay within the project worker limit.
- `--max-display N`: max failures shown
- `--profile [N]`: show N slowest tests
- `--parallel`: run tests in parallel
- `--per-file`: execute each test file separately
- `--direct`: run in-process executor
- `--subprocess`: run in isolated subprocess mode
- `--ris`, `--run-in-sequence`: run targets in sequence
- `--risb`, `--run-in-single-batch`: run all tests in one batch
- `--set-default-rake`: set `ace-test` as default rake test command
- `--unset-default-rake`: remove rake integration
- `--check-rake-status`: inspect rake integration state

### Report cleanup and diagnostics

- `--cleanup-reports`: remove old report data
- `--cleanup-keep N`: keep latest N reports (default 10)
- `--cleanup-age DAYS`: remove reports older than days (default 30)
- `--quiet`, `-q`: suppress non-essential output
- `--verbose`, `-v`: include verbose output
- `--debug`, `-d`: print debug traces
- `--version`: print CLI version
- `--help`: print usage help

### Examples

```bash
ace-test
ace-test ace-test-runner atoms
ace-test ace-bundle fast
ace-test ace-support-core feat
ace-test ace-test-runner test/fast/atoms/line_number_resolver_test.rb
ace-test ace-test-runner test/fast/atoms/line_number_resolver_test.rb:17
ace-test ace-test-runner --format json --filter nested_syntax
ace-test --cleanup-reports
ace-test --set-default-rake
ace-test --check-rake-status
```

## `ace-test-suite`

```bash
ace-test-suite [options]
```

- `-c`, `--config FILE`: load exactly this suite file; missing, unreadable or malformed files fail. Without this option, use the existing `test/suite` configuration cascade.
- `-p`, `--parallel N`: override max parallel worker count
- `-t`, `--timeout SEC`: fail any package subprocess that exceeds the timeout
- `-g`, `--group GROUP`: limit execution to a package group
- `--target TARGET`: pass an explicit package target to `ace-test` (for example `feat`)
- `-v`, `--verbose`: verbose output and backtraces
- `--progress`: live animated progress bars
- `--no-color`: disable colorized output
- `--help`: print usage help
- `--version`: print suite version

### `ace-test-suite` examples

```bash
ace-test-suite --config .ace/test/suite.yml
ace-test-suite --config .ace/test/suite.yml --target fast
ace-test-suite --config .ace/test/suite.yml --timeout 1200
```

## Notes

- `ace-test` resolves package arguments using ACE package discovery.
- `ace-test-suite --timeout` is enforced at the suite layer and terminates the timed-out package process group before continuing with queued packages.
- Bare `ace-test <package>` resolves to the `fast` target.
- `feat` is the deterministic feature layer with controlled local IO.
- Use `ace-test-e2e <package>` for ACE scenario E2E. Use
  `ace-test <package> e2e` for a declared Playwright scope.
- Canonical `ace-test-runner` scenario E2E invocation is `ace-test-e2e ace-test-runner`.
- For suite E2E coverage, prefer explicit config + target (`--config .ace/test/suite.yml`, optional `--target fast`) rather than fallback command branching.
- Explicit test files and exact line selectors must belong to the selected target.
- A `file.rb:line` selector must fall within one supported test declaration, its body, or its closing `end`. Static instance `def test_*` methods and literal `test "description" do` declarations are supported.
- Multiple line selectors select the deduplicated union of exact class/method identities. Similar method names and inherited methods do not expand that selection.
- Invalid, missing, dynamic, or ambiguous selections fail before selected files are loaded. A changed source or a loaded identity that differs from the selection fails before test bodies run.
- Whole-file selectors and line selectors cannot be mixed in one invocation; use separate invocations. Unqualified file runs keep their whole-file behavior.
- Package defaults and user config are merged with CLI options.

## Compact output and issue cards

Use `--format json` to read the complete plan or inventory on stdout.
`--quiet` preserves this explicit format. With `--no-save-reports`, the JSON
contains `saved: false` and no report path. The default compact view prints
only a count and indicates that saving is disabled.

A Git checkout uses its repository root for global Fast. Nested package
configuration narrows that inventory. In Rake, request non-Fast work
explicitly with `TESTOPTS="--target feat" bundle exec rake test` or set
the task's `options` to `["--target", "feat"]`.

The default for both commands is one line on success and at most five lines on
failure, within 1,024 UTF-8 bytes across both output streams. Open the exact
summary path for case identities, counts and the issue index. Share one issue
card when assigning a repair. If a failed operation has no independent test
case, `--failed RUN --issue F01` returns 2 and points to the saved card.
Check the explicit file or target there before rerunning it. A missing or
linked card falls back to the issue index. Full output and stack traces stay
in the private run directory.

`--max-display` limits the issues printed on screen. Every saved issue remains
in the index. Use `--format progress`, `--format json` or `--profile` when you
need more detail. `--quiet` keeps the compact format. `--no-save-reports`
returns the same verdict without report links.

A package summary records `exit_code` and `operations` separately from test
counts. A suite summary also records `phase`, `groups`, `lineage`, `fixture_policy`
and `owner_pid`. Read the recorded verdict and phase before interpreting
counts. Use the run ID for retries. A plan under `reports/plans/` has no
execution summary. The report cleanup command leaves those selection
files in place. Remove obsolete plans separately when no one needs them.

## Check affected packages

Use `ace-test --affected --plan` to see which packages are affected by the
working tree, why each one is included and which checks need explicit targets.
Use `ace-test --affected` to execute the affected Fast scopes. The runner
checks package dependencies on both sides of the comparison and includes
staged, unstaged, untracked, removed and renamed files.

The default base is the local merge base of HEAD and `origin/main`.
`--base SHA` selects a specific local commit. The runner does not fetch.
An unresolved owner or dynamic dependency needs an explicit wider selection.
A plan with zero obligations is informational. An empty execution request
returns exit code 2.

## Resume a run

Use `ace-test --resume RUN` to complete pending groups in a saved Fast run.
Repeat an explicit target such as `ace-test feat --resume RUN` when the saved
scope requires it. A resumed run reports fresh and reused results separately.
Changed inputs, missing proof and newer failures require fresh execution.
An affected run retains its recorded comparison base when resumed.

An affected plan reports the package and dependency paths that make checks
necessary. Reusable results are listed with the run ID for an explicit
`--resume`. A fresh `--affected` invocation checks the current Fast scope.
Resume keeps the recorded base and deferred obligations. A suite keeps its
completed receipts in the same report while it runs, so a stopped supervisor's
concrete suite run ID can still be resumed.

Declare `inputs` as repository-relative patterns on a Ruby suite package or
JavaScript package. Use `depends_on` for direct cross-package dependencies
outside the package manager's own dependency declarations. ACE considers
both revisions when an input, owner or importer is renamed or removed.

## Repeat failed Ruby cases

Use `ace-test --failed RUN` to repeat the failed methods in a saved run. Add
`--issue F01` to use one issue from that run. Use the full run ID or a unique
prefix of at least four characters. For a case outside Fast, repeat its
original explicit target, such as `ace-test feat --failed RUN`.

The runner checks the saved report and current declarations before loading
test code. The new result links to the original run. If a method has been
renamed or its identity is ambiguous, the runner stops and suggests a fresh
explicit selection.

## Run a Vitest project

Declare JS package ownership and the Fast allowlist in the repository's `.ace/test-runner/config.yml`. Use the name from each package's `package.json` and paths relative to its root. A standalone package uses `root: .`. npm workspaces can use a hoisted Vitest installation in the repository. Independent roots such as `app` and `cli` can each use their own installation.

```yaml
version: 1
javascript:
  packages:
    "@demo/editor":
      root: packages/editor
      targets:
        fast:
          - engine: vitest
            config: vitest.config.ts
            project: unit
            environment: node
            files: [src/unit/**/*.test.ts, src/contracts/editor.test.ts]
        frontend:
          - engine: vitest
            config: vitest.config.ts
            project: ui
            environment: jsdom
            files: [src/ui/**/*.test.ts, src/contracts/editor.test.ts]
        integration:
          - engine: vitest
            config: vitest.config.ts
            project: integration
            environment: node
            files: [src/integration/**/*.test.ts]
      modules:
        editor: [src/ui/editor/**/*.test.ts, src/contracts/editor.test.ts]
```

The named Vitest projects must each admit the files assigned to them. Use `project: ""` for an unnamed standalone Vitest project. The project configuration must match the declared environment. A group may include `expected_cases` when it has a maintained native case count. `allowed_skips` can list native case IDs for that group and environment. At least one selected case must execute.

Vitest groups use one worker by default. A group can set `workers` to an
integer from 1 to 8, within the suite's `max_workers` total and
`max_parallel` package slots. Projects that disable file parallelism and
exact case replays use one worker.

Use `workspace_config` to run a workspace at the repository root with its
shared Vitest configuration. The workspace still owns its declared files.
Declare a file's native environment in `file_environments` when an
annotation overrides the project's default. `skip_policy` points to a
reviewed JSON inventory of expected skips, each bound to the exact case
identity and current source digest.

`javascript.global_targets` maps an explicitly requested repository target
to package targets. Package-scoped invocations still use that package's own
target. A project can declare a local `.mjs` adapter in
`javascript.affected_diagnostics` to include additional read-only planning
evidence. The result is available in the plan JSON and supplies no execution
proof. The planner runs project code in a fresh fixture with a 30-second
limit. Configure only a trusted repository-owned module. It receives the base
revision and an output path. Return JSON with `executed: false` and the same
`ace_base`. Invalid or unavailable diagnostics cannot authorize a test run.

Set `clean_reuse: true` on a package when both the original and the
current checkout must be clean to accept reusable evidence.

An integration-only package can declare `fast: false`, a `fast_skip_reason`,
and its `fast_skip_target`. Its broader target must still be requested explicitly.

```sh
mise exec -- bundle exec ace-test @demo/editor --list
mise exec -- bundle exec ace-test @demo/editor frontend --plan
mise exec -- bundle exec ace-test @demo/editor
mise exec -- bundle exec ace-test @demo/editor frontend --module editor
mise exec -- bundle exec ace-test @demo/editor frontend src/ui/editor/toolbar.test.ts
```

List and plan read the package manifests and declared file patterns. The plan includes the declared case count when it is available. To inspect a dynamic inventory outside ACE, use the package's locally installed `vitest list` with its exact project and files. If ACE detects Vitest in a package without a Fast policy, use `--list` to locate the package and add a declaration that points to its isolated checks.

Execution verifies the actual cases in the assigned Vitest projects. Use the resulting `report.json` for suite paths, parameter rows, native IDs, and timings. Read the issue card for a short diagnostic and `raw_output.txt` or `raw_stderr.txt` for child logs. Vitest runs once per admitted group, with watch, coverage and snapshot rewrites disabled. It uses dependencies already installed by the project's package manager.

### Repeat exact Vitest cases

Set `case_selection: true` on a group whose tests can run independently. Leave it unset for suites that require their peers to execute together. ACE collects the current named projects, matches each failed case by file, suite path, and parameter identity, and passes nonempty native IDs to Vitest separately for each file.

```sh
mise exec -- bundle exec ace-test --failed "$RUN" --issue F01
mise exec -- bundle exec ace-test frontend --failed "$RUN"
mise exec -- bundle exec ace-test @demo/editor frontend src/ui/editor/toolbar.test.ts:42
```

Take `RUN` and the issue ID from the saved report. Repeat the original target explicitly when it was outside Fast. A line must identify a single current declaration. Use the issue ID for a uniquely named parameter row. If any requested case has disappeared, become ambiguous, or depends on a failed shared setup, ACE refuses the whole diagnostic and gives an explicit scope to inspect. Reports record the freshly executed cases separately from siblings excluded by the native filter.

### Node tests and script operations

The same package can declare several engines. ACE assigns files through the configured groups. A `.test.mjs` suffix is valid for both Vitest and Node.

```yaml
javascript:
  packages:
    "@demo/editor":
      root: packages/editor
      targets:
        fast:
          - engine: node
            project: routes
            files: [scripts/routes.test.mjs]
            case_selection: true
          - engine: vitest
            project: unit
            environment: node
            files: [test/editor.test.mjs]
        assets:
          - engine: script
            operation: assets
            script: scripts/check-assets.mjs
            args: [--check]
```

```sh
mise exec -- bundle exec ace-test @demo/editor fast scripts/routes.test.mjs
mise exec -- bundle exec ace-test --failed "$RUN" --issue F01
mise exec -- bundle exec ace-test @demo/editor assets
```

Node results preserve nested suite names, skips, todos and cancellations. Parent outcomes are available in the private report beside the individual cases. Exact selection on Node 22 and 24 requires `case_selection: true`, a local TypeScript installation for parsing, and literal declarations that ACE can check before running the file. Dynamic registrations, unsupported imports or ambiguous names still support an explicit whole-file check.

An `engine: script` operation runs the declared local JavaScript file with the selected Node executable and configured arguments. Exit 0 records a passed operation. Exit 1 records a failed check. Missing execution returns 2. A handled interruption returns 130. Rerun a script by requesting the declared target again.

The compact line for a script-only suite shows the operations, for example
`PASS full 1 operation (1 fresh, 0 reused)`. A script may reuse results
internally even when ACE invokes it again. Its own report records that
reuse. Text printed by a script stays in the private log and contributes
zero test cases. When a run includes verified cases, the compact line
reports their counts separately from the operations.

### Playwright browser projects

Declare browser test groups under the explicit `e2e` target. Use an exact Playwright project name and list any required Playwright dependency or teardown projects. Name a module for each browser project when the same spec belongs to several browsers.

```yaml
targets:
  e2e:
    - engine: playwright
      project: checkout-chromium
      browser: chromium
      config: playwright.config.ts
      files: [e2e/cart.spec.ts]
      prerequisites: [checkout-setup]
      case_selection: true
modules:
  checkout-chromium:
    projects: [checkout-chromium]
```

```sh
mise exec -- bundle exec ace-test e2e --module checkout-chromium --plan
mise exec -- bundle exec ace-test e2e --module checkout-chromium e2e/cart.spec.ts:24
mise exec -- bundle exec ace-test e2e --failed "$RUN" --issue F01
```

The plan reads declared groups and prerequisites without starting a browser or project server. Execution uses the repository's installed Playwright and its existing browser installation. Set `PLAYWRIGHT_BROWSERS_PATH` through the fixture environment if the installation is outside the fixture home. Local runs use one worker and zero retries.

Playwright case reports retain the browser, project and actual attempts. Declared prerequisites are recorded separately. Available traces and screenshots are linked in the private report. A serial group requires the whole project scope. Ruby scenario files continue to use `ace-test-e2e`.

The reporter contract was checked with Playwright 1.62.1. ACE uses the
native suite mode to keep serial cases together. If the installed version
does not expose a recognized mode, select the whole project scope.

## Protected Full

`ace-test full --plan` lists the groups in `protected_full.groups` under
`.ace/test-runner/config.yml`. Each group names an ID, package, target and
optional module. This command works in developer checkouts.

```yaml
protected_full:
  groups:
    - id: ruby-fast
      package: core
      target: fast
    - id: editor-browser
      package: "@demo/editor"
      target: e2e
      module: checkout-chromium
```

Keep generated evidence outside Git status. Ignore `.ace-local/` and any
custom report directory inside the checkout. The controller checks the clean
revision again at each checkpoint. The suite's `test_options.report_dir`
takes precedence over the runner's `defaults.report_dir`.

In the pinned worker, the project controller invokes `bundle exec ace-test full`
with the installed toolchain. The controller provides the pinned repository,
clean revision and required case, prerequisite and operation inventories in
its read-only job file. It passes a private inherited Unix socket to the runner
and acknowledges admission and each completed group. A local `CI=1` invocation
has no controller context and returns 2.

An installed suite worker activates the same gem specifications selected by
its invoking bundle. A shared gem cache can hold candidates for several
checkouts without changing the workers' selected versions.

The worker receives only approved fixture inputs. The controller owns lifecycle
and the final process result. A verified local report supports diagnostics and
resume for its original scope. Protected qualification requires the controller's
own acknowledgement and observation of the admitted attempt.

The installed worker uses `ACE_TEST_FULL_JOB` for the controller-owned read-only
job file and `ACE_TEST_FULL_SOCKET_FD` for its inherited Unix stream. The stream
must have a privileged controller peer. Neither input is passed to the test
process. The job has a version, ID, canonical repository path, pinned head,
declared group IDs, and independent case, operation and prerequisite lists.
Cases use repository-relative paths with their native project, suite path,
name, parameter row and occurrence. Ruby entries include the test class.

The stream carries newline-delimited JSON. The controller acknowledges
`beforeRun` and each `checkpoint` by matching the event, job, sequence and
job digest and returning `accepted: true`. The generic Full invocation
requires fresh group execution. It rejects local or foreign receipts as
substitutes. Controller-owned reuse follows the project's existing policy.

A project-owned JavaScript script can declare an ordered `case_receipt`
when its native supervisor already owns a set of test phases. The supervisor
writes one terminal version-1 JSON receipt to `ACE_TEST_SCRIPT_RECEIPT`
with `completed`, `exit_code`, an ordered `phases` list of name and verdict
pairs, and the actual `cases`. Each case records its phase, native engine ID,
project, environment, file, suite path, name, parameter row, occurrence and
status. A protected job supplies the same ordered names as `phases` and an
independently obtained case inventory. An assertion failure can attest a
completed phase prefix and leave later phases pending. Every required phase
must finish to attest a pass. These cases are diagnostic and carry no
independent replay permission.

## Execution verdicts

Ruby whole-file selectors require readable `.rb` files. Use the owning JavaScript
package for JavaScript files. The legacy `system` and `all-with-e2e` targets are
refused. Choose a declared target or inspect `ace-test full --plan`.
Node timeouts and cancellations leave execution incomplete and return `2`.

The command and suite use the same exit codes. A completed passing selection returns `0`. A confirmed
assertion failure or test error returns `1`. Invalid arguments, empty selections and unverifiable
execution return `2`. An interrupted invocation returns `130`. With fail-fast, any groups that did not
start appear as pending in the report. An invalid argument or empty preflight selection creates no
execution report. A valid Ruby `--plan` can list a package with zero matching files
and still show deferred work. This does not authorize an empty execution.

A Ruby interruption during execution saves completed group results and identifies
unfinished files when report saving is enabled. An interruption during publication
can leave a partial directory. Only use runs with completion evidence for recovery.
Case messages and backtraces redact credential assignments and configured secrets.
Keep reports private. Raw logs can contain the original diagnostics.

The runner records cases from Minitest independently of terminal output. It treats a skipped case as
unexpected unless the project configuration explicitly permits the exact class and method on the
current Ruby platform. A selection made up entirely of skips still returns `2`.

```yaml
allowed_skips:
  "*-darwin*":
    - LinuxIntegrationTest#test_epoll_notifications
```

## Hermetic Environment Contract

`ace-test` and `ace-test-suite` are deterministic by default. Every test child — serial, parallel, nested, in-process, and suite workers — is launched from a minimal documented environment instead of the invoking environment. Output labels the mode: `Test mode: deterministic (hermetic environment)`.

### Preserved keys

Only these parent keys survive into test children:

| Key | Purpose |
|-----|---------|
| `PATH` | Ruby/toolchain command lookup |
| `LANG`, `LC_ALL` | Locale |
| `TMPDIR`, `TMP`, `TEMP` | Temporary directories |

### Replaced keys

| Key | Replacement |
|-----|-------------|
| `HOME` | Test-owned fixture home under a temporary root |
| `XDG_CONFIG_HOME` | `<fixture home>/.config` |
| `XDG_CACHE_HOME` | `<fixture home>/.cache` |
| `XDG_DATA_HOME` | `<fixture home>/.local/share` |

The runner also sets `MT_NO_AUTORUN=1` for test children.

### Installed runtime surface

On an installed toolchain (`ACE_TOOLCHAIN=installed`) the runner itself resolves
gems through an explicit dependency home. Hermetic children receive that
selected runtime surface as explicit post-sanitization values - never as
ambient preservation, which stays rejected:

| Key | Restored value |
|-----|----------------|
| `ACE_TOOLCHAIN` | `installed` |
| `GEM_HOME` | The running toolchain's `Gem.dir` |
| `GEM_PATH` | The running toolchain's `Gem.path` |
| `PATH` | Runtime tool directories lead the preserved `PATH` |

Per-fixture `overrides` remain more specific and win over the restored surface.
Keys listed in `require` stay runner-unprovided: requiring `GEM_HOME`,
`GEM_PATH`, or `ACE_TOOLCHAIN` still fails setup naming the key unless the
package itself overrides it (`PATH` is always restored - it is a preserved
toolchain key, not a dependency-home selector).

### Blocked configuration

All other parent environment is dropped, including ambient `LAB_*` sockets and selectors, `ACE_*` runtime/provider configuration, provider credentials (`ANTHROPIC_*`, `OPENAI_*`, `GEMINI_*`, `AWS_*`, and similar), Bundler/Gem project-selection variables, proxy variables, and language-injection variables (`RUBYOPT`, `RUBYLIB`, `PYTHONPATH`, ...). A live endpoint, provider, or Lab socket is never selected implicitly; a live Lab socket on the host cannot switch a deterministic run into live mode.

### Fixture overrides

Tests that need specific values supply them explicitly through runner configuration (project `.ace/test/runner.yml`):

```yaml
version: 1
environment:
  preserve:            # extra allowlisted keys beyond the table above
    - MY_TOOLCHAIN_KEY
  overrides:           # applied after sanitization; wins over preserved values
    MY_ENDPOINT: "http://127.0.0.1:1"
  require:             # must be non-empty after overrides, else setup error
    - MY_ENDPOINT
```

- `preserve` cannot un-block a blocked key; blocked ambient configuration is an error, never permission.
- `ace-test-suite` propagates its `test_suite.environment` overrides and requirements to every package worker; package-level runner configuration is more specific and wins for the same key.
- `require` failures are deterministic setup errors naming the missing key and the deterministic mode — values are never echoed.
- Credential-like override values are redacted in verbose diagnostics (fixture root and override key names only).

### Guarantees

- The invoking shell, the runner process environment, the real `HOME`, installed configuration, and service state are never mutated. In-process (`--direct`) execution applies the fixture environment for the duration of the run and restores the parent environment exactly afterwards.
- Fixture cleanup owns only the temporary root the runner created for the run.
- `ace-test-suite` gives each package its own fixture environment (parallel workers never share one) and launches `ace-test` co-located with the suite itself, so package runs use the matching runner version rather than an ambient PATH selection.
- Live integration stays opt-in through the E2E entrypoints (`ace-test-e2e`) with explicit target configuration.
