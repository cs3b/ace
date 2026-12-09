#!/bin/sh
# Run 4/5: full ace-support-cli stack build (Parser/TwoTierHelp/command
# classes). The sources are compiled as tracked; a copy is staged only
# for the one text patch below (PYSTUB15), with the reason it is still
# needed. See results/baseline.md.
#
# Environment:
#   SPINEL        (required) path to the spinel compiler to use
#   LABEL         name of this build; logs go to .ace-local/ace-aot/logs/LABEL
#   REQUIRE_FLAG  flag that makes an unresolvable require a compile error
#                 (--strict-require since 2026.11, --require-gate before)
#   KEEP_C=1      also emit the generated C next to the log
set -e
WT="$(cd "$(dirname "$0")/../.." && pwd)"
: "${SPINEL:?set SPINEL=/path/to/spinel (see results/toolchain.md)}"
LABEL="${LABEL:-unlabeled}"
REQUIRE_FLAG="${REQUIRE_FLAG:---strict-require}"
OUT="$WT/.ace-local/ace-aot/ace-b36ts-full"  # binary stays in scratch (artifact)
COPY="$WT/.ace-bin/spinel-aot/gemlib"
LOGS="$WT/.ace-local/ace-aot/logs/$LABEL"

rm -rf "$COPY"
mkdir -p "$COPY"
for g in ace-b36ts ace-support-cli ace-support-core ace-support-config ace-support-fs; do
  mkdir -p "$COPY/$g"
  cp -R "$WT/$g/lib" "$COPY/$g/"
done

# PYSTUB15 (Run 4, still needed): a bare attr_reader :description
# misboxes on a poly class value (the reader family of fault B in
# results/baseline.md); an explicit nil-guarded reader instead. Without
# this patch the four --help cases of the CLI matrix fail.
python3 - "$COPY/ace-support-cli/lib/ace/support/cli/command.rb" <<'PYSTUB15'
import sys
p = sys.argv[1]
s = open(p).read()
old = """      class Command
        class << self
          attr_reader :description
"""
new = """      class Command
        class << self
          def description
            d = @description
            (d.nil? || d == false) ? nil : d
          end
"""
assert old in s, "attr_reader anchor"
open(p, "w").write(s.replace(old, new))
print("description reader explicit")
PYSTUB15

cd "$WT"
mkdir -p "$LOGS" "$(dirname "$OUT")"
"$SPINEL" --version > "$LOGS/spinel-version.txt"
FLAGS="-I .ace-bin/spinel-aot/shims \
  -I $COPY/ace-b36ts/lib \
  -I $COPY/ace-support-cli/lib \
  -I $COPY/ace-support-core/lib \
  -I $COPY/ace-support-config/lib \
  -I $COPY/ace-support-fs/lib \
  --rbs .ace-bin/spinel-aot/rbs \
  --jobs=1 $REQUIRE_FLAG --defer-refusals"
# one flag per line, so the file can be read back with `cat`
printf '%s\n' $FLAGS > "$LOGS/flags.txt"
started=$(date +%s)
# shellcheck disable=SC2086  # FLAGS is a word list on purpose
"$SPINEL" .ace-bin/spinel-aot/entry_full.rb $FLAGS -o "$OUT" > "$LOGS/compile.log" 2>&1 || {
  echo "compile FAILED after $(( $(date +%s) - started ))s; last lines of $LOGS/compile.log:"
  tail -40 "$LOGS/compile.log"
  exit 1
}
echo "compile: $(( $(date +%s) - started ))s, binary $(stat -f %z "$OUT") bytes, log $LOGS/compile.log"
echo "spinel: diagnostics: $(grep -c 'spinel:' "$LOGS/compile.log" || true)"
grep 'spinel:' "$LOGS/compile.log" | head -40 || true
if [ "${KEEP_C:-0}" = "1" ]; then
  # shellcheck disable=SC2086
  "$SPINEL" .ace-bin/spinel-aot/entry_full.rb $FLAGS -c -o "$LOGS/entry_full.c" > "$LOGS/emit-c.log" 2>&1 \
    || echo "C emission failed (see $LOGS/emit-c.log)"
fi
