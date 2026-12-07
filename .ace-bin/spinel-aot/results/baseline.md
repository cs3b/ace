# Baseline — Run 5

ace-b36ts compiled with four compilers from one tree (branch
`spinel-aot-run5`; R4-rebuilt, R5-pin and R5-master use the Run 4
patches and shims as they were, R5-green adds one shim change and
R5-ladder1 the harness of ladder step 1, both described below). The
oracle is `$WT/bin/ace-b36ts` under CRuby 3.4.8: stdout and exit code
must be byte-identical (pass), stderr is tallied separately.

Each row is produced by one command:

```sh
SPINEL=<compiler> LABEL=<row> .ace-bin/spinel-aot/row.sh
```

Raw outputs (build, conformance, matrix, bench, the binary) stay in
`.ace-local/ace-aot/logs/<row>/`.

## Rows

| Row | Compiler | Refusals | Binary | Compile | Conformance | CLI matrix | stderr identical |
|---|---|---|---|---|---|---|---|
| R4-rebuilt | `fec188e82` (2026-09-12) | 12 deferred | 2,502,144 B | 20 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-pin | `c4af4ebb3` (2026-12-07) | 0 | 4,608,384 B | 37 s | 1/19 | 10/48 | 0/19, 5/48 |
| R5-master | `e40bbbaf2` (2026-12-08) | 0 | 4,609,600 B | 35 s | 1/19 | 10/48 | 0/19, 5/48 |
| R5-master + patch 0001 | `e40bbbaf2` + `patches/0001` | 0 | 4,683,584 B | 36 s | 7/19 | 24/48 | 6/19, 21/48 |
| R5-green | `e40bbbaf2` + `patches/0001` + the Date shim's readers written out | 0 | 4,683,280 B | 38 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-ladder1 | R5-green + the harness of ladder step 1 | 0 | 5,321,872 B | 36 s | **19/19** | **48/48** | 18/19, 45/48 |

Benchmark (median of 20 runs, median peak RSS of 5; the machine was
shared, load average above 10, so times are indicative):

| Row | `config` | `decode 8c5ir0` | `encode` |
|---|---|---|---|
| R4-rebuilt | 3.59 ms / 4,496 KB | 4.95 ms / 4,880 KB | 4.87 ms / 5,008 KB |
| R5-green | 3.99 ms / 6,704 KB | 4.43 ms / 7,200 KB | 5.37 ms / 8,416 KB |
| R5-ladder1 (below) | 3.97 ms / 6,800 KB | 4.39 ms / 7,216 KB | 5.51 ms / 8,448 KB |
| binstub, CRuby 3.4.8 | — | — | 228 ms / 35,040 KB |
| `exe/ace-b36ts`, CRuby 3.4.8 | — | — | 90 ms / 23,760 KB |

R5-green, R5-ladder1 and the comparators were measured back to back at
load 3–4; the R4-rebuilt figures at load 20+ and are therefore
optimistic for that row. The native binary starts 42 times faster than
the binstub and needs a quarter of its memory.

The rows R5-pin, R5-master and R5-master + patch 0001 print an
uncaught error for most commands, so their timings are error paths and
are not listed. The four stderr differences of a green row are CRuby
backtraces of an uncaught `ArgumentError`, which the binary does not
print (product behaviour, not a compiler difference).

## What the rows say

1. **No refusal is left.** Run 4 deferred 12 (`--defer-refusals`, never
   executed); every 2026-12 compiler compiles the program with none.
2. **The binary nearly doubled upstream**: 2.50 MB to 4.61 MB for the
   same Ruby, and `config` needs 6.7 MB instead of 4.5 MB of RSS. This
   is a property of the compiler, not of our tree.
3. **Current upstream mis-compiles the program.** Two compiler faults
   account for every failing case. Both have a reduced reproducer in
   `repros/`; one is fixed by a local patch, one is avoided in a shim.

### Fault A — a class method named like a Regexp method

`Command.options` is a class method; `require "optparse"` (which
ace-support-cli's parser really uses) brings
`OptionParser::Arguable#options`, an instance method of a module no
object of the program extends. On a Class value the compiler cannot
bound (`Runner#call` computes it as `target.is_a?(Class) ? target :
target.class`) the call `command_class.options` is compiled to
`Regexp#options` alone and raises `NoMethodError` for the class.

- Reproducers: `repros/class_method_named_like_regexp_method.rb` (18
  lines) and `..._runner.rb` (the Runner shape, correct with the Run 4
  compiler, broken by upstream PR #12931).
- Mechanism: `cplan_cls_value_arm` stands the class-method dispatch
  down because a class of the program has an instance arm of the name
  (`cplan_boxed_own_arm`), expecting the general dispatch to arm the
  class methods with it — but the Regexp surface in `emit_poly_call`
  answers the call first.
- Fix: `patches/0001-Regexp-surface-stands-down-when-a-class-method-answers.patch`
  (13 lines). It applies to `c4af4ebb3` and to `e40bbbaf2`.
- Evidence: the whole reproducer family passes (including an older
  shape that failed to compile with every compiler since `fec188e8`);
  Spinel's own test for #12931
  (`test/poly_regexp_user_reader_same_name.rb`) and the other 385
  `regexp` / `boxed` tests of its suite give the expected output with
  and without the patch.
- Live at upstream master `e40bbbaf2` (2026-12-08). Not reported yet.

### Fault B — a Time method beside an `attr_reader` of the same name

The Date shim's `CompactDate` had `attr_reader :year, :month, :day`,
and the encoder methods take a Time. Where the receiver may be either,
`time.day` is compiled to the reader's switch alone and the Time raises
`NoMethodError`. This blocked every encode case (12 of 19 and 24 of
48).

- Reproducer: `repros/time_day_beside_user_reader.rb` (28 lines with
  its comments).
- Present with **all four** compilers, including the Run 4 one, whose
  source patches were shaped around it.
- The trigger is `attr_reader`: with `def day; @day; end` the same
  program is correct with every compiler. Only `day` is affected;
  `year` and `month` keep their Time arm as readers too.
- Avoided on our side: `shims/compact_date.rb` writes its three readers
  out (same semantics). No compiler patch; not reduced to a compiler
  location.

## Consequences for the de-shim ladder

The ladder's gate is 19/19 and 48/48 on a compiler that also contains
the December fixes the ladder steps cite. **R5-green meets it**: the
`.ace-local/spinel-aot/fix` compiler (upstream master `e40bbbaf2` plus
`patches/0001`) with the Date shim's readers written out. Every ladder
step is measured on that compiler and on the Run 4 one.

Without our patch, current upstream needs fault A fixed before any
step can be verified; that is the upstream report to make.

## Ladder — step 1: the copy-time patches

Run 4 applied 13 text patches and four file operations to a staged
copy of the gem sources. A sweep on the R5-green compiler built the
program once without each patch and ran both suites
(`.ace-local/ace-aot/logs/sweep/summary.txt`):

| Patch | What it did | Without it |
|---|---|---|
| 1 | `EncodeCommand.execute` → `execute_compiled` | **needed** — 6/19, 25/48 |
| 2 | `setup_doctor`: `Time.parse` branch stubbed | 19/19, 48/48 |
| 3 | `setup_doctor`: `Hash#merge` → `dup` + `each` | 19/19, 48/48 |
| 4 | `ConfigSummaryMixin`: `gem_class` dispatch stubbed | 19/19, 48/48 |
| 5 | `usage.rb`: `all_commands` guarded | not judged alone: patch 6 anchors on its text |
| 6 | `usage.rb`: `duck_commands` call dropped | 19/19, 48/48 |
| 8 | constants written with absolute paths | 19/19, 48/48 |
| 12 | `runner.rb`: `resolve_target` guarded | 19/19, 48/48 |
| 13 | `parser.rb`: `rich_help?`, `accepts_args_keyword?` guarded | 19/19, 48/48 |
| 14 | `Array#each_with_object` rewritten | 19/19, 48/48 |
| 15 | `command.rb`: `attr_reader :description` written out | **needed** — 19/19, 44/48 (the four `--help` cases) |
| 16 | `banner.rb`: `respond_to?` guards removed | not judged alone: patch 17 anchors on its text |
| 17 | `parser.rb` / `banner.rb`: a mono-typed stash | 19/19, 48/48 |

Then together, since patches depend on each other's anchors:

| Build | Result |
|---|---|
| only patches 1 and 15 | 19/19, 48/48 |
| only 1 and 15, and the tracked `config_resolver.rb` instead of the compiled variant | 19/19, 48/48 |
| only 1 and 15, and `compact_id_encoder_api.rb`, `compact_date.rb` and its `require_relative` kept | 19/19, 48/48 |

**Removed:** patches 2, 3, 4, 5, 6, 8, 12, 13, 14, 16, 17 and all four
file operations. `build_full.sh` went from 704 to 194 lines (−510).

| | before the step | after the step |
|---|---|---|
| binary | 4,683,280 B | 5,321,872 B (+13.6 %) |
| encode / config median | 5.37 / 3.99 ms | 5.51 / 3.97 ms |
| peak RSS | 8,416 / 6,704 KB | 8,448 / 6,800 KB |

**Trade-off:** the binary grows by 638 KB because the removed patches
cut CRuby-only code out by hand (dead `doctor` paths, duck-typed
registries, `respond_to?` guards). Start-up time and memory do not
change. Whether 510 fewer workaround lines are worth 638 KB is a
decision for review; the step is one commit and can be reverted alone.

**Still needed:** patch 1 (the CRuby `execute` path compiles now but
answers differently — the `Time.parse` grammar family) and patch 15
(an `attr_reader` on a poly class value, the family of fault B). Each
keeps its reason in `build_full.sh`.

The Run 4 compiler needed every one of the removed patches; the harness
no longer serves it. Its row above was measured before this step.
