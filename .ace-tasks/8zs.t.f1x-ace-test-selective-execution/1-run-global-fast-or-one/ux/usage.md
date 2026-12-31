# Run global Fast or one package · Expected usage

## API surface

Test selection CLI, package and module declarations, suite workers and read-only inspection.

## Usage scenarios

### 1. Check every Fast case from a nested directory

From the fixture root, keep the same executable when changing directories.

```sh
runner="$PWD/bin/ace-test"
"$runner"
(cd ace-test-runner/test && "$runner")
```

In a fixture with two Fast packages and one integration-only package, the root command and the same executable called from a nested directory run both Fast sets exactly once. The result names the exclusion in its report.

### 2. Inspect a package before running it

```sh
bin/ace-test ace-test-runner --list
bin/ace-test ace-test-runner fast --plan
```

The first command summarizes declared scopes. The second identifies only the approved Fast files for that package. Both exit 0 without test execution or a passing test receipt.

### 3. Reject a package with no Fast cases

```sh
bin/ace-test ace-renderer
```

In a fixture with only Feat coverage, expect exit 2 and a suggestion to invoke `bin/ace-test ace-renderer feat`. No renderer starts.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
