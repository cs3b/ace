# Reviewer record — assignment 8yfv791, task 8yf.t.286 (PR92 author-side review evidence)

Reviewer session on the delivered worker change (worker leg 8yfv79, candidate at
review start `bb81c60fc`). ACE_TOOLCHAIN=installed throughout; review tool
ace-review (preset code-valid), forge selection forgejo-lab.

## Candidate provenance (forge-verified)

- PR 92 on cs3b/ace (forgejo-lab): base `main` @ `63c3a4be418b9cae07decdad1ad4334640645a19`,
  head `bb81c60fc0eada27e0996a5d5e03283ec4a98fbc` (= local HEAD at review start;
  verified via `refs/pull/92/head`).
- Full PR delta per forge: merge-base `af68f8fc1cc7f1645e2d3caed7abb92f0262b47b`
  → head, 15 files (8 `.ace-tasks/` records + 7 ace-test-runner product files);
  local `git diff af68f8fc1..bb81c60fc` matches the forge file list exactly.

- Round 3 (FULL, session `.ace-local/review/sessions/review-8yfzif`, scope
  `diff:af68f8fc1..4fa42d99`): 7 findings; 1 High, 2 Medium, 4 Low. All
  verified and dispositioned:
  - 8yfzq6w2 (High, VALID): `checkout_monitor_definition_live?` computed the
    wrong checkout root (`../..` from `test/feat/suite/` = `<gem>/test`), so
    the guard was always false and ALL FOUR suite-worker command-shape tests
    skipped unconditionally in every environment - the delivered fix's
    installed-launcher assertion had zero live coverage anywhere. FIXED in
    `5bb09617d` (root `../../..`); corrected execution on this runtime:
    `ace-test ace-test-runner test/feat/suite/process_monitor_test.rb
    --direct` = 7 tests / 27 assertions / 0 failures / 0 errors / 0 skipped
    (guard now correctly identifies the live checkout definition loaded via
    test_helper's load path; assertions run for real).
  - 8yfzq6w3 (Medium, VALID): verification records claimed executed coverage
    the broken guard prevented. CORRECTED in this record: the worker record's
    "3 skipped" and this record's earlier "4 honest skips" for
    process_monitor_test.rb were artifacts of the unconditional-skip bug;
    the true post-fix counts are the 7/27/0/0/0 above. No other record claims
    relied on the broken guard (the fixture-environment fast guard uses a
    different, correct technique).
  - 8yfzq6w8 (Medium, VALID, already carried): merge-time replacement of
    main's superseded `test_installed_suite_worker_uses_selected_runtime_…`
    is the same integrator action resolved under 8yfycoy1 (CHANGELOG merge
    direction + supersession test + this record's merge note); no new work.
  - 8yfzq6w4 (Low, VALID): nested fixture restoration duplicated PATH tool
    entries. FIXED in `5bb09617d` (`.compact.uniq`).
  - 8yfzq6w5 (Low, VALID): load-ordering assumption undocumented in the two
    `load_checkout_runner_source` helpers. FIXED in `5bb09617d` (ordering
    assumption comments; ace-test executes each feat file as its own child).
  - 8yfzq6w6 (Low, VALID): cleanup asymmetry in the first subprocess test
    (unguarded ensure, pre-build leak window). FIXED in `5bb09617d`
    (guarded style, build inside the begin/ensure).
  - 8yfzq6w7 (Low, VALID): stale "NOT dispatched yet" line in the task spec.
    FIXED in `70f7c9591` (dispatch/delivery facts recorded, history kept).
  Corrected post-fix batch (5 affected files, direct): 33 tests / 140
  assertions / 1 failure - the failure is the PRE-EXISTING baseline
  `bin/ace-test` bundler/setup LoadError (verified baseline-identical via
  stash runs); no new failures.

- Round 4 (FULL, session `review-8yfztp…`, scope through `a48a5aa0b`): 5
  findings, no High/Critical. Dispositions: 8yfzyttd (Medium, VALID) usage.md
  contract drift FIXED (new 'Installed runtime surface' subsection + PATH
  gating note); 8yfzyttg (Low, VALID) PATH asymmetry documented (code comment
  + usage.md); 8yfzytte/8yfzyttf (Low, VALID) record formatting fixed
  (single-line headings; 9n4 gate list renumbered; 1al start-numbered
  continuation kept intentionally); 8yfzyttc (Medium) = carried integrator
  merge action (8yfycoy1 disposition).
- Round 5 (FULL, session `review-8yg00x…`, scope through `957348223`): NO
  High/Critical/Medium findings; 9 Low items - 3 VALID fixed in the final
  freeze commit (inner-test leak window closed; PATH split-before-uniq;
  name-based definition-liveness guard converged to source_location with
  rescue), 6 deferred with rationale (dev-mode eager bundler resolution =
  upstream convergence, wiring-probe CI liveness, shared load helper,
  Toolchain fail-closed coverage, launcher caching, post-publication suite
  pass) and the recurring carried merge condition (8yg084b1).
- Round 6 (FULL, final; session recorded via ace-coworker rounds): ran on
  the frozen head (the commit carrying this record update); verdict per the
  round store is authoritative for acceptance.

## Rounds (3/2/10; author-side records per the overseer independence rule)

- Round 1 (FULL, session `.ace-local/review/sessions/review-8yfy6y`):
  scope `diff:af68f8fc1..bb81c60fc`, budgets 42k/128k, forgejo-lab. 6 findings;
  verified 5 valid (1 High, 1 Medium, 3 Low), 1 invalid. Dispositions:
  - 8yfycoy1 (High, VALID): origin/main acb22a288 (released 0.28.2) asserts the
    inner fixture env of a suite worker carries NO GEM_HOME/ACE_TOOLCHAIN/GEM_PATH
    — the candidate supersedes that contract per the host factual correction;
    without reconciliation main's published-contract test fails post-merge.
    FIXED in `8e7f27671`: CHANGELOG supersession statement + feat test
    `test_inner_fixture_contract_supersedes_the_released_0282_worker_only_preservation`
    (real nested worker-child → inner-fixture subprocess proof; 2 tests/30
    assertions green). Merge direction for the integrator recorded in CHANGELOG.
  - 8yfycoy3 (Medium, VALID): orchestrator wiring untested. FIXED in
    `b80237345` (`test_subprocess_command_builder_bootstrap_tracks_the_selected_toolchain`,
    fresh-child probe of this checkout's orchestrator: installed→bundler:false,
    development→bundler:true).
  - 8yfycoy4 (Low, VALID): temp-dir leak. FIXED in `fe3d268cd` (rm_rf of the
    mktmpdir root; zero debris verified).
  - 8yfycoy5 (Low, VALID): missing definition-liveness skip guard. FIXED in
    `b065e6ca6`.
  - 8yfycoy6 (Low, VALID): CHANGELOG propagation note. FIXED in `5d40ec9d0`.
  - 8yfycoy2 (Medium, INVALID): dev-mode suite command shape is exactly the
    released upstream acb22a288 shape — convergence, not deviation.
- Delta round (fix diffs `bb81c60fc..5d40ec9d0`, session `review-8yfyl8/8yfyl9`):
  3 findings on my own fix diff, all VALID, all FIXED in `5a93fbc8d`
  (wiring probe reports resolvability and skips honestly in bundler path-gem
  CI environments — verified against .github/workflows/test.yml `bundle exec
  ace-test` + path-gem Gemfile; dead `worker_observed` dir removed;
  NameError-guarded ensure).
- Delta round (fix diffs `5d40ec9d0..8fece3adb`, session `review-8yfyxo`):
  verdict approve; 1 Low VALID fixed in `2f7d43958` (unused parameter) and
  `29783e0b8` (supersession entry recategorized under `### Changed`); 2 Low
  deferred with rationale (shared probe helper / LoadError phase distinction —
  test-hygiene refactor, no behavioral impact, CI advisory per merge policy).

## Overseer acceptance-evidence gate (dependency resolution) — SATISFIED

Required evidence: a fixture requiring a dependency/version ABSENT from the
operational release demonstrably resolving it in the project-test context;
explicit per-fixture overrides; ambient preservation rejected; sanitization not
weakened; no unintended inheritance.

Executed GREEN (`8fece3adb`, `test/feat/fixture_dependency_resolution_test.rb`,
installed runtime, direct mode; 1 test / 21 assertions / 0 failures; report
`.ace-local/test/reports/test-runner/586453c5-…`):

1. Builds real pure-Ruby gem `t286-fixture-only` `0.0.1` and locally installs it
   into a fixture-owned dependency home (isolated child, no network).
2. Asserts the dependency is ABSENT from the selected runtime's full `Gem.path`.
3. Hermetic fixture env with AMBIENT POISON (GEM_HOME/GEM_PATH=/poison/ambient-gems,
   BUNDLE_GEMFILE, LAB_*, ANTHROPIC_API_KEY) + EXPLICIT per-fixture overrides
   GEM_HOME=dep-home, GEM_PATH=dep-home:restored-runtime-surface.
4. Asserts override precedence (project home WINS over restored surface), the
   non-overridden corrected surface intact (ACE_TOOLCHAIN=installed, runtime
   tools lead PATH, fixture-owned HOME), and ambient rejection (poison values
   never appear; BUNDLE_GEMFILE/LAB_*/ACE_RUNTIME/ANTHROPIC absent).
5. Spawns the real project-test child (plain minitest, unsetenv_others): child
   version-pins `gem "t286-fixture-only", "0.0.1"`, requires it, executes a
   minitest assertion against it, reports resolution FROM dep-home; runs green.

No skip path on dependency grounds; ambient rejection asserted parent- and
child-side. This evidence test has NO dependency-availability skip: the
overseer concern about skip-based "coverage" does not apply to it.

## Required checks executed (per candidate head noted)

- All touched test files green at `29783e0b8` batch:
  fixture_dependency_resolution + installed_runtime_subprocess +
  explicit_file_execution + suite/process_monitor = 20 tests / 81 assertions /
  0 failures / 4 honest definition-liveness skips; sole failure is the
  PRE-EXISTING baseline `bin/ace-test` bundler/setup LoadError
  (`test_public_line_selection…`), verified baseline-identical by stash run
  without edits. No new failures introduced by this review.
- No-diff control: ace-b36ts fast (worker leg) unchanged; runner fast targets
  atoms/models/organisms/commands green (worker leg, unchanged surface).

## Publication handoff (bounded host handoff per overseer routing)

- This session authored changes (fixes above) → author-side records only; the
  final binding approval for PR92 comes from a separate non-author session
  reusing this round evidence at the exact verified head.
- Fork credential scope (verifier store = cs3b/ace only) is EXPECTED; no auth
  work performed or required.
- HANDOFF REQUEST (host executes push under the worker-role contract):
  - remote: `fork` = `https://forgejo.tail6c0887.ts.net/lab-builder/ace.git`
  - branch: `286-ace-test-runner-0282-hermetic-test-children-cannot-resolve-bundler-gembundle-stripped-subprocess-test-workers-die-pre-test-on-installed-runtime`
  - current remote head (expected): `bb81c60fc0eada27e0996a5d5e03283ec4a98fbc`
  - new head to push (fast-forward only): the exact head SHA of the commit
    carrying this record update - AUTHORITATIVE value recorded in the final
    assignment report and the review-round store (`.ace-local/coworker/
    review-rounds/8yfv791.json`); remote refs `bb81c60fc…` → new head, PR92
    head on cs3b/ace must read the same SHA after push.
  - commits in range `bb81c60fc…new-head`: 8e7f27671, b80237345, fe3d268cd,
    b065e6ca6, 5d40ec9d0, 5a93fbc8d, 8fece3adb, 2f7d43958, 29783e0b8,
    49cf68cbd (record), 4fa42d99, 70f7c9591, 5bb09617d, a48a5aa0b,
    7b578e6c8, 957348223, eb78dd16c (+ this record update commit).
- Worktree note: `.ace/git/config.yml` is intentionally UNCOMMITTED operational
  lab state (worktree-scoped forgejo-lab server entry, HITL 8yfw1y); it must
  never be committed to the task branch and is not part of the candidate.

Final rounds after this record commit: recorded via `ace-coworker rounds` and
the final report; the frozen head SHA in the final report is authoritative.
