#!/bin/sh
# Run 5: the support-gem probe (entry_probe.rb) under CRuby and compiled.
#
# Compiles from the REAL gem lib dirs, as build_config.sh does. The two
# outputs must be identical; a line that differs is printed.
#
# Environment: SPINEL (required), LABEL (default: probe), REQUIRE_FLAG
# (see build_full.sh)
set -u
WT="$(cd "$(dirname "$0")/../.." && pwd)"
: "${SPINEL:?set SPINEL=/path/to/spinel (see results/toolchain.md)}"
LABEL="${LABEL:-probe}"
REQUIRE_FLAG="${REQUIRE_FLAG:---strict-require}"
OUT="$WT/.ace-local/ace-aot/probe-native"  # binary stays in scratch (artifact)
LOGS="$WT/.ace-local/ace-aot/logs/$LABEL-probe"
ENTRY=.ace-bin/spinel-aot/entry_probe.rb
LIBS="ace-support-config/lib ace-support-fs/lib"

cd "$WT"
mkdir -p "$LOGS" "$(dirname "$OUT")"
"$SPINEL" --version > "$LOGS/spinel-version.txt"

CRUBY_ARGS=""
SPINEL_ARGS=""
for lib in $LIBS; do
  CRUBY_ARGS="$CRUBY_ARGS -I $lib"
  SPINEL_ARGS="$SPINEL_ARGS -I $lib"
done

ruby $CRUBY_ARGS "$ENTRY" > "$LOGS/cruby.txt" 2>&1; echo "rc=$?" >> "$LOGS/cruby.txt"

FLAGS="-I .ace-bin/spinel-aot/shims $SPINEL_ARGS --jobs=1 $REQUIRE_FLAG"
printf '%s\n' $FLAGS > "$LOGS/flags.txt"
started=$(date +%s)
# shellcheck disable=SC2086  # FLAGS is a word list on purpose
"$SPINEL" "$ENTRY" $FLAGS -o "$OUT" > "$LOGS/compile.log" 2>&1 || {
  echo "compile FAILED after $(( $(date +%s) - started ))s; last lines of $LOGS/compile.log:"
  tail -40 "$LOGS/compile.log"
  exit 1
}
echo "compile: $(( $(date +%s) - started ))s, binary $(stat -f %z "$OUT") bytes, log $LOGS/compile.log"
echo "spinel: diagnostics: $(grep -c 'spinel:' "$LOGS/compile.log" || true)"
grep 'spinel:' "$LOGS/compile.log" | head -20 || true

"$OUT" > "$LOGS/native.txt" 2>&1; echo "rc=$?" >> "$LOGS/native.txt"
if cmp -s "$LOGS/cruby.txt" "$LOGS/native.txt"; then
  echo "probe: $(sed '$d' "$LOGS/native.txt" | wc -l | tr -d ' ') lines identical to CRuby ($(tail -1 "$LOGS/native.txt"))"
else
  echo "probe: DIFFERS from CRuby"
  diff "$LOGS/cruby.txt" "$LOGS/native.txt" | cut -c1-240 | head -40
  exit 1
fi
