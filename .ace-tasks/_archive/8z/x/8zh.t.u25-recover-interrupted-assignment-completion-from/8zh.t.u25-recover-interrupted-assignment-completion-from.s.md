---
id: 8zh.t.u25
status: done
priority: medium
created_at: "2026-12-18 20:02:24"
estimate: 
dependencies: []
tags: [ace-assign, recovery]
---

# Recover interrupted assignment completion from existing step reports

## Outcome

After interrupted completion, an operator can reconcile the recorded effect, then finish the same assignment and step twice without overwriting evidence, rerunning the action or advancing other work. Keep reports and steps as the only completion records.

## Scope and proof

- [x] Prepare both files before publishing the report and then the done step. Interrupt on both sides of each write.
- [x] Diagnose absent, unreadable and mismatched evidence in live and captured reads. Keep incomplete evidence visible without dispatching a worker.
- [x] Match the original attempt, guard live workers, reconcile only eligible ancestors, and distinguish unresolved failures from successful linked retries. Keep failed attempts.
- [x] Exercise the installed CLI in an isolated consumer, including an interruption and two restarts. Record versions and results.

Changing external services, publishing gems, merging and adding a recovery journal are excluded.

## Verification

On revision `96a1e58a7`, `bin/ace-test ace-assign all --profile 6` passed 650 tests with 2,711 assertions. Three tests require opt-in fixtures, including the installed test run separately below.

For the isolated consumer check, archive each revision separately, build the runtime ACE gems, and install the full closure with RubyGems executable wrappers in a separate GEM_HOME. Supply that path as the test runner fixture override `ACE_INSTALLED_HOME` and run `bin/ace-test ace-assign test/edge/installed_completion_recovery_test.rb`. The test uses an empty HOME and disposable Git repository. The CLI resolves to `$GEM_HOME/bin/ace-assign` and the package to `$GEM_HOME/gems/ace-assign-0.73.3` in both 39-package installations.

- Baseline `253cce0cf` returned runnable instructions after report publication. The negative control failed as expected.
- Candidate `96a1e58a7` passed all 26 assertions. Two fresh processes preserved one report and left the next step pending. A missing report blocked reading the queue.
- A separate sanitized eleven-step replay also interrupted the actual file writes. The baseline marked a step done when its report write failed. The candidate kept it active. If only the report was published, the candidate blocked dispatch and preserved the report and pending successor through two finishes.

These checks cover process interruptions and read-only evidence. They cannot establish the success of an external effect or make two file renames transactional across power loss. Verify external results at their source.
