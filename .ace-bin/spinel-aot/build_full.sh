#!/bin/sh
# Run 4/5: full ace-support-cli stack build (Parser/TwoTierHelp/command
# classes). The sources are compiled as tracked; a copy is staged only
# for the two text patches below (PYSTUB1, PYSTUB15), each with the
# reason it is still needed. See results/baseline.md.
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

# PYSTUB1 (Run 4, still needed): keep the real EncodeCommand.execute for
# CRuby; under SPINEL route through execute_compiled -- the default
# encode path uses encode_cli (parse+encode in one static Time context),
# and count/split parse through a single-source parse_compiled to keep
# `time` monomorphic. Without this patch the binary compiles (the CRuby
# path's Time.parse no longer refuses) but answers 6/19 and 25/48.
python3 - "$COPY/ace-b36ts/lib/ace/b36ts/commands/encode_command.rb" <<'PYSTUB'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("Molecules::ConfigResolver", "::Ace::B36ts::Molecules::ConfigResolver")
s = s.replace("Atoms::CompactIdEncoder", "::Ace::B36ts::Atoms::CompactIdEncoder")
s = s.replace("Atoms::Formats", "::Ace::B36ts::Atoms::Formats")
old = """          def execute(time_string, options = {})
            time = parse_time(time_string)"""
new = """          def execute(time_string, options = {})
            if defined?(SPINEL)
              return execute_compiled(time_string, options)
            end

            time = parse_time(time_string)"""
assert old in s, "execute anchor"
s = s.replace(old, new)
compiled = """
          # Compiled-build entry: see PYSTUB1 note in build_full.sh.
          def execute_compiled(time_string, options = {})
            if options[:split]
              raise ArgumentError, "--split and --format are mutually exclusive" if options[:format]
              raise ArgumentError, "--split and --count are mutually exclusive" if options[:count]
            end

            config = ::Ace::B36ts::Molecules::ConfigResolver.resolve(options)

            display_config_summary("encode", config, options)

            if options[:split]
              time = parse_compiled(time_string)
              levels = parse_split_levels(options[:split])
              output = ::Ace::B36ts::Atoms::CompactIdEncoder.encode_split(
                time,
                levels: levels,
                year_zero: config[:year_zero],
                alphabet: config[:alphabet]
              )

              if options[:path_only]
                puts output[:path]
              elsif options[:json]
                puts JSON.generate(output.transform_keys(&:to_s))
              else
                display_split_output(levels, output)
              end
              return 0
            end

            format = options[:format]
            format = format.to_s.tr("-", "_").to_sym if format
            format ||= config[:default_format]&.to_sym || :"2sec"

            if options[:count]
              time = parse_compiled(time_string)
              ids = ::Ace::B36ts::Atoms::CompactIdEncoder.encode_sequence(
                time,
                count: options[:count].to_i,
                format: format,
                year_zero: config[:year_zero],
                alphabet: config[:alphabet]
              )

              if options[:json]
                puts JSON.generate(ids)
              else
                ids.each { |id| puts id }
              end
              return 0
            end

            if ::Ace::B36ts::Atoms::Formats.timestamp?(time_string)
              time = parse_compiled(time_string)
              puts ::Ace::B36ts::Atoms::CompactIdEncoder.encode_with_format(
                time,
                format: format,
                year_zero: config[:year_zero],
                alphabet: config[:alphabet]
              )
              return 0
            end

            puts ::Ace::B36ts::Atoms::CompactIdEncoder.encode_cli(
              time_string,
              format.to_s,
              config[:year_zero],
              ::Ace::B36ts::Atoms::CompactIdEncoder::DEFAULT_ALPHABET
            )
            0
          end

          def parse_compiled(time_string)
            if time_string.nil? || time_string.empty? || time_string == "now"
              Time.now.utc
            elsif ::Ace::B36ts::Atoms::Formats.timestamp?(time_string)
              ::Ace::B36ts::Atoms::Formats.parse_timestamp(time_string)
            else
              ::Ace::B36ts::Glue.parse_time_string(time_string)
            end
          end
"""
anchor = "          def execute(time_string, options = {})"
s = s.replace(anchor, compiled + "\n" + anchor, 1)
open(p, "w").write(s)
print("execute_compiled added")
PYSTUB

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
