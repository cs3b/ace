# Spinel AOT Pilot — ace-b36ts and ace-config compiled to native binaries

Runs 1–4: branch `spinel-aot-pilot` (PR cs3b/ace#350) · Run 5: branch
`spinel-aot-run5` · 2026-12-07/08 · macOS arm64

The numbers live in `.ace-bin/spinel-aot/results/` (`baseline.md`,
`ace-config.md`, `toolchain.md`) and are produced by the scripts beside
them; this document is the narrative. **Nothing of the pilot is on
`main`.**

## Status (Run 5)

| | CRuby binstub | Run 4 compiler `fec188e82` | current upstream + our fix |
|---|---|---|---|
| conformance oracle / CLI matrix | the oracle | 19/19, 48/48 | **19/19, 51/51** |
| refusals deferred to run time | — | 12 | **0** |
| binary | — | 2.50 MB | 5.34 MB |
| `encode` start-up (median) | 240 ms | 4.9 ms | **5.3 ms** |
| `config` start-up (median) | — | 3.6 ms | 4.0 ms |
| peak RSS | 34.9 MB | 5.0 MB | 8.6 MB |

"Current upstream + our fix" is matz/spinel master `e40bbbaf2` plus a
13-line patch of ours (below). On unpatched upstream the program is
mis-compiled: 1/19 and 10/48. The oracle's reference is the CRuby CLI of
the same tree; the ladder's third step restored that tree's encoder to
`main`, so the figures are against `main`'s behaviour.

**ace-config compiles too**: from the real gem sources, with no
copy-time patch and no refusal, and matches CRuby on 13 of 15
differential cases; the other two are `doctor`, which cannot answer the
LLM provider questions without ace-llm (`results/ace-config.md`).

## The two compiler faults

Both have a reduced reproducer and a run script in
`.ace-bin/spinel-aot/repros/`; neither is reported upstream yet.

**Fault A — a class method named like a Regexp method.** ace-b36ts
calls `Command.options` on a command class; `require "optparse"` brings
`OptionParser::Arguable#options`, an instance method of a module no
object extends. On a Class value the compiler cannot bound, the call is
compiled to `Regexp#options` alone and raises `NoMethodError`. Broken by
upstream PR #12931 (2026-11-30), live at master. Run 4 worked around it
with a static command table in the gem source and a patch on
`runner.rb`. `patches/0001` is our candidate fix; it changes no outcome
in 1,100 tests of Spinel's own suite run with and without it.

**Fault B — `attr_reader :day` beside `Time#day`.** The Date shim's
class had `attr_reader :year, :month, :day`; where a receiver may be a
Time or that class, `day` is compiled to the reader alone and the Time
raises. Present with every compiler since the Run 4 one. The same
readers written as methods are correct, so the shim writes them out; no
compiler patch.

## What the compiled build is made of

| Layer | Lines now | Lines at Run 4 | What it is |
|---|---|---|---|
| copy-time patches (`build_full.sh`) | 194 | 785 | 2 text patches on a staged copy (was 13 patches and 4 file operations) |
| shims | 640 | 825 | YAML subset (377), `CompactDate` (132), RubyGems stub (42), ace-llm stubs (85), `date` (4) |
| entries | 98 | 266 | `entry_full.rb` (b36ts), `entry_config.rb` (ace-config) |
| gem source additions | 695 | 1,337 | 27 files, +695 / −159 against `main` |
| **workaround layer** | **1,627** | **3,213** | **−1,586 (−49 %)** |
| verification (not a workaround) | 396 | 273 | oracle, matrix, benchmark, ace-config matrix, `row.sh` |

What remains and why:

- **The two patches.** `EncodeCommand.execute` → `execute_compiled`:
  the CRuby path compiles now but answers differently. `attr_reader
  :description` written out: a reader on a poly class value, the family
  of fault B.
- **The shims.** Spinel has no Psych; ace's config cascade needs a YAML
  reader, b36ts needs a Date. The RubyGems and ace-llm stubs exist
  because `setup_doctor` reaches them.
- **The gem source additions.** Compiled-only orchestration (`glue.rb`,
  the `encode_cli` / `decode_cli` family, the static command classes in
  `cli.rb`) and line-level lowering written for the Run 1–4 compilers in
  the support gems. `compact_id_encoder.rb` is `main`'s file again, and
  so is the place of `FormatCodecs`.

## Ladder

Each step is one commit, gated by 19/19, the CLI matrix and the five
package suites (853 tests). Status:

| Step | Content | Status |
|---|---|---|
| — | dead code (Gate A entry, its build, the glue shim, a duplicate oracle) | **done, −601** |
| — | eleven copy-time patches and four file operations | **done, −510** (binary +13.6 %, time and memory unchanged) |
| — | Date shim readers written out (fault B) | **done** |
| B | `FormatCodecs` back in its own module behind `class << self; include`; the API split undone | **done** — 1,254 fewer diff lines against `main` |
| A, partly | `compact_id_encoder.rb` as on `main`: the `.utc` normalisation, `String#[range]`, the multi-assignment are back | **done** — and it exposed a real defect (below) |
| A, rest | the other CRuby-visible lowering (`permitted_classes`, `@tty`, `respond_to?(:to_h)`, `.freeze`) | not started |
| C | `each_with_object` at the two source sites | not started |
| D | registry and factories: static `Spin*` classes, `Class.new` factories | not started |
| E | stdlib shims (`Date`, `Time.parse`, YAML), each measured | not started |
| F | items with related upstream evidence only | not started |
| G | compile the real `exe/ace-b36ts`; drop `rbs/b36ts.rbs` if unused | not started |

Every "not started" row is a hypothesis until its step runs: the
upstream fixes it cites were read in commit titles, not verified here.

## Side findings in the gems (CRuby, independent of Spinel)

- **Fixed by ladder step 3.** The Run 1 lowering had removed the `.utc`
  normalisation from the gem itself, so on this branch — under CRuby
  too — a timestamp with a zone offset was encoded as its wall-clock
  time (`2025-01-06T12:30:00+01:00` gave `8c5ir0`; `main` gives
  `8c5h90`). The oracle had passed that case, because it compared the
  binary with the lowered CRuby of the same tree.
- `ace-b36ts` honours a flat `.ace/b36ts/config.yml` but silently
  ignores the wrapped form (a top-level `b36ts:` key) that the shipped
  defaults template tells users to place there.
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
- **Run 5 (2026-12-07/08).** Worktree recreated and rebased, toolchain
  rebuilt, every number re-measured; the two compiler faults found and
  reduced; ace-config made to compile; the patch layer cut from 13 to 2.
  The Run 4 worktree, its scratch and its report had been lost — hence
  results being committed now.

## Spinel gaps that shaped the pilot

| Gap | Workaround in Run 1–4 | Run 5 |
|---|---|---|
| `class << self; include Module` | `FormatCodecs` moved into the encoder's singleton | works on the current compiler; the module is back (step B) |
| `Array#each_with_object` | rewritten at two sites and by a patch | patch dropped; source sites left (step C) |
| `Class.new` factories, runtime registry | static command classes and a command table in `cli.rb` | left (step D) |
| no Psych, no Date, no `Time.parse` | YAML and Date shims, an ISO-8601 parser in glue | left (step E) |
| a class method beside a same-named instance method | static command table, patch on `runner.rb` | fault A, our patch 0001 |
| a reader beside a same-named builtin method | readers written out by patches | fault B, the Date shim |
| `.utc` on a Time argument, `String#[range]`, a multi-assignment | lowered in the encoder | works on the current compiler; the encoder is `main`'s file again |
| `respond_to?` duck typing, `Hash#merge`, `return` in a block, custom `+` / `-` | line-level lowering | untested; the copy-time patches for the first two are gone |

## Distribution (unchanged from Run 1)

| | gems today | AOT binaries |
|---|---|---|
| runtime dep | Ruby ≥ 3.4 + bundler | none (libc/libm) |
| artifacts | gem files | one per platform: linux-x64, linux-arm64, mac-arm64 |
| cross-compile | n/a | ship C (`spinel -c`) and compile on target |
| macOS | n/a | codesign + notarize |
| fit | all gems | pure-compute CLIs first; LLM-shelling gems stay gems |

## Verdict

The thesis holds and is now measured on a current compiler: the
interpreter is the specification, a differential oracle proves
equivalence (19 + 51 cases byte-identical, in four time zones), and two
CLIs — `ace-b36ts` and `ace-config` — compile from their real sources.
The binary starts 45 times faster than the binstub. What stands between
this and a production channel is no longer a long list of gaps but two
named compiler faults, a workaround layer of 1,627 lines (49 % smaller
than a week ago), and the distribution work nobody has started.

One caution for whoever reads the oracle: it compares the binary with
the CRuby of the same tree. A lowering that changes CRuby's behaviour
hides in it — one did, for four runs.
