# ace-watch usage acceptance contract (draft, not shipped)

All examples describe the future installed executable. The present 0.5.0 gem
does not provide these commands. Complete phase a before implementation.

## Operate Eyes without a harness

From the selected project directory:

```sh
ace-watch --actor self eyes start --config eyes.json
ace-watch --actor self eyes observe
ace-watch --actor self eyes status --json
ace-watch --actor self eyes ack event1 --revision EXACT_TOKEN_FROM_STATUS
ace-watch --actor self eyes process-reports
```

Start validates configuration and observes once. Repeating an unchanged
observation prints no event and invokes no model. JSON status supplies the
exact ACK token; a newer racing revision remains pending. Failed processing
remains pending and retry uses the existing receipt owner without duplicate effects.
Unknown or ambiguous ids fail without mutation. Human-readable status stays short.

## Run watches and loops from the terminal

```sh
ace-watch --actor self watch add build --path ./build.log --message 'Inspect build change'
ace-watch --actor self loop add reminder --interval 60 --message 'Inspect outstanding work'
ace-watch --actor self watch list
ace-watch --actor self loop list
ace-watch --actor self run
```

The runner stays in the foreground and prints bounded changes. An unchanged
file stays quiet; a real edit produces its delta. In another terminal, removing
the definition stops its live handle. A second runner for the same actor fails
clearly; interrupting the first releases ownership. No daemon or model is started.

## Recover without losing the newer failure

```sh
ace-watch --actor self eyes status
ace-watch --actor self eyes resume --quota-verified
ace-watch --actor self eyes deadline review1 attempt2 1794950000000
ace-watch --actor self eyes cancel review1
ace-watch --actor self eyes retire
```

Resume is an explicit owner assertion after quota/readiness verification, not
an automatic quota reset. Restart retains pending work and ACKs. Pi may attach
to the same actor through the public contract; terminal inspection cannot
authorize an unseen model ACK or suppress required adapter delivery.
