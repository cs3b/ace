# Check affected packages after repairs · Expected usage

## API surface

Ruby change selection, base selection and the agent-facing impact report.

## Usage scenarios

### 1. Inspect a shared dependency change

```sh
bin/ace-test --affected --plan
```

Changing the shared fixture selects packages A and B in the sample monorepo. The plan names the merge base, records a deferred Feat check and excludes independent package C. No method runs.

### 2. Check the final working tree

```sh
bin/ace-test --affected
```

After edits to both packages, the fixture records the union of affected Fast methods once. The result still lists the deferred Feat obligation.

### 3. Choose a local base explicitly

```sh
bin/ace-test --affected --base 90f893ce21754c182257f84468bec23f26fee1ea --plan
```

In a checkout lacking that commit, expect exit 2 naming the unknown base with no network or test activity. A locally available commit selects that exact baseline.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
