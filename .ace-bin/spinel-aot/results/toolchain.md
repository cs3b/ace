# Toolchain record — Run 5

Every number in the Run 5 report comes from one of the two compilers
listed here. Both were built from source on the same machine on
2026-12-07.

## Machine

- macOS 25.6.0, arm64 (Apple Silicon), 10 CPUs
- Apple clang 21.0.0 (clang-2100.4.1.1), GNU Make 3.81
- CRuby 3.4.8 (mise) for the reference runs

## Compilers

| Role | Revision | `spinel --version` | Build |
|---|---|---|---|
| Run 4 (the compiler PR #350 was built with) | `fec188e828dd4f9e764732047ce0480a61cf6dad` | `spinel 2026.09.12+8698 (fec188e82) [apple clang 21.0.0 (cc)]` | `make deps && make`, 60 s |
| Run 5 pin | `c4af4ebb3d9275832f48b861bfb52e736ef462ca` | `spinel 2026.11.29+3648 (c4af4ebb3) [apple clang 21.0.0 (cc)]` | `make deps && make`, 47 s |

Source: <https://github.com/matz/spinel>, default branch `master`. The
clone lives in `.ace-local/spinel-aot/src` of the Run 5 worktree
(gitignored, regenerable); the pin is a `git worktree` of that clone
in `.ace-local/spinel-aot/pin`.

Why this pin: it is the revision whose upstream changes were reviewed
for the Run 5 plan. It contains every merged fix cited in the plan
table, the newest being #14098 (`ba26d30f74bab204005314fe8fa80046b06f6ad2`,
merged 2026-12-07 07:43 UTC). The newest tag, `2026.11.29`, predates
the 2026-12-07 mixin fixes, so a tag cannot be used as the pin.

Both compilers pass a smoke test: `fib(24)` compiles and prints
`46368`, the same as CRuby.

## Flag audit

The harness passes `--jobs=1`, a require gate, `--defer-refusals` and
`--rbs`. Against `spinel --help` of each compiler:

| Flag | Run 4 (`fec188e82`) | Pin (`c4af4ebb`) | Note |
|---|---|---|---|
| `--require-gate` | listed | **absent** | renamed upstream |
| `--strict-require` | absent | listed | the new name of the require gate |
| `--defer-refusals` | listed | listed | |
| `--rbs` | listed | listed | |
| `--jobs` | listed | listed | |
| `--share-strings` | listed | absent | removed upstream |
| `-D NAME[=VALUE]` | absent | listed | compile-time constants for branch pruning |
| `--timing` | absent | listed | per-phase compile timings |

`build_full.sh` therefore takes the gate flag from `REQUIRE_FLAG`
(`--strict-require` by default) and the compiler path from `SPINEL`.

## Reproducing a row

```sh
cd <worktree>
SPINEL=<path-to-run4>/spinel LABEL=r4-rebuilt REQUIRE_FLAG=--require-gate \
  .ace-bin/spinel-aot/build_full.sh
SPINEL=<path-to-pin>/spinel LABEL=r5-baseline \
  .ace-bin/spinel-aot/build_full.sh
```

Logs of each build go to `.ace-local/ace-aot/logs/<label>/`
(`spinel-version.txt`, `flags.txt`, `compile.log`); curated results go
into this directory.
