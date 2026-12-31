# Report failures within one kilobyte · Expected usage

## API surface

CLI output, agent issue cards and report links.

## Usage scenarios

### 1. Read a single success line

```sh
bin/ace-test ace-test-runner
```

A passing package yields one line with the run ID, counts, time and report path. No progress or child logs reach the terminal.

### 2. Delegate one cause from many failures

```sh
bin/ace-test-suite --target fast
```

In the fixture where 40 cases depend on one broken setup, the summary links one shared cause and distinguishes blocked work. Each independent assertion receives its own card. Combined output fits five lines and 1,024 bytes.

### 3. Keep hidden failures accessible

```sh
bin/ace-test ace-probe fast --max-display 1
```

With fail-fast and stop thresholds disabled in the fixture and 100 independent failing methods, expect exit 1, at most one visible issue and 100 complete cards reachable through the report index.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
