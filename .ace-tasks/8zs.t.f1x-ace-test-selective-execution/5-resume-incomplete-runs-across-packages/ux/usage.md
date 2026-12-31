# Resume incomplete runs across packages · Expected usage

## API surface

Resume CLI, evidence eligibility and maintained test instructions. Example run IDs refer to fixture reports.

## Usage scenarios

### 1. Finish after interruption

```sh
bin/ace-test --resume 9abb345e
```

In the three-package fixture, A completed, B was interrupted and C never started. Expect A reused, fresh B and C, and a new report linked to the interrupted attempt.

### 2. Recheck a changed input

```sh
bin/ace-test --resume 9abb345e
```

Change the helper used by A before resuming the interrupted fixture. All three groups run and the report gives the invalidation reason for A.

### 3. Keep a Feat attempt explicit

```sh
bin/ace-test feat --resume 6bac3991
```

The matching Feat fixture reruns its unresolved group. Omitting `feat` for this attempt exits 2 without starting any worker.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
