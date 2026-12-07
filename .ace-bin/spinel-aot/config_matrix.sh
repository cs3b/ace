#!/bin/bash
# Run 5: ace-config differential matrix: compiled binary vs bin/ace-config.
#
# PASS        stdout + exit code identical
# PASS*       identical after masking what a standalone binary cannot know:
#             the installed-gem source of a package (no RubyGems registry)
# KNOWN-DIFF  runs, differs for a recorded reason
#
# Usage: NATIVE=<binary> .ace-bin/spinel-aot/config_matrix.sh
set -u
WT="$(cd "$(dirname "$0")/../.." && pwd)"
NATIVE="${NATIVE:-$WT/.ace-local/ace-aot/ace-config-native}"
RUBY="$WT/bin/ace-config"
TMP="${TMPDIR:-/tmp}"
COUT="$TMP/ac-c.out"
NOUT="$TMP/ac-n.out"
pass=0; star=0; known=0; fail=0; n=0

# CRuby tags a package [local+gem] and prints a "Gem:" path when it is
# installed as a gem too; a standalone binary only sees the source tree.
mask_gem_source() {
  sed -E -e 's/\[local\+gem\]/[local]/' -e '/^[[:space:]]+Gem: /d' "$1"
}

report() {
  desc="$1"; kind="$2"; shift 2
  n=$((n+1))
  (cd "$WT" && "$RUBY" "$@" >"$COUT" 2>/dev/null; echo "rc=$?" >>"$COUT")
  (cd "$WT" && "$NATIVE" "$@" >"$NOUT" 2>/dev/null; echo "rc=$?" >>"$NOUT")
  case "$kind" in
    PASS)
      if cmp -s "$COUT" "$NOUT"; then
        pass=$((pass+1)); echo "PASS: $desc"
      else
        fail=$((fail+1)); echo "FAIL: $desc"; diff "$COUT" "$NOUT" | head -8
      fi
      ;;
    "PASS*")
      mask_gem_source "$COUT" > "$COUT.n"
      if cmp -s "$COUT.n" "$NOUT"; then
        star=$((star+1)); echo "PASS*: $desc (after masking installed-gem sources)"
      else
        fail=$((fail+1)); echo "FAIL: $desc"; diff "$COUT.n" "$NOUT" | head -8
      fi
      ;;
    KNOWN-DIFF)
      known=$((known+1))
      # stdout lines and the exit code, without the "rc=" line report appends
      summary() { printf '%s lines rc=%s' "$(sed '$d' "$1" | wc -l | tr -d ' ')" "$(tail -1 "$1")"; }
      echo "KNOWN-DIFF: $desc -- cruby $(summary "$COUT"), native $(summary "$NOUT")"
      diff "$COUT" "$NOUT" | head -6
      ;;
  esac
}

report "version"          PASS      version
report "--version"        PASS      --version
report "help"             PASS      help
report "--help"           PASS      --help
report "-h"               PASS      -h
report "unknown command"  PASS      bogus
report "sync --help"      PASS      sync --help
report "diff --help"      PASS      diff --help
report "doctor --help"    PASS      doctor --help
report "list"             "PASS*"   list
report "list --verbose"   "PASS*"   list --verbose
report "diff --local"     PASS      diff --local
report "sync --dry-run"   PASS      sync --dry-run
# doctor's provider checks need the real ace-llm and an installed
# ace-llm-providers-cli; the compiled binary carries raising stubs.
report "doctor (no probe)" KNOWN-DIFF doctor --no-probe --no-color
report "doctor --json"     KNOWN-DIFF doctor --no-probe --json

echo ""
echo "config matrix: $pass passed, $star passed after masking, $known known differences, $fail failed ($n cases)"
[ "$fail" = "0" ]
