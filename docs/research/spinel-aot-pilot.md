# Spinel AOT Pilot — ace-b36ts and ace-config compiled to native binaries

Runs 1–4: branch `spinel-aot-pilot` (PR cs3b/ace#350) · Run 5: branch
`spinel-aot-run5`, pushed to the PR · 2026-12-07/09 · macOS arm64

The numbers live in `.ace-bin/spinel-aot/results/` (`baseline.md`,
`ace-config.md`, `toolchain.md`) and are produced by the scripts beside
them; this document is the narrative. **Nothing of the pilot is on
`main`.**

## Status (end of Run 5)

| | CRuby binstub | Run 4 compiler `fec188e82` | before the ladder's steps 4–14 | now |
|---|---|---|---|---|
| conformance oracle / CLI matrix | the oracle | 19/19, 48/48 | 19/19, 51/51 | **19/19, 51/51**, four time zones |
| refusals deferred to run time | — | 12 | 0 (flag passed) | **0 (flag not passed)** |
| binary | — | 2.50 MB | 5.39 MB | 7.16 MB |
| `encode` start-up (median) | 260 ms | 4.9 ms | 5.7 ms | 7.3 ms |
| peak RSS, `encode` | 35.0 MB | 5.0 MB | 8.5 MB | 10.2 MB |
| gem source, lines added against `main` | — | 1,337 | 695 | **132** |
| workaround layer | — | 3,213 | 1,627 | **421** |

"Now" is matz/spinel master `0d9ab3b1a` (2026-12-09) plus a 13-line
patch of ours (fault A). On unpatched upstream the program is
mis-compiled. The oracle's reference is the CRuby CLI of `main`'s code.

**ace-config compiles too**: its own executable, from the real gem
sources, with no entry and no patch; it matches CRuby on 13 of 15
differential cases, the other two being `doctor`, which cannot answer the
LLM provider questions without ace-llm (`results/ace-config.md`).

## The three compiler faults

Each has a reduced reproducer and a run script in
`.ace-bin/spinel-aot/repros/` (`SPINEL=<compiler> repros/run.sh`), and a
prepared text in `repros/upstream/`.

**Fault A — a class method named like a Regexp method.** ace-b36ts
calls `Command.options` on a command class; `require "optparse"` brings
`OptionParser::Arguable#options`, an instance method of a module no
object extends. On a Class value the compiler cannot bound, the call is
compiled to `Regexp#options` alone and raises `NoMethodError`. Broken by
upstream PR #12931 (2026-11-30). **Filed as
[matz/spinel#14459](https://github.com/matz/spinel/issues/14459)** with
`patches/0001`, our candidate fix, which changes no outcome in 1,100
tests of Spinel's own suite run with and without it.

**Fault B — `attr_reader :day` beside `Time#day`.** Where a receiver may
be a Time or a class with a reader of that name, `day` is compiled to
the reader alone and the Time raises. Present with every compiler since
the Run 4 one. **Filed as
[matz/spinel#14458](https://github.com/matz/spinel/issues/14458).** The
pilot no longer meets it (the Date shim is gone); its family still costs
one copy-time patch.

**Fault C — a registry that reaches a Parser through a Class-or-instance
value.** The real `ace-b36ts` executable hands a registry module to
ace-support-cli's `Runner`. The Runner computes
`target.is_a?(Class) ? target : target.class`, gives it to a parser it
creates through a class held in an instance variable, and asks the
registry `const_defined?(:PROGRAM_NAME)`. Compiled, `respond_to?`
answers true and the call raises `NoMethodError` — for every command.
Two things together: a regression of 2026-12-06 (`git bisect` names
`e038de3e6`; its 14 lines reverted make a small program correct) and an
older mis-compilation, present with the Run 4 compiler, that needs a
`.new` on an instance-held class anywhere in the program. The bundled
`json` package has a variant of it that trips current master — and
ace-b36ts requires `"json"`. Reproducers
`repros/registry_reaches_parser.rb` and `repros/variable_class_new.rb`.
Text prepared (`repros/upstream/fault-c.md`), **not filed**. Fault C is
why the compiled build has an entry of its own and three static command
classes in `cli.rb`.

## Two differences in the compiler's psych package

`require "yaml"` resolves to a package Spinel ships now; it reads the
YAML our shim could not, and two differences from Psych remain, each
with a reproducer and a prepared text (not filed): a timestamp scalar
whose class the load permits raises `NotImplementedError` where Psych
answers a `Date` or a `Time`; for a key without its `:` the error's
column is the scanner's position, not the key's (5 malformed documents
of 10 differ). See `results/baseline.md`.

## What the compiled build is made of

| Layer | Lines now | Lines at Run 4 | What it is |
|---|---|---|---|
| copy-time patch build (`build_full.sh`) | 84 | 785 | one text patch on a staged copy of one gem (was 13 patches, 4 file operations, 5 gems staged) |
| shims | 131 | 825 | RubyGems stub (42), ace-llm stubs (85 + 4): `setup_doctor` reaches them; a standalone binary has no registry and no provider gem. Not a compiler workaround |
| entries | 74 | 266 | `entry_full.rb` (b36ts); ace-config compiles its own executable |
| gem source additions | 132 | 1,337 | 3 files of library code and 2 test files, +132 / −59 against `main` |
| **workaround layer** | **421** | **3,213** | **−87 %** |
| verification (not a workaround) | 650 | 273 | oracle, matrix, benchmark, ace-config matrix, `row.sh`, the probe |

The three support gems `ace-support-config`, `-core` and `-fs` are
`main`'s byte for byte. Of ace-b36ts, only `cli.rb` differs from `main`.

What remains, and why — one documented limit of the compiler and one
fault:

- `HelpCommand.build` and `VersionCommand.build` return an instance of a
  static class (71 lines, two tests adjusted). On `main` they build an
  anonymous class with `Class.new(Command) { … }` whose block captures
  the method's locals; the compiler refuses that
(`docs/limitations.md`). None of the 50 call sites in the repo's 25 CLI
libraries calls `.new` on what `build` returns — they register it and
the Runner dispatches it — so the change is compatible with all of them;
but it is a production API change made for a compiler, and the Captain
decides whether it stays on its merits.
- Three static command classes in `cli.rb` (53 lines) and the entry (74):
  fault C.
- One copy-time patch (25 of the 84 lines): fault B's family.

## Ladder

Each step is one commit, gated by the oracle 19/19 and the matrix 51/51
in four time zones, the CRuby suites of the gems it touches, and — from
step 4 on — the probe (`.ace-bin/spinel-aot/entry_probe.rb`: the places
in the support gems no CLI reaches, run under CRuby and compiled, 44
lines that must be identical).

| Step | Content | Result |
|---|---|---|
| — | dead code (Gate A entry, its build, the glue shim, a duplicate oracle) | **done, −601** |
| 1 | eleven copy-time patches and four file operations | **done, −510** (binary +638 KB) |
| — | Date shim readers written out (fault B) | **done** — superseded by step 6 |
| 2 | `FormatCodecs` back in its module; the API split undone | **done** |
| 3 | the encoder as on `main` — and a defect the oracle could not see | **done** |
| 4 | `each_with_object` (C) | **done** |
| 5 | five lowered files in the support gems (F): `reduce` with a block `return`, `self.class`, `Hash#merge`, `gsub!` with a block, `String#[range]`, `map(&:to_s)`, `Set` | **done** — the three support gems are `main`'s |
| 6 | **Date from the compiler's package** (E); the shims and the compiled-only calendar deleted | **done, a trade-off**: binary +1.09 MB |
| 7 | **YAML from the compiler's psych package** (E); the 372-line shim deleted | **done, a trade-off**: binary +0.71 MB |
| 8 | the `execute_compiled` patch goes: `EncodeCommand` compiles as it is (E) | **done** |
| 9 | `FormatCodecs` is `main`'s file: the 12 `result.freeze` are back, the hand-written time parsers were dead (A) | **done** |
| 10–11 | `Formats`, `ConfigResolver` are `main`'s files; `glue.rb` deleted (F) | **done** — ace-b36ts differs from `main` in `cli.rb` only |
| 12–13 | five files of ace-support-cli are `main`'s; the dead half of the static table dropped (D) | **done**; two limits stay |
| 14 | one staged gem, no RBS seed, no deferred refusals, ace-config's own executable (G) | **done** |
| — | the real `exe/ace-b36ts` instead of an entry (G) | **blocked by fault C** and by the `Class.new` limit: it compiles, and answers 1/19 |

### The trade-off of steps 6 and 7 — for review

Two hand-written shims (a 132-line calendar, a 372-line YAML subset)
are replaced by the compiler's own packages. What that buys: every
`Date` the encoder uses is CRuby's, the YAML reader is Psych's grammar
(compact lists of mappings, flow collections, anchors, block scalars —
the shim raised a syntax error on a `- key: value` item with a second
key), and 513 lines of ours are gone. What it costs, measured back to
back on a quiet machine: binary 5.39 → 7.16 MB (+33 %), `encode` 5.7 →
7.3 ms (the final tree's rows moved between 6.3 and 7.3 ms), peak RSS
8.5 → 10.2 MB. The binary still starts 36 times faster than the binstub.
Each step is one commit; reverting both restores the smaller binary and
the shims.

## Side findings in the gems (CRuby, independent of Spinel)

- **Fixed by ladder step 3.** The Run 1 lowering had removed the `.utc`
  normalisation from the gem itself, so on this branch — under CRuby
  too — a timestamp with a zone offset was encoded as its wall-clock
  time (`2025-01-06T12:30:00+01:00` gave `8c5ir0`; `main` gives
  `8c5h90`). The oracle had passed that case, because it compared the
  binary with the lowered CRuby of the same tree.
- `ace-b36ts` honours a flat `.ace/b36ts/config.yml` but silently
  ignores the wrapped form (a top-level `b36ts:` key) that the shipped
  defaults template tells users to place there — and so ignores its own
  `ace-b36ts/.ace-defaults/b36ts/config.yml`.
- On an uncaught `ArgumentError` the CRuby CLI prints a backtrace and
  the compiled binary does not: the stderr differences of a green row.

## History

- **Run 1–2 (2026-09-29, Gate A).** A thin entry dispatched commands
  itself around the generic frameworks: 1.27 MB, 19/19, 27 then 31 of 44
  CLI surface points. Dir.glob, timeout and OptionParser were shims.
- **Run 3 (Spinel 2026.09.12+8548).** Those three shims deleted (about
  520 lines): Spinel ships them natively. New refusals lowered in the
  gem source.
- **Run 4 (Spinel `fec188e82`).** The real Parser / TwoTierHelp /
  command-class stack compiled instead of the thin entry: 48/48, 2.5 MB,
  at the price of 13 copy-time patches and the static command table.
- **Run 5, first day (2026-12-07/08).** Worktree recreated and rebased,
  toolchain rebuilt, every number re-measured; two compiler faults found
  and reduced; ace-config made to compile; the patch layer cut from 13
  to 2. The Run 4 worktree, its scratch and its report had been lost —
  hence results being committed.
- **Run 5, second day (2026-12-09).** Faults A and B filed; master
  moved to `0d9ab3b1a` and the harness with it; the ladder's steps 4 to
  14: the gems back to `main` but for three files, the shims down to the
  two stubs a standalone binary needs, one patch left. Fault C found on
  the way, and the two psych differences.

## Spinel gaps that shaped the pilot

| Gap | Workaround in Run 1–4 | End of Run 5 |
|---|---|---|
| `class << self; include Module` | `FormatCodecs` moved into the encoder's singleton | works; the file is `main`'s |
| `Array#each_with_object` | rewritten at two sites and by a patch | works; both sites are `main`'s |
| `Class.new` with a block that captures locals | static command classes | **refused, documented**; the two help factories return an instance |
| a registry through a Parser (fault C) | static command table | **a regression of 2026-12-06 on top of an older mis-compilation**; static command classes and an entry |
| no Psych, no Date, no `Time.parse` | YAML and Date shims, an ISO-8601 parser in glue | the compiler ships `date`, `psych`, `time`; the shims are gone |
| a class method beside a same-named instance method | static command table, patch on `runner.rb` | fault A (#14459), our patch 0001 |
| a reader beside a same-named builtin method | readers written out by patches | fault B (#14458); one patch left |
| `.utc` on a Time argument, `String#[range]`, a multi-assignment, `.freeze` | lowered in the encoder | works; the encoder is `main`'s file |
| `respond_to?` duck typing, `Hash#merge`, `return` in a block, `instance_variable_set`, custom `+` / `-`, `String#split` | line-level lowering | works; every one of those lines is `main`'s |

## Distribution (unchanged from Run 1)

| | gems today | AOT binaries |
|---|---|---|
| runtime dep | Ruby ≥ 3.4 + bundler | none (libc/libm) |
| artifacts | gem files | one per platform: linux-x64, linux-arm64, mac-arm64 |
| cross-compile | n/a | ship C (`spinel -c`) and compile on target |
| macOS | n/a | codesign + notarize |
| fit | all gems | pure-compute CLIs first; LLM-shelling gems stay gems |

## Verdict

The thesis holds and is measured on a current compiler: the interpreter
is the specification, a differential oracle proves equivalence (19 + 51
cases byte-identical, in four time zones), and two CLIs — `ace-b36ts`
and `ace-config` — compile from sources that are `main`'s but for three
files. The workaround layer went from 3,213 lines to 421, and most of
what is left is not a compiler workaround at all but two stubs for what a
standalone binary cannot have. What stands between this and a production
channel: three compiler faults (two filed, one prepared), one documented
limit, a size trade-off to decide, and the distribution work nobody has
started.

One caution for whoever reads the oracle: it compares the binary with
the CRuby of the same tree. A lowering that changes CRuby's behaviour
hides in it — one did, for four runs.
