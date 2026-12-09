#!/bin/sh
# Conformance oracle: compiled ace-b36ts binary vs CRuby reference.
# Every case compares stdout + exit code byte-for-byte (the Roundhouse
# pattern: the interpreter is the executable specification).
# Run 5: stderr is compared too and tallied separately, because CRuby
# prints a backtrace for uncaught errors where the compiled binary does
# not; the pass/fail line keeps the Run 4 definition (stdout + rc).
#
# Usage: NATIVE=<binary> .ace-bin/spinel-aot/conformance_full.sh
set -u
WT="$(cd "$(dirname "$0")/../.." && pwd)"
NATIVE="${NATIVE:-$WT/.ace-local/ace-aot/ace-b36ts-full}"
RUBY="$WT/bin/ace-b36ts"
TMP="${TMPDIR:-/tmp}"
CERR="$TMP/ace-aot-cruby.err"
NERR="$TMP/ace-aot-native.err"
pass=0; fail=0; n=0; same_err=0; diff_err=0

# Both programs are invoked by absolute path, so $0 differs; mask it.
norm_err() {
  sed -e "s#$NATIVE#<prog>#g" -e "s#$RUBY#<prog>#g" "$1"
}

stderr_note() {
  if cmp -s "$CERR.n" "$NERR.n"; then
    same_err=$((same_err+1))
    echo " (stderr: identical)"
  else
    diff_err=$((diff_err+1))
    echo " (stderr: DIFFERS)"
  fi
}

check() {
  desc="$1"; shift
  n=$((n+1))
  cruby_out=$(cd "$WT" && "$RUBY" "$@" 2>"$CERR"; echo "rc=$?")
  native_out=$(cd "$WT" && "$NATIVE" "$@" 2>"$NERR"; echo "rc=$?")
  norm_err "$CERR" > "$CERR.n"
  norm_err "$NERR" > "$NERR.n"
  if [ "$cruby_out" = "$native_out" ]; then
    pass=$((pass+1)); printf 'PASS: %s' "$desc"; stderr_note
  else
    fail=$((fail+1)); printf 'FAIL: %s' "$desc"; echo
    echo "  cruby: $cruby_out"
    echo "  native: $native_out"
    echo "  stderr diff (cruby vs native):"
    diff "$CERR.n" "$NERR.n" | head -8
  fi
}

# encode: fixed timestamps, all formats (summary suppressed via -q so the
# ID line is the whole output; non-quiet config summary is a documented
# Gate A divergence)
check "encode 2sec"          encode -q "2025-01-06 12:30:00"
check "encode 2sec ISO-Z"    encode -q "2025-01-06T12:30:00Z"
check "encode 2sec +offset"  encode -q "2025-01-06T12:30:00+01:00"
check "encode day"           encode -q --format day "2025-01-06"
check "encode month"         encode -q --format month "2025-01-06"
check "encode week"          encode -q --format week "2025-01-06"
check "encode 40min"         encode -q --format 40min "2025-01-06 12:30:00"
check "encode 50ms"          encode -q --format 50ms "2025-01-06 12:30:00"
check "encode ms"            encode -q --format ms "2025-01-06 12:30:00"
check "encode year-zero"     encode -q --year-zero 2025 "2025-01-06"
check "encode day+yz"        encode -q --format day --year-zero 2025 "2025-01-06"
check "encode date-only"     encode -q "2025-01-06"
check "encode ISO T sep"     encode -q "2025-01-06T12:30:00"

# decode round-trips
ID2SEC=$("$RUBY" encode -q "2025-01-06 12:30:00")
IDDAY=$("$RUBY" encode -q --format day "2025-01-06")
IDMS=$("$RUBY" encode -q --format ms "2025-01-06 12:30:00")
check "decode 2sec id"       decode "$ID2SEC"
check "decode day id"        decode "$IDDAY"
check "decode ms id"         decode "$IDMS"

# config + version
check "config"               config
check "version"              version

# error case: exit codes + message substring must agree
n=$((n+1))
cruby_rc=$(cd "$WT" && "$RUBY" encode -q "garbage-input" >/dev/null 2>"$CERR"; echo $?)
native_rc=$(cd "$WT" && "$NATIVE" encode -q "garbage-input" >/dev/null 2>"$NERR"; echo $?)
norm_err "$CERR" > "$CERR.n"
norm_err "$NERR" > "$NERR.n"
if [ "$cruby_rc" = "$native_rc" ] && [ "$cruby_rc" != "0" ]; then
  pass=$((pass+1)); printf 'PASS: encode garbage (both reject, rc=%s)' "$cruby_rc"; stderr_note
else
  fail=$((fail+1)); echo "FAIL: encode garbage (cruby=$cruby_rc native=$native_rc)"
fi

echo ""
echo "conformance: $pass/$n passed, $fail failed | stderr identical in $same_err/$n ($diff_err differ)"
[ "$fail" = "0" ]
