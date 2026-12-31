# Nervus protected verification — Expected usage

## API surface

CLI and controller evidence. The controller provides protected job identity and the acknowledgement channel. Neither is entered by the agent.

## Usage scenarios

### Inspect the required work

```sh
bundle exec ace-test full --plan
```

A valid plan exits 0 with a report location. It identifies required groups and pending obligations without acquiring deployment authority or executing tests.

### Verify protected main

Use the approved pilot job with matching source and isolated fixtures. The protected launcher provides the read-only job file, CI context and live supervisor channel. The following command is the worker entry point.

```sh
bundle exec ace-test full
```

A complete successful run exits 0. The controller independently confirms the inventory, process exit, group checkpoints and cleanup. An assertion failure exits 1 with a bounded issue summary. Neither result promotes traffic.

### Refuse an untrusted request

From an ordinary checkout with no protected job, request the same target.

```sh
CI=1 mise exec -- bundle exec ace-test full
```

Exit 2 explains the missing protected context before any heavy job runs. No new grant is issued.
