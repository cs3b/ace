# Local PlayaGo.travel checks — Expected usage

## API surface

CLI, workspace selection and agent instructions. All examples use the pinned toolchain from an owned checkout.

## Usage scenarios

### Inspect Admin before execution

Check the frontend boundary without collecting coverage or starting a database.

```sh
mise exec -- bundle exec ace-test @playago/admin frontend --plan
```

Exit 0 for a valid inventory. The report lists the current Admin frontend cases and separate remaining obligations. At `44971de7` the frontend selection had 48 files and 538 cases.

### Request Fast in an integration-only package

```sh
mise exec -- bundle exec ace-test @playago/print
```

On the historical selection exit 2 explains that no Fast cases exist and suggests `mise exec -- bundle exec ace-test @playago/print feat`. No renderer starts.

### Resume an interrupted frontend run

Supply the previously recorded frontend run ID in `RUN_ID`.

```sh
mise exec -- bundle exec ace-test @playago/admin frontend --resume "$RUN_ID"
```

The result distinguishes retained and newly executed units. Shared setup requires a complete file where applicable. When the editor lacks proof of independence, `frontend --failed "$RUN_ID"` returns 2 with the exact failing row and a file-level suggestion. The operator chooses whether to run that file or resume the original group. Even a passing result leaves unrelated coverage and release checks outstanding.
