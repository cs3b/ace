# Select Playwright cases by browser project · Expected usage

## API surface

CLI and agent workflow.

The same local checkout scenario is registered in Chromium and WebKit. Each named fixture module selects one browser project. The current inventory is available.

## Usage scenarios

### 1. Inspect one project

```sh
mise exec -- bundle exec ace-test e2e --module checkout-webkit --plan
```

Expect exit 0 with WebKit scenarios and prerequisites in the plan. No browser, local server or case starts. No execution proof is issued.

### 2. Reproduce a browser regression

```sh
mise exec -- bundle exec ace-test e2e --module checkout-chromium e2e/cart.spec.ts:24
```

With the assertion deliberately broken, expect exit 1, one failed Chromium case, zero retries and the available trace in the private report. WebKit never starts.

### 3. Repair an independent case

```sh
mise exec -- bundle exec ace-test e2e --failed "$RUN" --issue F01
```

Set `RUN` to the failing run ID before invoking this command. After repair, expect one fresh Chromium pass. If the scenario has become part of a serial group, expect exit 2 with a group-level suggestion and no partial run. Omitting the explicit E2E target also returns 2.

See the [shared contract](../../contract.md). Carry these cases into the published usage guide during implementation.
