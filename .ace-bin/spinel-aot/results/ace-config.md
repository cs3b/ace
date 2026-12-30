# ace-config — verdict

`ace-config` (the `ace-support-config` executable) **compiles with the
current compiler from the real executable and the real gem lib dirs,
with no entry, no copy-time patch and no refusal**, and matches CRuby
everywhere a standalone binary can.

## Build

- Compiler: upstream master `0d9ab3b1a` (`spinel 2026.11.29+4527`) plus
  `patches/0001` — the patch touches fault A, which this program does
  not meet
- Program: `ace-support-config/exe/ace-config` as tracked; the gems
  `ace-support-config/lib`, `ace-support-fs/lib` as tracked
- Flags: `-I .ace-bin/spinel-aot/shims -I ace-support-config/lib
  -I ace-support-fs/lib --jobs=1 --strict-require` (no
  `--defer-refusals`: a refusal would be a compile error)
- 46 s on a quiet machine (57 s while the machine was shared), binary
  6,282,672 B
- No diagnostic: `Date` and `YAML` are the compiler's own packages now,
  so the warning `packages/time/time.rb:387: uninitialized constant
  Date` is gone

```sh
SPINEL=<compiler> LABEL=r5-final .ace-bin/spinel-aot/build_config.sh
.ace-bin/spinel-aot/config_matrix.sh
```

## Differential matrix

`results/ace-config-matrix.txt`: **11 identical, 2 identical after
masking, 2 known differences, 0 failed (15 cases)**.

| Group | Cases | Result |
|---|---|---|
| version, help, errors | `version`, `--version`, `help`, `--help`, `-h`, unknown command, three `--help` per command | identical |
| config cascade | `diff --local` (3,983 lines), `sync --dry-run` (186 lines) | identical |
| package list | `list`, `list --verbose` | identical after masking: CRuby tags a package `[local+gem]` and prints a `Gem:` line when it is installed as a gem too; a standalone binary has no RubyGems registry, so it prints `[local]` |
| doctor | `doctor --no-probe --no-color`, `doctor --no-probe --json` | known difference: CRuby passes the two LLM checks; the binary reports `CLI provider package missing: ace-llm-providers-cli` and `Provider discovery failed` as blockers and exits 1 |

## What the shims had to learn

- `Gem::Specification.each` and `find_all_by_name` answer the empty
  registry (`config_templates.rb` iterates it inside
  `rescue StandardError`; a missing method would be a `NoMethodError`
  there).
- `Ace::LLM.configuration` and `RoleConfig.from_hash` are typed: the
  ace-llm stubs are **not dead code** — `setup_doctor.rb` reaches them.

The YAML shim is gone (ladder step 7): `require "yaml"` resolves to the
compiler's psych package. The gem's `YamlParser` permits `Date`, so one
limitation of the package shows here: a timestamp scalar in a config
file raises `NotImplementedError` where CRuby answers a `Date`
(`results/baseline.md`, the psych package; `repros/psych_date_scalar.rb`).

## Follow-ups (design, not de-shim)

1. **`doctor` needs the real ace-llm.** A compiled `ace-config` cannot
   answer the provider questions; it reports them as blockers. Either
   ace-llm gets compiled too, or `doctor` is documented as
   interpreter-only for a native build.
2. **A standalone binary resolves packages only through the source
   tree** (`__FILE__`-relative glob): the `.rb` sources must ship beside
   the binary. Embedding the package table is the remaining step to a
   self-contained `ace-config`.
3. Side finding in the gems (CRuby, not Spinel): `ace-b36ts` honours a
   flat `.ace/b36ts/config.yml` but silently ignores the wrapped form
   (a top-level `b36ts:` key) that the shipped defaults template uses —
   and so ignores `ace-b36ts/.ace-defaults/b36ts/config.yml` itself
   (measured: a changed default in that file changes nothing, under
   CRuby too; the file's values happen to equal the fallback's).
