# Toolchain record — Run 5

Every number in the Run 5 report comes from one of the compilers
listed here. All were built from source on the same machine on
2026-12-07/09.

## Machine

- macOS 25.6.0, arm64 (Apple Silicon), 10 CPUs
- Apple clang 21.0.0 (clang-2100.4.1.1), GNU Make 3.81
- CRuby 3.4.8 (mise) for the reference runs

## Compilers

| Role | Revision | `spinel --version` | Build |
|---|---|---|---|
| Run 4 (the compiler PR #350 was built with) | `fec188e828dd4f9e764732047ce0480a61cf6dad` | `spinel 2026.09.12+8698 (fec188e82) [apple clang 21.0.0 (cc)]` | `make deps && make`, 60 s |
| Run 5 pin | `c4af4ebb3d9275832f48b861bfb52e736ef462ca` | `spinel 2026.11.29+3648 (c4af4ebb3) [apple clang 21.0.0 (cc)]` | `make deps && make`, 47 s |
| Upstream master, 2026-12-08 | `e40bbbaf2fd0c01c3ac311d868afd21e432e9c2f` | `spinel 2026.11.29+3691 (e40bbbaf2) [apple clang 21.0.0 (cc)]` | `make deps && make` |
| Upstream master, 2026-12-09 — **the harness compiler** | `0d9ab3b1a` | `spinel 2026.11.29+4527 (0d9ab3b1a) [apple clang 21.0.0 (cc)]` | `make deps && make` |
| Master + `patches/0001` (fault A) — `fix` | `0d9ab3b1a` + 13 lines | same string | `git apply ../patches/0001-*.patch && make` |
| The same, with fault C's regression reverted — `rev` (an experiment, not a row) | `0d9ab3b1a` + `patches/0001` − `e038de3e6` | same string | `git revert --no-commit e038de3e6 && make` |

Source: <https://github.com/matz/spinel>, default branch `master`. The
clone lives in `.ace-local/spinel-aot/src` of the Run 5 worktree
(gitignored, regenerable); each revision is a `git worktree` of that
clone in `.ace-local/spinel-aot/<role>` (`src` is the clone itself at
the Run 4 revision, then `pin`, `master`, `fix`, `rev`).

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
both masters.

```sh
git -C .ace-local/spinel-aot/src worktree add --detach ../fix 0d9ab3b1a
git -C .ace-local/spinel-aot/fix apply "$PWD/.ace-bin/spinel-aot/patches/0001-Regexp-surface-stands-down-when-a-class-method-answers.patch"
make -C .ace-local/spinel-aot/fix deps && make -C .ace-local/spinel-aot/fix
```

Checked with it: the reproducer family of fault A (`repros/run.sh`;
faults B and C and the two psych differences stay, as they should),
Spinel's `test/poly_regexp_user_reader_same_name.rb` (the test of
#12931), and two families of Spinel's own suite run with and without
the patch — the 386 tests (395 on `0d9ab3b1a`) whose name matches
`regexp` / `boxed` / `poly_re`, and on `e40bbbaf2` the 714 `poly_*`
tests (710 on both; the same four `poly_io_*` programs fail on both and
do not involve a Regexp). The full suite is about 6,800 programs and
was not run.

The patch is applied by building the `fix` worktree; nothing else in
the harness depends on it.

## Where fault C's regression comes from

`git bisect` over upstream's first-parent history, from the Run 4
compiler (`fec188e8`, good) to the pin (`c4af4ebb3`, bad), with
`repros/registry_reaches_parser.rb` as the test: 13 steps, the first bad
commit `e038de3e6` (2026-12-06, "Bind a block parameter nothing typed as
a boxed argument of a typed callee", 14 lines in `src/analyze_pass.c`).
With those 14 lines reverted on master the reproducer is correct and
the test the commit added for #13898 still passes; the real program is
not, because of fault C's older trigger (`results/baseline.md`), which
is why the harness keeps the entry.

## Flag audit

The harness passes `--jobs=1` and a require gate (`--strict-require`
by default), and since ladder step 14 nothing else. Against
`spinel --help` of each compiler:

| Flag | Run 4 (`fec188e82`) | Pin (`c4af4ebb`) | Note |
|---|---|---|---|
| `--require-gate` | listed | **absent** | renamed upstream |
| `--strict-require` | absent | listed | the new name of the require gate |
| `--defer-refusals` | listed | listed | no longer passed: a refusal is a compile error now |
| `--rbs` | listed | listed | no longer passed: the program needs no seed |
| `--jobs` | listed | listed | |
| `--share-strings` | listed | absent | removed upstream |
| `-D NAME[=VALUE]` | absent | listed | compile-time constants for branch pruning |
| `--timing` | absent | listed | per-phase compile timings |

`build_full.sh` takes the gate flag from `REQUIRE_FLAG` and the
compiler path from `SPINEL`. The harness no longer serves the Run 4
compiler: it needed the patches step 1 removed. Its row in the baseline
was measured before that step.

## Packages the compiler ships

Two of the ladder steps replace a pilot shim with a package the compiler
ships and `require` resolves to (`packages/<name>` of the compiler
tree): `date` ("ruby/date's pure-Ruby implementation, vendored
unchanged") and `psych` ("YAML loading and dumping in Ruby", with
`yaml.rb` defining `YAML = Psych` as CRuby's yaml.rb does). A `-I` root
shadows a package: a file named `yaml.rb` on the search path is
required instead of the package, which is how the shim had held its
place.

## Reproducing a row

```sh
cd <worktree>
SPINEL=.ace-local/spinel-aot/fix/spinel LABEL=r5-final .ace-bin/spinel-aot/row.sh
SPINEL=.ace-local/spinel-aot/master/spinel LABEL=r5-unpatched .ace-bin/spinel-aot/row.sh   # 1/19, 10/51: fault A
SPINEL=.ace-local/spinel-aot/pin/spinel LABEL=r5-pin .ace-bin/spinel-aot/row.sh
```

`row.sh` builds (through `build_full.sh`), then runs the conformance
oracle, the CLI matrix and the benchmark on that one binary, the two
suites in four time zones. Logs of each row go to
`.ace-local/ace-aot/logs/<label>/` (`spinel-version.txt`, `flags.txt`,
`compile.log`, `conformance*.txt`, `matrix*.txt`, `bench.txt`, and the
row's `binary`); curated results go into this directory.
