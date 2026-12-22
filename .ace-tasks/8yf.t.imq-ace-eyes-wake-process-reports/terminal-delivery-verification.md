# Terminal delivery and Eyes, 21 December 2026

A direct HITL prompt could finish before the first Eyes observation.
The Pi target only remembered messages sent by Eyes. Observing the
unchanged report then consumed a wake and another model request.

The HITL sender and observation owner now agree on the event key,
semantic revision and exact rendered terminal text. After a successful
Pi turn the receiver supplies a digest with its normal settlement.
The existing target records the matching notification as delivered.
The pending event stays available for an explicit business decision.
The [route setup](../../ace-wake/README.md#hitl-delivery-to-pi-managers)
describes the paired rollout and its limits.

## Offline verification

The base was b02eeac8b4b9ef66a5078e007fd55faa55771253. The regression
first failed against the unmodified Pi adapter. Replaying a direct
report, repeated unchanged observations and a changed revision on the
real Pi SDK with an offline scripted provider produced these counts.

| Version | Direct call | Redundant calls | Changed revision | Total |
| --- | ---: | ---: | ---: | ---: |
| Base with ordinary terminal text | 1 | 1 | 1 | 3 |
| Opted-in receiver | 1 | 0 | 1 | 2 |

The acceptance fixture counts calls at the provider boundary. It makes
zero external model requests. These counts do not estimate billing.
The fixture uses synthetic observation rows. A separate Ruby test
creates, sends through a recording runtime and re-reads a real HITL
file, including a revision whose rendered text is unchanged.

Run from the checkout with Pi 1.6.0 and set PI_PKG_ROOT to its package
directory. Use the explicit Wake test paths because the package's
default discovery found zero files.

```sh
bin/ace-test ace-hitl all
bin/ace-test ace-hitl/test/fast/adapters/terminal_adapter_test.rb ace-hitl/test/fast/organisms/event_observation_test.rb
bin/ace-test ace-overseer/test/fast/molecules/session_environment_test.rb
bin/ace-test ace-overseer all
bin/ace-test ace-wake/test/cli_test.rb ace-wake/test/extension_imports_test.rb ace-wake/test/wake_js_suite_test.rb
EXT_PATH="$PWD/ace-wake/handbook/extensions/ace-wake/index.js" \
ACE_WATCH_EXECUTABLE="$PWD/ace-wake/exe/ace-watch" RUBYLIB="$PWD/ace-runtime/lib" \
node --test ace-wake/test/acceptance/pi-sdk-acceptance.test.mjs
```

HITL ran 418 tests, with six ownership and multi-user cases skipped.
The explicit HITL selection passed 18 tests. The session environment
selection passed 14. All 713 Overseer tests passed after restricting
receipt projection to observation so report consumers never render it.
Wake passed 24 Ruby tests, including the 169-case
JavaScript suite. All six SDK tests passed. Earlier Wake CLI runs had
eight failures because Bundler prepended its own executables ahead of
the synthetic observer in child processes. The fixture now clears
inherited bundle setup and selects its runtime dependency explicitly.

This is source evidence. Independent review, installation, real terminal
routing, and an unattended mixed-backlog replay remain outstanding.

## Reverse delivery after manager handoff

The first change f1e4e29ce did not recognize a late terminal copy
after an Eyes turn. The failing adapter regression reproduced this
after merging 929662172. The adapter now reserves visible receipt
identities during submission and records only confirmed, successfully
settled turns. A matching input waits for that result. A stale batch
can be rejected and recalculated. No receipt acknowledges the event.

The serial Pi SDK run used the command above with
`--test-concurrency=1`. All seven cases passed. The reverse-order
test pauses the assistant response and checks actual preflight outcomes
before counting calls, because an SDK prompt can return before dispatch.

| First route | Initial calls | Extra calls on repeats | Changed revision | Total |
| --- | ---: | ---: | ---: | ---: |
| Terminal first, then three observations | 1 | 0 | 1 | 2 |
| Eyes first, then busy and late terminal replays | 1 | 0 | 1 | 2 |

The explicit Wake, Overseer session and HITL selections passed 24, 16
and 18 tests respectively. All provider calls used the offline fixture.
The [delivery contract](../../ace-wake/README.md#hitl-delivery-to-pi-managers)
describes the retry boundaries and the outstanding rollout requirements.

## Model policy integration

Merge 269b9058632e9aad221ec76a92f217799a2c62df includes #113
at 6f117ebcf2164c146f4b5d6e392af16bb81c5923. The only overlap
was the Overseer changelog, which kept both entries. The policy
and Eyes code matched their respective parents byte for byte.

The post-merge run added
`ace-overseer/test/fast/molecules/coworker_launcher_test.rb`
to the session environment selection. The following commands ran
sequentially with zero failures or errors.

| Selection | Passed | Assertions |
| --- | ---: | ---: |
| Overseer launcher and session environment | 91 | 631 |
| HITL terminal and observation | 18 | 86 |
| Wake CLI, extension imports and JS suite | 24 | 230 |

The serial Pi SDK run passed all seven tests with zero skips. Each
delivery order repeated the counts above, one initial call, zero
duplicates and one changed revision. No external model was contacted.
