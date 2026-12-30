# Baseline — Run 5

ace-b36ts compiled from one tree (branch `spinel-aot-run5`) with the
compilers of December. The rows up to R5-ladder3 were measured when
upstream master was `e40bbbaf2` (2026-12-08); the ladder steps 4 to 14
were measured after master moved to `0d9ab3b1a` (2026-12-09), on the
harness compiler `.ace-local/spinel-aot/fix`: that master plus
`patches/0001`. The oracle is `$WT/bin/ace-b36ts` under CRuby 3.4.8:
stdout and exit code must be byte-identical (pass), stderr is tallied
separately.

Each row is produced by one command (the two suites in the machine's
zone and in three more):

```sh
SPINEL=<compiler> LABEL=<row> .ace-bin/spinel-aot/row.sh
```

Raw outputs (build, conformance, matrix, bench, the binary) stay in
`.ace-local/ace-aot/logs/<row>/`.

## Rows

| Row | Tree / compiler | Refusals | Binary | Compile | Conformance | CLI matrix | stderr identical |
|---|---|---|---|---|---|---|---|
| R4-rebuilt | Run 4 tree, `fec188e82` (2026-09-12) | 12 deferred | 2,502,144 B | 20 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-pin | Run 4 tree, `c4af4ebb3` (2026-12-07) | 0 | 4,608,384 B | 37 s | 1/19 | 10/48 | 0/19, 5/48 |
| R5-master | Run 4 tree, `e40bbbaf2` (2026-12-08) | 0 | 4,609,600 B | 35 s | 1/19 | 10/48 | 0/19, 5/48 |
| R5-master + patch 0001 | `e40bbbaf2` + `patches/0001` | 0 | 4,683,584 B | 36 s | 7/19 | 24/48 | 6/19, 21/48 |
| R5-green | + the Date shim's readers written out | 0 | 4,683,280 B | 38 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-ladder1 | + the harness of ladder step 1 | 0 | 5,321,872 B | 36 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-ladder2 | + ladder step 2 (`FormatCodecs` in its module) | 0 | 5,359,008 B | 36 s | **19/19** | **48/48** | 18/19, 45/48 |
| R5-ladder3 | + ladder step 3 (encoder as on `main`; reference is `main`'s behaviour) | 0 | 5,342,416 B | 36 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-master-1209 | Run 5 as committed at `76a6de07f`, `0d9ab3b1a` + `patches/0001` | 0 | 5,391,552 B | 40 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder4 | + step 4 (`each_with_object`) | 0 | 5,391,536 B | 38 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder5 | + step 5 (five files in the support gems) | 0 | 5,391,296 B | 36 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder6 | + step 6 (Date from the compiler's package) | 0 | 6,481,936 B | 49 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder7 | + step 7 (YAML from the compiler's psych package) | 0 | 7,190,528 B | 55 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder8 | + step 8 (no `execute_compiled` patch) | 0 | 7,167,376 B | 54 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder9 | + step 9 (`FormatCodecs` is `main`'s file) | 0 | 7,166,112 B | 57 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder11 | + steps 10 and 11 (`Formats`, `ConfigResolver` are `main`'s files; no glue) | 0 | 7,163,312 B | 52 s | **19/19** | **51/51** | 18/19, 48/51 |
| R5-ladder13 | + steps 12 and 13 (five files of ace-support-cli; the dead table dropped) | 0 | 7,161,008 B | 54 s | **19/19** | **51/51** | 18/19, 48/51 |
| **R5-final** | + step 14 (one staged gem, no RBS seed, no deferred refusals) | **0** | **7,160,848 B** | 54 s | **19/19** | **51/51** | 18/19, 48/51 |

Every green row from R5-ladder3 on was also run under
`TZ=Europe/Warsaw`, `America/Los_Angeles` and `Asia/Kolkata`: the same
result in each.

Benchmark (median of 20 runs, median peak RSS of 5; the machine was
shared, so times are indicative):

| Row | `config` | `decode 8c5ir0` | `encode` |
|---|---|---|---|
| R4-rebuilt (load 20+) | 3.59 ms / 4,496 KB | 4.95 ms / 4,880 KB | 4.87 ms / 5,008 KB |
| R5-green | 3.99 ms / 6,704 KB | 4.43 ms / 7,200 KB | 5.37 ms / 8,416 KB |
| R5-ladder3 | 4.04 ms / 6,880 KB | 4.54 ms / 7,376 KB | 5.34 ms / 8,640 KB |
| R5-master-1209, before the steps below | — | — | 5.70 ms / 8,512 KB |
| R5-ladder4, `each_with_object` | 5.39 ms / 6,768 KB | 4.59 ms / 7,248 KB | 5.48 ms / 8,464 KB |
| R5-ladder6, Date from the package | 5.60 ms / 8,656 KB | 6.45 ms / 9,152 KB | 5.93 ms / 9,264 KB |
| R5-ladder7, YAML from psych | 7.91 ms / 8,816 KB | 6.75 ms / 9,328 KB | 6.55 ms / 9,456 KB |
| R5-ladder11, the glue cascade gone | 5.47 ms / 9,216 KB | 5.82 ms / 9,616 KB | 6.28 ms / 9,920 KB |
| R5-ladder13 | 5.91 ms / 9,008 KB | 6.14 ms / 9,456 KB | 6.73 ms / 9,776 KB |
| **R5-final** | 5.98 ms / 9,392 KB | 6.90 ms / 9,936 KB | 7.31 ms / 10,176 KB |
| binstub, CRuby 3.4.8 | — | — | 260 ms / 35,024 KB |
| `exe/ace-b36ts`, CRuby 3.4.8 | — | — | 100 ms / 23,696 KB |

The R4-rebuilt figures were measured at load 20+ and are therefore
optimistic for that row. The rows R5-pin, R5-master and R5-master + patch
0001 print an uncaught error for most commands, so their timings are
error paths and are not listed. The stderr differences of a green row are
CRuby backtraces of an uncaught `ArgumentError`, which the binary does not
print (product behaviour, not a compiler difference).

R5-final and its comparators were measured back to back on a quiet
machine: the binary starts 36 times faster than the binstub (7.3 ms
against 260 ms) and needs 3.4 times less memory (10.2 MB against
35.0 MB). Across the rows of the final tree the `encode` median moved
between 6.3 and 7.3 ms, so single rows should not be compared closer
than that.

## What the rows say

1. **No refusal is left, and none is deferred.** Run 4 deferred 12
   (`--defer-refusals`, never executed); the final build does not pass the
   flag at all, so a refusal would be a compile error.
2. **The binary more than doubled upstream before Run 5 touched it**: 2.50
   MB to 4.61 MB for the same Ruby. That is a property of the compiler.
3. **Unpatched upstream mis-compiles the program**: three compiler faults,
   each with a reduced reproducer in `repros/`. One is fixed by a local
   patch, one is no longer met (its shim is gone), one shapes the entry.
4. **The gems are `main`'s, but for three files.** Of the five gems, only
   `ace-b36ts/lib/ace/b36ts/cli.rb` and the two help factories of
   ace-support-cli differ from `main` (+118 lines of library code, and two
   test files); the three support gems `core`, `config` and `fs` are
   `main`'s byte for byte.
5. **The price of CRuby-exact libraries is size.** The compiler's `date`
   and `psych` packages take the place of two hand-written shims: the
   binary grows by 1.77 MB (5.39 to 7.16 MB, +33 %), start-up by about
   1 ms, peak RSS by about 1.5 MB. See steps 6 and 7.
6. **Unpatched master mis-compiles the final tree too**: 1/19 and 10/51
   on `0d9ab3b1a` without `patches/0001` (R5-final-unpatched, 7,068,496 B).

### Fault A — a class method named like a Regexp method

`Command.options` is a class method; `require "optparse"` (which
ace-support-cli's parser really uses) brings
`OptionParser::Arguable#options`, an instance method of a module no
object of the program extends. On a Class value the compiler cannot
bound the call `command_class.options` is compiled to `Regexp#options`
alone and raises `NoMethodError` for the class.

- Reproducers: `repros/class_method_named_like_regexp_method.rb` (18
  lines) and `..._runner.rb` (the Runner shape, correct with the Run 4
  compiler, broken by upstream PR #12931).
- Mechanism: `cplan_cls_value_arm` stands the class-method dispatch
  down because a class of the program has an instance arm of the name
  (`cplan_boxed_own_arm`), expecting the general dispatch to arm the
  class methods with it — but the Regexp surface in `emit_poly_call`
  answers the call first.
- Fix: `patches/0001-Regexp-surface-stands-down-when-a-class-method-answers.patch`
  (13 lines). It applies to `c4af4ebb3`, `e40bbbaf2` and `0d9ab3b1a`.
- Evidence: the whole reproducer family passes (including an older
  shape that failed to compile with every compiler since `fec188e8`);
  Spinel's own test for #12931
  (`test/poly_regexp_user_reader_same_name.rb`), the 395 `regexp` /
  `boxed` tests of its suite on `0d9ab3b1a` (386 on `e40bbbaf2`) and
  the 714 `poly_*` tests on `e40bbbaf2` give the expected output with
  and without the patch.
- **Filed: [matz/spinel#14459](https://github.com/matz/spinel/issues/14459)**
  (2026-12-09), with the patch; the text is `repros/upstream/fault-a.md`.
  Still open at `0d9ab3b1a`.

### Fault B — a Time method beside an `attr_reader` of the same name

The Date shim's `CompactDate` had `attr_reader :year, :month, :day`,
and the encoder methods take a Time. Where the receiver may be either,
`time.day` is compiled to the reader's switch alone and the Time raises
`NoMethodError`.

- Reproducer: `repros/time_day_beside_user_reader.rb`; `attr_reader`,
  a `Struct` member and a `Data` member all trigger it, `def day` does
  not. Present with every compiler since `fec188e8`.
- **Filed: [matz/spinel#14458](https://github.com/matz/spinel/issues/14458)**;
  the text is `repros/upstream/fault-b.md`.
- No longer met by ace-b36ts: the Date shim is gone (step 6). Its family
  still costs one copy-time patch: `attr_reader :description` on
  `Command`'s singleton class misboxes on a poly class value, so
  `build_full.sh` writes that reader out (PYSTUB15; without it 47/51).

### Fault C — a registry that reaches a Parser through a Class-or-instance value

The real `ace-b36ts` executable hands a registry module to
`Ace::Support::Cli::Runner`. The Runner resolves a command to a class or
to an instance, gives `target.is_a?(Class) ? target : target.class` to a
parser it creates through a class held in an instance variable, and
asks the registry `respond_to?(:const_defined?)` and then
`const_defined?(:PROGRAM_NAME)`. Compiled, the first answers true and
the second raises `NoMethodError` for the module — for every command
(1/19, 7/51 from the real executable). It takes two things, and each
has its own history:

1. **A regression of 2026-12-06.** `git bisect` between the Run 4
   compiler and the pin names `e038de3e6` ("Bind a block parameter
   nothing typed as a boxed argument of a typed callee", 14 lines in
   `src/analyze_pass.c`) as the first bad commit for
   `repros/registry_reaches_parser.rb` (69 lines with its comments,
   standalone): the
   registry is given to `.new` through `@parser_class`, an instance
   variable. Reverting those 14 lines on master makes that program
   correct, and the test the commit added for #13898 still passes.
2. **An older mis-compilation, present with the Run 4 compiler.** With a
   `.new` on a class held in an instance variable *anywhere in the
   program* — `repros/variable_class_new.rb`, where a `Loader` builds
   `@item_class.new(value)` — the same call is wrong on every compiler
   measured: with `fec188e8` it answers `false` (the program's name
   falls back to the executable's), with the December compilers it
   raises. The bundled `json` package carries a variant of it
   (`ac.new`, `dc.new(v)`, `oc.new`), and ace-b36ts requires `"json"`:
   so the real program is hit on current master even with the
   regression reverted.

- What each takes, measured (the tables are in `repros/upstream/fault-c.md`):
  a value that may be a Class or an instance handed to `.new`, and a
  Module method that reflects on a class value, called on a class held
  in an instance variable. The parser may store nothing;
  `command_class = Command` makes the program correct;
  `@registry.name` instead of `const_defined?` too.
- What is emitted: the call is a chain of about thirty "class-value trial
  arms" (`cpoly_cls_value_trials`, `src/call_plan.c`) over classes the
  walk takes the receiver to hold — and the module it was given is not
  among them. Not reduced to a place in the compiler.
- Text prepared: `repros/upstream/fault-c.md`. **Not filed** (the
  Captain decides what goes upstream).

Fault C is why the compiled build has an entry of its own that resolves
commands by name and dispatches on a command class (`entry_full.rb`,
74 lines), and why `cli.rb` keeps three static command classes (step 13).
The Run 1–4 note that "the runtime Registry/Runner pair cannot resolve
commands in compiled builds" was this.

### The compiler's psych package — two differences from Psych

With step 7 the 372-line YAML shim is gone and `require "yaml"` resolves
to the compiler's psych package, which reads the YAML the shim could not
(compact lists of mappings, flow collections, anchors, block scalars) and
whose dumps are byte for byte CRuby's. Two differences remain, both in
the package, each with a reproducer and a prepared text:

- `repros/psych_date_scalar.rb`: a timestamp whose class the load permits
  raises `NotImplementedError` where Psych answers a `Date` or a `Time`
  (the package's header names it as not here). The shim handed the
  program a String there.
- `repros/psych_error_marks.rb`: for a key without its `:` the package
  reports the column where it stopped, libyaml the key's first column;
  two other malformed documents get another message (5 of 10 differ).

## The de-shim ladder

Every step is one commit (two where the commit tool splits by scope),
gated by the oracle 19/19 and the matrix 51/51 in four time zones, the
CRuby suites of the gems it touches, and — from step 4 on — the probe:
`.ace-bin/spinel-aot/entry_probe.rb` calls the places in the support gems
that no ace-b36ts or ace-config invocation reaches (`FileConfigResolver`'s
path rules, `Config#get` and `#merge`, `PathExpander`'s environment
variables, `YamlParser`, the probe progress reporter); `probe.sh` runs it
under CRuby and compiled and the two outputs must be identical (44 lines).

### Step 1: the copy-time patches

Run 4 applied 13 text patches and four file operations to a staged copy
of the gem sources. A sweep on the R5-green compiler built the program
once without each patch and ran both suites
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

**Removed:** patches 2, 3, 4, 5, 6, 8, 12, 13, 14, 16, 17 and all four
file operations. `build_full.sh` went from 704 to 194 lines (−510); the
binary grew by 638 KB because the removed patches cut CRuby-only code out
by hand. Start-up time and memory did not change. Patch 1 stayed until
step 8; patch 15 stays.

### Step 2: `FormatCodecs` back in its module

Run 1 had moved the 776 lines of `FormatCodecs` into
`CompactIdEncoder`'s singleton class and split `def encode` into
`compact_id_encoder_api.rb`, for a compiler that did not model
`class << self; include Module`. The codec methods are in
`format_codecs.rb` again and the encoder includes the module, as on
`main`. 19/19, 48/48; binary 5,359,008 B (+37 KB).

### Step 3: the encoder as on `main`, and a defect the oracle could not see

`compact_id_encoder.rb` was `main`'s file again plus what the Date shim
needed. That exposed a real defect: **on this branch, under CRuby too, an
ISO timestamp with a zone offset was encoded as its wall-clock time**
(`2025-01-06T12:30:00+01:00` gave `8c5ir0`; `main` gives `8c5h90`),
because the lowering had removed the `.utc` normalisation from the gem.
The oracle had passed the case all along: it compares the binary with
the binstub of the same tree. The CLI matrix gained three offset cases
(51).

**Consequence:** before this step every green row (and Run 4's own
"48/48") means "equal to the lowered gem". From this step on it means
"equal to `main`'s behaviour".

### Step 4: `each_with_object` (ladder C)

`FileConfigResolver#normalize_path_rules` and
`PathRuleMatcher#extract_config` are `main`'s code again. Neither CLI
reaches them, which is why the probe exists. 19/19, 51/51, probe
identical; binary 5,391,536 B (−16).

### Step 5: five more files in the support gems (ladder F)

`Models::Config` (a `reduce` with a `return` from the block, `self.class`,
`#merge`, which had been inlined by hand), `Models::ConfigGroup`,
`Organisms::ConfigResolver` (`flatten` / `compact` / `map(&:to_s)` /
`reject`), `Fs::Atoms::PathExpander` (`gsub!` with a block,
`String#[range]`) and `Fs::Molecules::DirectoryTraverser` (no
`require "set"`). Each restored alone, then together: 19/19, 51/51, probe
identical; binary 5,391,296 B. With steps 4 and 5, and step 6's two
files, **ace-support-config, ace-support-core and ace-support-fs are
`main`'s byte for byte**.

### Step 6: Date from the compiler's package (ladder E)

Spinel ships ruby/date's pure-Ruby implementation as a package now, so
`require "date"` in the encoder resolves to a real `Date`.
`shims/compact_date.rb` (132 lines) and `shims/date.rb` are deleted, the
compiled-only `ace/b36ts/compact_date.rb` with them, and
`compact_id_encoder.rb` is `main`'s file. The compiler no longer warns
that `Date` is defined nowhere in the program.

**Trade-off, measured** (R5-ladder5 → R5-ladder6): binary
5,391,296 → 6,481,936 B (+1.09 MB), encode 5.6 → 5.9 ms, RSS 8.5 →
9.3 MB, compile 36 → 49 s. The commit is one to revert.

### Step 7: YAML from the compiler's psych package (ladder E)

`require "yaml"` resolves to the compiler's psych package; the 372-line
shim is deleted. The probe's YAML lines are identical to CRuby's; two
differences remain in the package (above). **Trade-off:** binary
6,481,936 → 7,190,528 B (+0.71 MB), encode 5.9 → 6.6 ms.

### Step 8: the `execute_compiled` patch goes (ladder E)

Patch 1 routed the compiled binary around `EncodeCommand#execute`
because the CRuby path answered 6/19 and 25/48: `Time.parse` in the
compiler's `time` package needs `Date`, and `Date` was the pilot's stub.
With step 6 the real path compiles and answers correctly.
`build_full.sh`: 194 → 80 lines.

### Step 9: `FormatCodecs` is `main`'s file (ladder A)

The twelve `result.freeze` the Run 1 lowering had dropped are back, and
with them nothing compiled-only remains in the file: its hand-written
time parsers existed for patch 1. 19/19, 51/51 in four zones.

### Steps 10 and 11: `Formats` and `ConfigResolver` are `main`'s files (ladder F)

`String#[range]` compiles (`Formats.parse_timestamp`); `ConfigResolver`
goes through `main`'s `load_config` — the ace-config cascade and
`Config.wrap` — instead of the glue module's flat copy, and keeps
`Hash#merge`. `glue.rb` (182 lines) is deleted. **ace-b36ts's library
differs from `main` in one file, `cli.rb`.**

### Steps 12 and 13: ace-support-cli (ladder D)

Five files are `main`'s again — `Command.inherited`
(`instance_variable_set`), `Help::Banner` (`drop_while`, `map`), `Parser`
(`Hash#merge`), `Registry#ensure_path` (`String#split`, which had been
written out character by character) and `Help::Usage` (`respond_to?` in
`main`'s order) — each restored alone, then together.

What stays, and why — two limits of the compiler, one of them documented:

| Stays | Lines added | Why |
|---|---|---|
| `HelpCommand.build`, `VersionCommand.build` return an instance of a static class | 71 | `main` builds an anonymous command class with `Class.new(Command) { … }` whose block captures the method's locals; the compiler refuses that (`docs/limitations.md`: "Class.new and Module.new blocks that capture outer locals are refused at compile time"), and under `--defer-refusals` it raises `NotImplementedError` when reached. Every CLI of the repo registers what `build` returns, which the Runner dispatches; two unit tests that called `.new` on it were adjusted |
| `cli.rb`: `SpinVersion`, `SpinHelp`, `SpinUsage` | 53 | the compiled entry cannot go through the Runner (fault C), so it dispatches on command classes; `SpinUsage` renders the root page because `Help::Usage` asks the registry `const_defined?` too |
| `entry_full.rb` (harness) | 74 | the same two: name → command class → parser → `call`, mono-typed |
| PYSTUB15 (harness) | 25 | the reader family of fault B |

The dead half of the old table (`SPINEL_COMMANDS`, `spinel_command_for`,
whose only reader the Run 5 dead-code pass had deleted) is gone from
`cli.rb`.

### Step 14: the harness (ladder G)

`build_full.sh` stages ace-support-cli alone (for PYSTUB15) and compiles
the other four gems from their own lib dirs; the RBS seed
(`rbs/b36ts.rbs`) is deleted; `--defer-refusals` is not passed.
`build_config.sh` compiles ace-config's own executable — the gems
`require "rubygems"` and `"yaml"` themselves, so no entry loads the
shims first — and `entry_config.rb` is deleted. `row.sh` runs the two
suites in four time zones.

## The workaround layer

| Block | Run 4 | Start of Run 5's second day | Now | Change since Run 4 |
|---|---|---|---|---|
| copy-time patch build (`build_full.sh`) | 785 | 194 | 84 | −701 |
| shims | 825 | 640 | 131 | −694 |
| entries | 266 | 98 | 74 | −192 |
| gem source, lines added against `main` | 1,337 | 695 | 132 | −1,205 |
| **total** | **3,213** | **1,627** | **421** | **−2,792 (−87 %)** |

The gem diff against `main` (five gems, added plus removed lines) went
from 2,138 to 191: three files of library code (+124 / −53) and two test
files (+8 / −6). The verification tooling (oracle 95, matrix 93,
benchmark 100, ace-config matrix 76, `row.sh` 43, probe 243) is not
counted: it grew, on purpose.

What is left, and why (lines added against `main`, or the file's own
lines):

| Left | Lines | Why |
|---|---|---|
| `HelpCommand.build`, `VersionCommand.build` | 71 | `Class.new` with a block that captures locals — a documented limit of the compiler |
| their two unit tests | 8 | follow the factories: `build` returns an instance |
| `cli.rb`: three static command classes | 53 | fault C and the limit above |
| RubyGems and ace-llm stubs | 131 | `setup_doctor` reaches them; a standalone binary has no gem registry and no LLM provider gem. Not a compiler workaround |
| `entry_full.rb` | 74 | fault C and the limit above |
| `build_full.sh`, of which the PYSTUB15 patch is 25 | 84 | fault B's family |
| **total** | **421** | |

Not counted here, but carried: `patches/0001` (36 lines) for fault A,
without which the program is mis-compiled on current upstream.
