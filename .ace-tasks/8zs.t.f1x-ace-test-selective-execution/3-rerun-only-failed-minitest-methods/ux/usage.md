# Rerun only failed Minitest methods · Expected usage

## API surface

Diagnostic CLI and issue-specific result lineage. Example run IDs refer to fixture reports.

## Usage scenarios

### 1. Verify one repaired symptom

```sh
bin/ace-test --failed a932f15e --issue F01
```

In the fixture where F01 contains two repaired methods, both execute afresh and pass. The separate F02 remains unresolved in the original report.

### 2. Repeat all prior failures

```sh
bin/ace-test --failed a932f15e
```

All three original failures execute. The third still fails, so the new attempt exits 1. No passing sibling runs.

### 3. Preserve the cost boundary

```sh
bin/ace-test --failed c781062d
```

The source attempt used Feat. Expect exit 2 before execution and a suggestion to request `bin/ace-test feat --failed c781062d` explicitly.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
