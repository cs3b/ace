#!/bin/sh
# Compile every reproducer with $SPINEL and compare its output with the
# <name>.expected file (CRuby's output).
# Usage: SPINEL=<path-to-spinel> .ace-bin/spinel-aot/repros/run.sh [name...]
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${TMPDIR:-/tmp}/ace-spinel-repros"
mkdir -p "$OUT"
: "${SPINEL:?set SPINEL=/path/to/spinel}"
"$SPINEL" --version
names="$*"
[ -n "$names" ] || names="$(ls "$HERE"/*.rb | sed -e "s#$HERE/##" -e 's/\.rb$//')"
for name in $names; do
  src="$HERE/$name.rb"
  bin="$OUT/$name"
  arg="$(sed -n 's/^# Run: ruby [^ ]* \(.*\)$/\1/p' "$src" | head -1)"
  # shellcheck disable=SC2086  # the argument line is a word list
  expected=$(cd "$HERE" && ruby "$(basename "$src")" $arg 2>&1)
  if [ "$expected" != "$(cat "$HERE/$name.expected")" ]; then
    echo "[$name] BROKEN REPRO: CRuby printed: $expected"
    continue
  fi
  rm -f "$bin"
  # shellcheck disable=SC2086
  if ! "$SPINEL" "$src" -o "$bin" > "$OUT/$name.log" 2>&1; then
    echo "[$name] NOCOMPILE: $(grep -m1 -E 'error:' "$OUT/$name.log" | sed -e "s#$OUT/##" | cut -c1-150)"
    continue
  fi
  # shellcheck disable=SC2086
  got=$("$bin" $arg 2>&1)
  if [ "$got" = "$expected" ]; then
    echo "[$name] ok"
  else
    echo "[$name] WRONG: $(printf '%s' "$got" | head -2 | cut -c1-150)"
  fi
done
