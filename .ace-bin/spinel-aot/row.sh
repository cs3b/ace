#!/bin/sh
# One table row of the baseline: build ace-b36ts with one compiler, then
# run the conformance oracle, the CLI matrix and the benchmark on that
# binary. The raw outputs stay beside the compile log; the summary goes
# into results/baseline.md.
#
# Usage: SPINEL=<compiler> LABEL=<label> [REQUIRE_FLAG=...] row.sh
set -u
WT="$(cd "$(dirname "$0")/../.." && pwd)"
LABEL="${LABEL:?set LABEL=<label>}"
LOGS="$WT/.ace-local/ace-aot/logs/$LABEL"
AOT="$WT/.ace-bin/spinel-aot"

echo "== $LABEL"
mkdir -p "$LOGS"
sh "$AOT/build_full.sh" > "$LOGS/build.txt" 2>&1 || { echo "build FAILED:"; tail -20 "$LOGS/build.txt"; exit 1; }
cp "$WT/.ace-local/ace-aot/ace-b36ts-full" "$LOGS/binary"   # this row's binary, for a later bench re-run
echo "spinel:      $(cat "$LOGS/spinel-version.txt")"
grep '^compile:' "$LOGS/build.txt"
grep 'refusals' "$LOGS/build.txt" | head -1
grep '^spinel:' "$LOGS/build.txt" | grep -v 'diagnostics:' | sed -e "s#$WT/##g" | cut -c1-200

sh "$AOT/conformance_full.sh" > "$LOGS/conformance.txt" 2>&1
tail -1 "$LOGS/conformance.txt"
sh "$AOT/matrix_full.sh" > "$LOGS/matrix.txt" 2>&1
tail -1 "$LOGS/matrix.txt"

# NO_BENCH=1: the two suites only (a sweep over copy-time patches)
if [ "${NO_BENCH:-0}" = "1" ]; then exit 0; fi
sh "$AOT/bench.sh" > "$LOGS/bench.txt" 2>&1
awk '/^case=/{c=substr($0,6)} /^native/{sub(/^[^|]*[|] */, ""); print "  " c ": " $0 " ms / RSS"}' "$LOGS/bench.txt"
echo "comparators (encode_fixed): $(grep -e '^binstub' -e '^exe-' "$LOGS/bench.txt" | head -2 | tr '\n' ' ')"
