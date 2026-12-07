# Baseline — Run 5

ace-b36ts compiled with four compilers from one tree (branch
`spinel-aot-run5`, the Run 4 copy-time patches and shims in place). The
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
| R4-rebuilt | `fec188e82` (2026-09-12) | 12 deferred | 2,502,176 B | 17 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-pin | `c4af4ebb3` (2026-12-07) | 0 | 4,608,384 B | 37 s | 1/19 | 10/48 | 0/19, 5/48 |
| R5-master | `e40bbbaf2` (2026-12-08) | 0 | 4,609,600 B | 35 s | 1/19 | 10/48 | 0/19, 5/48 |
| R5-master + patch 0001 | `e40bbbaf2` + `patches/0001` | 0 | 4,683,584 B | 36 s | 7/19 | 24/48 | 6/19, 21/48 |

Benchmark (median of 20 runs, median peak RSS of 5; the machine was
shared, load average 20+, so times are indicative):

| Row | `config` | `decode 8c5ir0` | `encode` |
|---|---|---|---|
| R4-rebuilt | 3.59 ms / 4,496 KB | 4.95 ms / 4,880 KB | 4.87 ms / 5,008 KB |
| R5-master + patch 0001 | 5.02 ms / 6,720 KB | 4.69 ms / 7,200 KB | error path (fault B) |
| binstub, CRuby 3.4.8 | — | — | ~255 ms / 35,024 KB |
| `exe/ace-b36ts`, CRuby 3.4.8 | — | — | ~98 ms / 23,712 KB |

The rows R5-pin and R5-master print `undefined method 'options'` for
every command, so their encode and decode timings are error paths and
are not listed.

## What the rows say

1. **No refusal is left.** Run 4 deferred 12 (`--defer-refusals`, never
   executed); every 2026-12 compiler compiles the program with none.
2. **The binary nearly doubled upstream**: 2.50 MB to 4.61 MB for the
   same Ruby, and `config` needs 6.7 MB instead of 4.5 MB of RSS. This
   is a property of the compiler, not of our tree.
3. **Current upstream mis-compiles the program.** Two compiler faults
   account for every failing case. Both have a reduced reproducer in
   `repros/`.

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

### Fault B — a Time method beside a reader of the same name

The Date shim's `CompactDate` has `attr_reader :year, :month, :day`,
and the encoder methods take a Time. Where the receiver may be either,
`year` and `month` are answered for both and `day` only for the
`CompactDate`: the Time raises `NoMethodError`. This blocks every
encode case (12 of 19 and 24 of 48).

- Reproducer: `repros/time_day_beside_user_reader.rb` (17 lines).
- Present with **all four** compilers, including the Run 4 one, whose
  source patches were shaped around it.
- Not reduced to a compiler location yet; no patch.

## Consequences for the de-shim ladder

The ladder's gate is 19/19 and 48/48 on the compiler that also contains
the December fixes the ladder steps cite, so every step is blocked
until fault B is fixed (upstream or in `patches/`). Fault A alone moves
the current upstream from 1/19 and 10/48 to 7/19 and 24/48.
