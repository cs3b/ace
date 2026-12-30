---
id: 8ws.t.m0j
status: pending
priority: high
created_at: "2026-09-29 14:40:37"
estimate: 
dependencies: []
tags: [spinel, aot, production, blockers]
---

# Production blockers for Spinel AOT at ace

THE blocker task: what stops shipping Spinel-compiled ace CLIs to production today.

**Compiler gaps (upstream, matz/spinel):** no YAML (Psych), no Date, no Time.parse, no Dir.glob — every ace gem's config cascade needs the shim set; optparse is a silent no-op stub (dangerous class); timeout ignored; encodings unsupported; --rbs seeds drop kw-arg signatures.

**Codegen bugs hit (each cost a workaround):** `class << self; include Module` unmodeled at runtime; constant-receiver class-method dispatch boxes args (Time is a builtin struct — cannot go polymorphic, so Time handling must stay in one static context); dead generic callers poison Time-typed chains (C-level slot mismatches); user-defined +/- operators misbox; bare-ivar readers misbox in poly dispatch; Class.new unsupported; return-in-block misboxes; multiple assignment unsupported; poly String#[range] and gsub! misbox; splat forwarding boxing bugs; dyn-new dispatch arity unions misroute.

**Porting cost:** one small gem (b36ts, zero-dep atoms) took a full session of lowering + shimming. Larger gems (search, task) have heavier organism layers; LLM-shelling gems (llm, git-commit, review — Faraday/external CLIs) are out of reach near-term.

**Distribution work needed:** codesign + notarization for mac-arm64; GH Actions matrix (ubuntu-24.04 x64/arm, macos-14 arm64); multiplexed busybox-style `ace` binary design (one artifact per platform); update story (no gem update); conformance harness integration into ace-test-runner so every compiled CLI is oracle-gated per release.

**Verdict:** viable pilot (b36ts proves it), not yet a production channel. Re-evaluate per Spinel release — the blocker list shrinks fast upstream. Full detail: docs/research/spinel-aot-pilot.md.

Research PR: cs3b/ace#350 (branch spinel-aot-pilot).

**Run 5 (2026-12-07):** the two blockers that matter now are compiler faults, each with a reduced reproducer in `.ace-bin/spinel-aot/repros/`:
(1) a class method named like a Regexp method (`Command.options` beside `OptionParser::Arguable#options`) is compiled to the Regexp arm alone — broken by upstream #12931, live at master `e40bbbaf2`; a 13-line local fix (`patches/0001`) is validated against 386 tests of Spinel own suite;
(2) `attr_reader :day` beside Time#day drops the Time arm — every compiler since 2026-09; avoided by writing the Date shim readers out.
With both, ace-b36ts is green on current upstream (19/19, 48/48, no refusal); ace-config compiles with no copy-time patch (`.ace-bin/spinel-aot/results/ace-config.md`).
Still open: reporting (1) upstream; which of the 13 copy-time patches remain needed (`.ace-local/ace-aot/logs/sweep/summary.txt`); the binary nearly doubled upstream (2.50 MB to 4.61 MB); codesign / CI matrix / multiplexed binary are untouched.
The lists above are the Run 1 state; `docs/research/spinel-aot-pilot.md` has the current one.

**Run 5, second day (2026-12-09):** faults (1) and (2) are filed — matz/spinel#14459 and #14458. A third was found on the way (3): a registry module that hands a Class-or-instance value to a Parser is asked `const_defined?` and the call is mis-compiled — a regression of 2026-12-06 (`e038de3e6`, found by bisect) on top of an older trigger that the September compiler already had; two reproducers in `.ace-bin/spinel-aot/repros/`, a text prepared in `repros/upstream/fault-c.md`, not filed. Two differences in the compiler's psych package are prepared there too.
The ladder's steps 4 to 14 are done: the five gems are `main`'s but for three library files (+124 lines), the shims are down to the two stubs a standalone binary needs, one copy-time patch is left, and the workaround layer went from 1,627 to 421 lines. The compiler ships `date` and `psych` now; they replaced the Date and YAML shims at +1.77 MB of binary (5.39 to 7.16 MB), which is the Captain's call.
What still blocks production: fault (3) and the documented `Class.new` limit — the compiled build keeps an entry and three static command classes; the size trade-off; the distribution work.
