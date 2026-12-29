# PlayaGo.travel Forgejo comparison — Expected usage

## API surface

CLI, isolated job environment and redacted pilot summary. Commands run within the trusted controller, using its pinned checkout and baseline.

## Usage scenarios

### Check the empty worker

Start in `/opt/playago` before loading application source. Exercise the image’s host check with the same environment as the operator runbook.

```sh
env -i HOME=/nonexistent PATH=/usr/local/bin:/usr/lib/postgresql/16/bin:/usr/bin:/bin \
  python3 -B -m scripts.verification.forgejo_pilot --check-host
```

The controller reports `host-only` on success. A missing dependency stops the pilot before collection. No application result or release approval exists.

### Compare a complete run

On an approved pilot revision, exercise the installed test command inside the application verification stage. Do not start a second full job.

```sh
bundle exec ace-test full
```

A successful test command exits 0. The operator report remains incomplete until all required application and independent checks finish. Even a complete pilot reports `qualifiesRelease: false`.

### Preserve a failure after worker teardown

Repeat in an isolated negative fixture with one intentionally failing editor parameter.

```sh
bundle exec ace-test full
```

Exit 1 identifies an issue and a sanitized report with the exact parameter and stage. Later stages remain unexecuted where required. Raw logs disappear with the worker and the existing Mac hold remains unchanged.
