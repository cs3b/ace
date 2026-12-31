# Reject empty or misleading Minitest results · Expected usage

## API surface

Ruby CLI, suite exit status and execution evidence.

## Usage scenarios

### 1. Run one known fast test file

```sh
bin/ace-test ace-test-runner fast test/fast/molecules/selection_verifier_test.rb
```

Expect exit 0 on the passing fixture. The report lists only this file and a nonzero number of executed methods.

### 2. Reject a partial match before running anything

```sh
bin/ace-test ace-test-runner fast test/fast/molecules/selection_verifier_test.rb test/fast/missing_test.rb
```

Expect exit 2 naming `missing_test.rb`. No method from the existing file runs.

### 3. Distinguish a missing test from a failed assertion

```sh
bin/ace-test ace-probe fast
```

In the fixture where every method is skipped, expect exit 2 and a skipped count. Change one method to a failing assertion and allow the remaining skips. The next invocation exits 1 and identifies that method.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
