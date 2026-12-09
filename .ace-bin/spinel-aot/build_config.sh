#!/bin/sh
# Run 5: compile ace-config (the ace-support-config executable) with Spinel.
#
# Compiles the REAL executable from the real gem lib dirs: ace-config needs
# no entry and no copy-time patch. Its gems require "rubygems" and "yaml"
# themselves, so the shims root answers the first and the compiler's psych
# package the second. No --defer-refusals: a refusal is a compile error
# here, so a successful build proves the program has none.
#
# Environment: SPINEL (required), LABEL, REQUIRE_FLAG (see build_full.sh).
set -e
WT="$(cd "$(dirname "$0")/../.." && pwd)"
: "${SPINEL:?set SPINEL=/path/to/spinel (see results/toolchain.md)}"
LABEL="${LABEL:-unlabeled}"
REQUIRE_FLAG="${REQUIRE_FLAG:---strict-require}"
OUT="$WT/.ace-local/ace-aot/ace-config-native"  # binary stays in scratch (artifact)
LOGS="$WT/.ace-local/ace-aot/logs/$LABEL-config"

cd "$WT"
mkdir -p "$LOGS" "$(dirname "$OUT")"
"$SPINEL" --version > "$LOGS/spinel-version.txt"
FLAGS="-I .ace-bin/spinel-aot/shims \
  -I ace-support-config/lib \
  -I ace-support-fs/lib \
  --jobs=1 $REQUIRE_FLAG"
# one flag per line, so the file can be read back with `cat`
printf '%s\n' $FLAGS > "$LOGS/flags.txt"
started=$(date +%s)
# shellcheck disable=SC2086  # FLAGS is a word list on purpose
"$SPINEL" ace-support-config/exe/ace-config $FLAGS -o "$OUT" > "$LOGS/compile.log" 2>&1 || {
  echo "compile FAILED after $(( $(date +%s) - started ))s; last lines of $LOGS/compile.log:"
  tail -40 "$LOGS/compile.log"
  exit 1
}
echo "compile: $(( $(date +%s) - started ))s, binary $(stat -f %z "$OUT") bytes, log $LOGS/compile.log"
echo "spinel: diagnostics: $(grep -c 'spinel:' "$LOGS/compile.log" || true)"
grep 'spinel:' "$LOGS/compile.log" | head -40 || true
