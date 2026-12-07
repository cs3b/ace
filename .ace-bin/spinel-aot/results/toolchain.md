# Toolchain record — Run 5

Every number in the Run 5 report comes from one of the compilers
listed here. All were built from source on the same machine on
2026-12-07/08.

## Machine

- macOS 25.6.0, arm64 (Apple Silicon), 10 CPUs
- Apple clang 21.0.0 (clang-2100.4.1.1), GNU Make 3.81
- CRuby 3.4.8 (mise) for the reference runs

## Compilers

| Role | Revision | `spinel --version` | Build |
|---|---|---|---|
| Run 4 (the compiler PR #350 was built with) | `fec188e828dd4f9e764732047ce0480a61cf6dad` | `spinel 2026.09.12+8698 (fec188e82) [apple clang 21.0.0 (cc)]` | `make deps && make`, 60 s |
| Run 5 pin | `c4af4ebb3d9275832f48b861bfb52e736ef462ca` | `spinel 2026.11.29+3648 (c4af4ebb3) [apple clang 21.0.0 (cc)]` | `make deps && make`, 47 s |
| Upstream master at execution time | `e40bbbaf2fd0c01c3ac311d868afd21e432e9c2f` | `spinel 2026.11.29+3691 (e40bbbaf2) [apple clang 21.0.0 (cc)]` | `make deps && make` |
| Master + `patches/0001` (fault A) | `e40bbbaf2` + 13 lines | same string | `git apply ../patches/0001-*.patch && make` |

Source: <https://github.com/matz/spinel>, default branch `master`. The
clone lives in `.ace-local/spinel-aot/src` of the Run 5 worktree
(gitignored, regenerable); each revision is a `git worktree` of that
clone in `.ace-local/spinel-aot/<role>` (`pin`, `master`, `fix`).

Why this pin: it is the revision whose upstream changes were reviewed
for the Run 5 plan. It contains every merged fix cited in the plan
table, the newest being #14098 (`ba26d30f74bab204005314fe8fa80046b06f6ad2`,
merged 2026-12-07 07:43 UTC). The newest tag, `2026.11.29`, predates
the 2026-12-07 mixin fixes, so a tag cannot be used as the pin.

All compilers pass a smoke test: `fib(24)` compiles and prints
`46368`, the same as CRuby.

## Local patch

`patches/0001-Regexp-surface-stands-down-when-a-class-method-answers.patch`
is a candidate fix for a compiler fault that mis-compiles ace-b36ts on
every compiler since #12931 (`results/baseline.md`, fault A). It is
**ours, not upstream's**: it is applied only to the `fix` worktree and
is reported as such in every table row. It applies to the pin and to
master.

```sh
git -C .ace-local/spinel-aot/src worktree add --detach ../fix e40bbbaf2
git -C .ace-local/spinel-aot/fix apply "$PWD/.ace-bin/spinel-aot/patches/0001-Regexp-surface-stands-down-when-a-class-method-answers.patch"
make -C .ace-local/spinel-aot/fix deps && make -C .ace-local/spinel-aot/fix
```

Checked with it: the three programs in `repros/` (fault A only; fault B
stays), Spinel's `test/poly_regexp_user_reader_same_name.rb` (the test
of #12931), and two families of Spinel's own suite run with and without
the patch — the 386 tests whose name matches `regexp` / `boxed` /
`poly_re` (386 expected outputs on both compilers) and the 714 `poly_*`
tests (710 on both; the same four `poly_io_*` programs fail on both and
do not involve a Regexp). The full suite is about 6,800 programs and
was not run.

The patch is applied by building the `fix` worktree; nothing else in
the harness depends on it.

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
SPINEL=.ace-local/spinel-aot/src/spinel LABEL=r4-rebuilt REQUIRE_FLAG=--require-gate \
  .ace-bin/spinel-aot/row.sh
SPINEL=.ace-local/spinel-aot/pin/spinel LABEL=r5-pin .ace-bin/spinel-aot/row.sh
SPINEL=.ace-local/spinel-aot/fix/spinel LABEL=r5-fix .ace-bin/spinel-aot/row.sh
```

`row.sh` builds (through `build_full.sh`), then runs the conformance
oracle, the CLI matrix and the benchmark on that one binary. Logs of
each row go to `.ace-local/ace-aot/logs/<label>/` (`spinel-version.txt`,
`flags.txt`, `compile.log`, `conformance.txt`, `matrix.txt`, `bench.txt`,
and the row's `binary`); curated results go into this directory.
