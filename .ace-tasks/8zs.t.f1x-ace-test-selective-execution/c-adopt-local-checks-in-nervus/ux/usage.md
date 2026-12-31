# Local Nervus checks — Expected usage

## API surface

CLI, project selection and agent instructions. Run from an owned Nervus checkout using the project's locked tooling.

## Usage scenarios

### Check a bounded client change

Verify Goals and its shared client contracts exactly once.

```sh
mise exec -- bundle exec ace-test fast --module goals
```

A healthy run exits 0 and prints one line with a run ID, counts and report location. No DB or browser starts.

### Inspect a shared browser helper change

After editing `app/e2e/lib.ts`, find the dependent scenarios before requesting them.

```sh
mise exec -- bundle exec ace-test --plan --affected
```

A valid plan exits 0 and identifies affected browser specs as deferred work. No tests run and the plan supplies no proof.

### Reject a misspelled module

```sh
mise exec -- bundle exec ace-test fast --module goasl
```

Exit 2 names the unresolved module and points to available choices. No default suite runs.
