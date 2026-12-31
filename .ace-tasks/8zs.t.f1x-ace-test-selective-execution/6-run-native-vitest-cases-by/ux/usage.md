# Run native Vitest cases by workspace · Expected usage

## API surface

CLI and project configuration.

The fixture declares two Fast cases, three frontend cases and one integration case in `@demo/editor`. A sibling package owns a file with the same basename. The inventory is current. The editor uses its own Vitest installation and has no Ruby test directory. Without a Fast declaration, the package invocation must instead return 2 with the missing configuration named.

## Usage scenarios

### 1. Preview the frontend scope

```sh
mise exec -- bundle exec ace-test @demo/editor frontend --plan
```

Expect exit 0 and a plan for three cases in the editor project. No test, browser, coverage collection or database setup starts. The plan carries no execution proof.

### 2. Run a package during editing

```sh
mise exec -- bundle exec ace-test @demo/editor
```

Expect one success line with two Fast passes and a report reference. No sibling files or expensive targets run.

### 3. Diagnose a UI regression

```sh
mise exec -- bundle exec ace-test @demo/editor frontend
```

With one deliberately failing assertion, expect exit 1, two passes and one failure. The issue report identifies its project, suite path, source location and short assertion message. Fix the assertion and repeat to see three passes.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
