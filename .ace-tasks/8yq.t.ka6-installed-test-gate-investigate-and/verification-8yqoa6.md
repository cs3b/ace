# Step 020 (verify-test) report — 8yqoa6, task 8yq.t.ka6, code candidate HEAD 4658e7af7ca70be25300a41a0acb8369fa58a572

Gate met: the full installed Overseer suite (`ace-test ace-overseer all`) is GREEN on the candidate,
executed twice on the committed, clean tree with the installed runtime. Fixtures only — no runtime
(product) code, no installed gem, no assertion or skip changed; the suite's single pre-existing skip
was repaired into executing assertions. The exact published head is the one carrying this record
(commit on top of 4658e7af7, markdown only); the gate was re-run on that head and its SHA is in the
step report and the pull request — the frozen head in those is authoritative.

## Runtime (installed toolchain, preserved throughout)

- `ACE_TOOLCHAIN=installed`; no `bin/ace-*`, no `bundle exec`, no path gems, no workflow override.
- Installed CLI: `/opt/ace/releases/f9686f8e2e37dd3d41270be1205c55f3c24d6ce4/bundle/ruby/3.4.0/bin/ace-test`
  (ace-test-runner 0.28.3), `ace-assign`, `ace-coworker`, `ace-git-commit` from the same release bin.
- Interpreter `/usr/bin/ruby` 3.4.12; installed gem home `…/bundle/ruby/3.4.0` (release
  f9686f8e2e37dd3d41270be1205c55f3c24d6ce4). Project context: `ace-bundle project --compressor-mode exact`
  → `.ace-local/bundle/project.md`.

## Root cause (reproduced on the untouched baseline, before any change)

The installed runner restores `ACE_TOOLCHAIN=installed` as the selected runtime surface of its
hermetic children (ace-test-runner `Molecules::FixtureEnvironment#apply_selected_runtime_surface`,
task 8yf.t.286) while stripping `BUNDLE_*`/`RUBYOPT`/`RUBYLIB`. The Overseer code under test selects
its toolchain branch from that ambient value (`Ace::Support::Cli::Toolchain` reads `ENV`;
`StartOrchestrator` reads its `env:` argument, `ENV` by default), so the project-bundle (auto) branch
tests silently ran the installed branch:

- `Toolchain.verify_loaded!` refuses the checkout source a package test necessarily loads —
  "installed toolchain loaded source code outside its gem closure: …/ace-support-config/lib/…/version.rb"
  (25 organism failures/errors, 4 report-processor errors, 8 command failures/errors, 3 project-bundle
  failures).
- `boot_session` takes `start_installed_agent`; the herdr fakes model the project shell and lack
  `pane_close` (16 lab-start errors, 1 start-orchestrator error).
- `InstalledPiExtensions.arguments` adds the installed extension flags (1 foreground-start failure).
- Nothing preloads Bundler in the test child: `Bundler::VERSION` NameError in the project-bundle
  fixture (7 errors). The isolated consumer's `ace-nav` exe requires `bundler/setup` (no
  `ACE_TOOLCHAIN` in its airtight env, no bundler in its gem home): 2 failures.
- Beyond the recorded reports the `all` gate also surfaced `queue_cycle_integration_test` (3):
  the fixture drove `bin/` binstubs, which `require "bundler/setup"` against the checkout lockfile
  whose development dependencies exist nowhere in the installed gem home.

Baseline on this worktree (installed ace-test): `molecules` 263 tests, 5 failures / 7 errors (report
`ace-overseer/.ace-local/test/reports/overseer/e3c4938e-542a-42e3-85b9-4009dfd2e2c4`);
`organisms` 232 tests, 34 failures / 21 errors (report `…/0bd509e0-002b-45fd-9cb6-88d917b10b99`) —
the recorded 55 identities; `all` additionally failed at `commands` (8) and `fast` (3).

## Change (commit 4658e7af7, 12 files under `ace-overseer/`)

- New `test/support/auto_toolchain.rb`: `AutoToolchain` pins `ACE_TOOLCHAIN=auto` around every test
  of the including class through Minitest `before_setup`/`after_teardown` (robust to a `setup`
  without `super`; the previous value is restored even when a test or teardown raises — verified
  with a standalone minitest probe) and names the checkout's source `$LOAD_PATH` entries for
  children. Included by `StartOrchestratorTest`, `LabStartTest`, `ForegroundStartTest`,
  `ReportProcessorTest`, `ProjectBundleTest`, `CliTest`, `HandoffCommandTest`,
  `QueueCycleIntegrationTest`. Installed-branch tests are untouched (explicit stubs / `env:`).
- `installed_workflow_resolution_test.rb`: the installed consumer's `command_env` pins
  `ACE_TOOLCHAIN=installed` — packaged executables skip `bundler/setup` and the loaded-closure guard
  runs inside the probe (stronger, not weaker).
- `project_bundle_test.rb`: `require "bundler/version"`; the fixture binstub names the Bundler
  library when the interpreter ships none (the child's gem selectors are cleared by design).
- `start_command_test.rb` (bare-CLI child) and `queue_cycle_integration_test.rb`: CLI children run
  this checkout's `exe/` entries from source (`-I` / `RUBYLIB`) instead of `bin/` binstubs; the
  checkout Gemfile is no longer selected for children. In a development runner these children inherit
  the development bundle exactly as before.
- `start_orchestrator_test.rb`: the linked-worktree guard tested `File.directory?(.git)`, which a
  linked worktree's `.git` file never satisfies — those two assertions now execute and pass
  (organisms: 1275 → 1277 assertions, 1 skip → 0).
- `CHANGELOG.md` `[Unreleased]` entry; no version bump (release train).

## Required checks executed (candidate HEAD 4658e7af7ca70be25300a41a0acb8369fa58a572, clean tree)

| # | Command (cwd = worktree root) | Result | Report |
|---|---|---|---|
| 1 | `ace-test ace-overseer all` | ✅ 660 tests, 3198 assertions, 0 failures, 0 errors, 0 skipped, exit 0 | `ace-overseer/.ace-local/test/reports/overseer/3fd8ff03-2d39-4c8a-934b-d7e20af4562b/` |
| 2 | `ace-test ace-overseer all` (repeat, stability) | ✅ 660 tests, 3198 assertions, 0 failures, 0 errors, 0 skipped, exit 0 | `ace-overseer/.ace-local/test/reports/overseer/106945ee-734f-4685-95c1-36a17c805392/` |

Per target: atoms 82 ✓, molecules 263 ✓, organisms 232 ✓, models 12 ✓, commands 58 ✓, fast
(integration) 3 ✓, feat 10 ✓. During development the identical command was also green on the
uncommitted candidate (reports `18a0e5ac-…`, `0703e54d-…`). No monorepo suite was required by the
task; the change touches no shared file outside `ace-overseer/`.

The gate was re-run on the head that carries this record (markdown-only commit on top of 4658e7af7);
that run and the exact head are recorded in the step 020 report and the pull request.

## Notes for the reviewer / integrator

- No installed dependency was missing: no readiness failure, no `bundle install`, no runtime change.
- The installed branch keeps its coverage: `test_installed_mode_ignores_project_binstub_and_missing_gemfile`,
  `test_installed_toolchain_never_uses_the_checkout_binstub`,
  `test_unavailable_installed_executable_blocks_the_start`, both failed-installed-agent tests,
  the installed-consumer probe (now on the installed toolchain), and the toolchain-selected-by-
  configuration test all run unchanged.
- The candidate 3c01f1742 (task 8yq.t.3o6) is superseded by this change: it covered the 12 molecule
  identities with a stubbed `installed?` and a Bundler copied into the consumer; the 55 organism
  identities needed the explicit branch selection introduced here.
