# ACE Test · Expected usage

Proposed CLI, configuration and agent workflow. Use actual report references in place of example IDs. Run these scenarios in a disposable repository using its pinned toolchain.

## 1. Check the repository without starting heavy work

```sh
mise exec -- bundle exec ace-test
mise exec -- bundle exec ace-test --affected --plan
```

The first command runs all declared Fast cases. The second explains the obligations for this change and which are deferred. It produces no execution proof. A successful Fast check in this example prints one line.

```text
PASS fast 186/186 fresh 186 reused 0 deferred 2 16.3s run 8zsabc .ace-local/test/reports/app/8zsabc/summary.json
```

## 2. Give one failure to one agent

A separate run reports three failed cases in two groups. Its issue index assigns F01 to a shared helper and F02 to an unrelated assertion.

```text
FAIL fast 3 failed 2 issues 14.6s run 8zsdef
F01 editor test/fast/editor_test.rb:42 · 2 failures
F02 cart test/fast/cart_test.rb:31 · 1 failure
.ace-local/test/reports/app/8zsdef/summary.json
```

Open the indicated summary and assign the linked F01 card to one agent. The card includes both exact case IDs, the first useful error, private log reference and reproduction command. After the repair, run the selections below from the same project.

```sh
mise exec -- bundle exec ace-test --failed 8zsdef --issue F01
mise exec -- bundle exec ace-test --affected
```

The first invocation reruns exactly the independent failed cases in F01. A deleted or ambiguous identity returns 2 before running anything. The second checks the final change and reports broader outstanding obligations. The coordinator retains F02 until separately resolved.

## 3. Complete an interrupted scope

```sh
mise exec -- bundle exec ace-test @demo/admin frontend --resume 8zsghi
mise exec -- bundle exec ace-test full --plan
```

The existing frontend result contributes only complete compatible groups. The runner executes failed, missing and invalidated groups, including the full isolation unit when required. Global coverage and browser obligations remain distinct. The Full plan is informational. A local request to execute Full exits 2 without starting heavy resources.
