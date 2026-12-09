#!/bin/sh
# Run 5: ace-b36ts build -- the full ace-support-cli stack (Parser,
# TwoTierHelp, command classes) through entry_full.rb. The gems are
# compiled from their own lib dirs; ace-support-cli alone is staged as a
# copy, for the one text patch below (PYSTUB15), with the reason it is
# still needed. See results/baseline.md.
#
# Environment:
#   SPINEL        (required) path to the spinel compiler to use
#   LABEL         name of this build; logs go to .ace-local/ace-aot/logs/LABEL
#   REQUIRE_FLAG  flag that makes an unresolvable require a compile error
#                 (--strict-require since 2026.11, --require-gate before)
#   KEEP_C=1      also emit the generated C next to the log
#   NO_COPY=1     compile ace-support-cli from its own lib dir too, without
#                 the patch (to measure whether it is still needed)
set -e
WT="$(cd "$(dirname "$0")/../.." && pwd)"
: "${SPINEL:?set SPINEL=/path/to/spinel (see results/toolchain.md)}"
LABEL="${LABEL:-unlabeled}"
REQUIRE_FLAG="${REQUIRE_FLAG:---strict-require}"
OUT="$WT/.ace-local/ace-aot/ace-b36ts-full"  # binary stays in scratch (artifact)
COPY="$WT/.ace-bin/spinel-aot/gemlib"
LOGS="$WT/.ace-local/ace-aot/logs/$LABEL"
AOT=.ace-bin/spinel-aot

rm -rf "$COPY"
CLI_LIB=ace-support-cli/lib
if [ "${NO_COPY:-0}" != "1" ]; then
  mkdir -p "$COPY/ace-support-cli"
  cp -R "$WT/$CLI_LIB" "$COPY/ace-support-cli/"

  # PYSTUB15 (Run 4, still needed): a bare attr_reader :description
  # misboxes on a poly class value (the reader family of fault B in
  # results/baseline.md); an explicit nil-guarded reader instead. Without
  # this patch the four --help cases of the CLI matrix fail (47/51).
  python3 - "$COPY/$CLI_LIB/ace/support/cli/command.rb" <<'PYSTUB15'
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
  CLI_LIB=$COPY/ace-support-cli/lib
fi

cd "$WT"
mkdir -p "$LOGS" "$(dirname "$OUT")"
"$SPINEL" --version > "$LOGS/spinel-version.txt"
FLAGS="-I $AOT/shims \
  -I ace-b36ts/lib \
  -I $CLI_LIB \
  -I ace-support-core/lib \
  -I ace-support-config/lib \
  -I ace-support-fs/lib \
  --jobs=1 $REQUIRE_FLAG"
# one flag per line, so the file can be read back with `cat`
printf '%s\n' $FLAGS > "$LOGS/flags.txt"
started=$(date +%s)
# shellcheck disable=SC2086  # FLAGS is a word list on purpose
"$SPINEL" $AOT/entry_full.rb $FLAGS -o "$OUT" > "$LOGS/compile.log" 2>&1 || {
  echo "compile FAILED after $(( $(date +%s) - started ))s; last lines of $LOGS/compile.log:"
  tail -40 "$LOGS/compile.log"
  exit 1
}
echo "compile: $(( $(date +%s) - started ))s, binary $(stat -f %z "$OUT") bytes, log $LOGS/compile.log"
echo "spinel: diagnostics: $(grep -c 'spinel:' "$LOGS/compile.log" || true)"
grep 'spinel:' "$LOGS/compile.log" | head -40 || true
if [ "${KEEP_C:-0}" = "1" ]; then
  # shellcheck disable=SC2086
  "$SPINEL" $AOT/entry_full.rb $FLAGS -c -o "$LOGS/entry_full.c" > "$LOGS/emit-c.log" 2>&1 \
    || echo "C emission failed (see $LOGS/emit-c.log)"
fi
