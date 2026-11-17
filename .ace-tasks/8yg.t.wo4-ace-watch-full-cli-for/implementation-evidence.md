# Candidate evidence — source and offline SDK only

Task 8yg.t.wo4; sole Codex, thread 01a1ea70-9ebe-7861-8925-e8861386777c.
Operational ACE_TOOLCHAIN remains installed. All test commands resolve through
/opt/ace/releases/1a3d973bcae21a83fe4fbb1710a747aeb4341509/bin.
The candidate is source under /lab/ace/.ace-wt/ace-t.wo4, based on reviewed main
1a3d973bcae21a83fe4fbb1710a747aeb4341509. No root change, agent spawn or paid model.

## Product boundary

ace-wake 0.6.0 installs ace-watch; ace-overseer 0.31.5 understands the new
read-only session binding. The wake gem requires that readiness owner floor.
No existing published version is rebuilt or republished. Generic JS algorithms
moved into the gem runtime payload; the Pi projection contains only its adapter.
Ruby owns private actor transactions and runner exclusion. Native watches,
mount/worktree reconciliation and the ask bridge reuse the existing ports.
Baseline JSON tuples preserve paths containing `|` and `=`; runner deltas use
stdin instead of unbounded argv. Delivery consumption and exact business ACK
remain separate, including known rejection versus uncertain outcomes.

## Executed checks

- `ace-test ace-wake all --direct --config-path .ace-local/test/wo4-offline-sdk.yml`:
  PASS 24 Ruby tests / 228 assertions, including the nested JS suite:
  **162 JS tests, 25 suites, 162 passed, zero failed or skipped**.
  Report: `.ace-local/test/reports/wake/5eae986f-9836-4ef5-bc60-e275c78c58f6/`.
- `ace-test ace-overseer test/fast/molecules/eyes_session_evidence_test.rb test/fast/organisms/event_observation_test.rb --direct`:
  PASS 21 tests / 93 assertions.
  Report: `.ace-local/test/reports/overseer/f2fe8582-28bc-4156-845d-1a753dd087ad/`.
- `ace-test ace-handbook-integration-pi test/feat/pi_sdk_acceptance_test.rb --direct --config-path .ace-local/test/wo4-offline-sdk.yml`:
  PASS 1 test / 6 assertions, real projection plus real SDK with scripted provider.
  Report: `.ace-local/test/reports/handbook-integration-pi/1fcc882e-13f3-4f83-a062-96e7f6d53048/`.
- `git diff --check`: PASS.

The explicit test fixture supplies PI_PKG_ROOT, EXT_PATH and ACE_WATCH_EXECUTABLE
through the installed runner's supported environment overrides. They select
candidate payloads, not operational source fallbacks. Normal no-fixture runs may
skip SDK acceptance; this explicit run had zero JS skips. The fixture is private
local test configuration, not a deployment wrapper or pipeline.

## Measured economical output

Real SDK, scripted offline provider, candidate CLI subprocesses:

| Scenario | automatic reports | scripted provider calls |
|---|---:|---:|
| unchanged | 0 | 0 |
| one semantic change | 1 | 1 |
| repeat | 0 | 0 |
| distinct new failure | 1 | 1 |

The change emitted 246 UTF-8 text bytes, 327 bytes for the actual SDK message
including metadata. A bytes/4 estimate would be about 82 tokens for that message;
this is an estimate, not a tokenizer measurement or provider usage receipt.
External model invocations: **0**. Generic-core coverage also advances a whole
controlled-clock day (2,880 scheduled ticks) without a delivery. That is a unit
clock simulation, not a 24-hour installed observation. Real subprocess tests
cover file changes/repeated identical bytes, cancellation, attached EOF, timers,
concurrent ACK, stale revisions, independent delivery targets and report cleanup.

## Wider-suite limits

`ace-test ace-overseer all --direct` stops at molecules: candidate 348 tests,
8 failures / 4 errors; unchanged base 345 tests, the same counts. Running all
26 molecule files explicitly gives candidate 266 tests / 1,095 assertions versus
base 263 / 1,088, and **the same exact 12 failing/error test names**, with no
candidate-only failure. Base checkout fc3481ad has zero tree diff from main1a3d.
The failures concern existing installed/source bundle boundaries and installed
workflow resolution; they are not suppressed or represented as passing.

Candidate detailed report: `.ace-local/test/reports/overseer/7f58232a-9ac0-4ae0-a24c-675f1b9e106c/`.
Base detailed report: `/lab/ace/.ace-wt/ace-t.xnx-release/.ace-local/test/reports/overseer/1ee9f46b-c8cf-4530-afc8-3d9e10ea0e17/`.
The installed runner still stops its segmented all target despite --no-fail-fast;
explicit affected-file runs above provide the additional executed coverage.

`ace-test-suite --parallel 6` completed with exit 1 after 553.30 seconds:
19 packages passed, 34 failed; 10,941 tests passed, 792 failed/errors and 53
skipped according to its receipt. This is not a green suite. The ace-runtime
worker became stuck in unchanged `test_generation_ends_only_after_real_child_is_reaped`:
parent wait plus child `STDIN.read`. Only those two owned test PIDs were killed
after identity/uid verification, allowing the suite to return a failed runtime
receipt (zero completed tests). Runtime report:
`.ace-local/test/reports/runtime/44fc304d-ba3e-43b1-91b7-3f8675665e81/`.
Other package report paths remain under `.ace-local/test/reports/`; the broader
failures are not all classified as baseline by the narrower comparison.
The suite's wake discovery selected zero tests, so it supplies no wake proof;
the explicit full wake run above supplies the executed coverage.

The existing Overseer packaging tests internally build/install disposable fixture
gems and discard them. They are not release artifacts or operational installs;
no approved release-cache artifact is changed. A source/installed path error in
the changed observation tests was fixed before their green run. The final full
status test initially expected the wrong health wording and failed; its corrected
assertion and all final checks above pass. Earlier diagnostic reports remain.

Additional final edge coverage: broken foreground stdout cannot confirm or
remove pending work; full status names runner/subscription counts within ten
lines/2,048 bytes; an incomplete new binding cannot fall back to an old healthy
session snapshot. The final standalone Overseer check includes this added case.

## Gates still open

Independent current-head review and merge, publication of fresh immutable gems,
host root installation/projection/restart, and real installed CLI acceptance.
No phase-c success is claimed. The currently selected live runtime still has
ace-wake 0.5.0 and no ace-watch executable, so source/offline proof does not fill
that installed gap. Captain explicitly carries that requirement here.
