# Repeat exact Vitest failures by identity · Expected usage

## API surface

CLI and agent workflow.

Set `RUN` to the concrete identifier from an isolated Fast run. Two independent files each declare A and B. The first file failed A under F01. The second failed B under F02.

## Usage scenarios

### 1. Reproduce one assigned issue

```sh
mise exec -- bundle exec ace-test --failed "$RUN" --issue F01
```

Expect one fresh execution of A in the first file. Before repair the assertion fails with exit 1. After repair the new run passes with exit 0. Both attempts link to the original run and leave F02 untouched.

### 2. Verify both repairs together

```sh
mise exec -- bundle exec ace-test --failed "$RUN"
```

Expect two passes after both fixes. The first file's B and second file's A have no execution markers. The result covers the two repaired cases only.

### 3. Reject an ambiguous row

```sh
mise exec -- bundle exec ace-test frontend packages/editor/src/rows.test.ts:42
```

The declaration at line 42 expands to three rows. Expect exit 2 with the three-way ambiguity and the next safe action. No case runs and no execution report is created. A fresh issue with a unique row can be selected explicitly.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
