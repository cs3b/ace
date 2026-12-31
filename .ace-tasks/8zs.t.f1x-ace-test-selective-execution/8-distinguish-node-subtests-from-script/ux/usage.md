# Distinguish Node subtests from script checks · Expected usage

## API surface

CLI and project configuration.

The fixture declares a Node file with two nested suites, a Vitest file with the same extension and a separate asset consistency check.

## Usage scenarios

### 1. Isolate a failing Node subtest

```sh
mise exec -- bundle exec ace-test fast scripts/routes.test.mjs
```

The “public” and “private” suites both contain a child named “save”. Only the private child fails. Expect exit 1 and one actionable failure group. Its report shows the full nested path. No Vitest case executes.

### 2. Repeat the exact case

```sh
mise exec -- bundle exec ace-test --failed "$RUN" --issue F01
```

Set `RUN` to the preceding run ID before invoking this command. With unique nested selection supported, expect the repaired private child to run alone and pass. If a dynamically registered duplicate makes that impossible to guarantee, expect exit 2 and a file-level suggestion without an automatic retry.

### 3. Verify a script result

```sh
mise exec -- bundle exec ace-test assets
```

Expect exit 0 for a successful declared check. The report records one completed operation and zero test cases even if the script prints “100 tests passed”. Missing runtime prerequisites return 2.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
