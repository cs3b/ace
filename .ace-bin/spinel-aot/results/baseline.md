# Baseline — Run 5

ace-b36ts compiled with four compilers from one tree (branch
`spinel-aot-run5`, the Run 4 copy-time patches and shims in place; the
R5-green row adds the one shim change described under fault B). The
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

Benchmark (median of 20 runs, median peak RSS of 5; the machine was
shared, load average above 10, so times are indicative):

| Row | `config` | `decode 8c5ir0` | `encode` |
|---|---|---|---|
| R4-rebuilt | 3.59 ms / 4,496 KB | 4.95 ms / 4,880 KB | 4.87 ms / 5,008 KB |
| R5-green | 7.53 ms / 6,752 KB | 12.01 ms / 7,216 KB | 6.83 ms / 8,432 KB |
| binstub, CRuby 3.4.8 | — | — | ~255 ms / 35,024 KB |
| `exe/ace-b36ts`, CRuby 3.4.8 | — | — | ~98 ms / 23,712 KB |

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
