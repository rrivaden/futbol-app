#!/usr/bin/env bash
# Capture the Garmin core's actual values for one Behaviour_Vector file
# (shared/vectors/README.md, "Where expected values come from").
#
# Usage: tools/vectorgen/capture.sh <vector.json>
#
# Generates the vector's Monkey C test into bin/vectors/capture/<name>/ (never
# into garmin/test), turns every step's early `return false;` into `ok = true;`
# so every check runs, builds it with garmin/test/Fakes.mc and Prng.mc, runs it
# in the simulator container and prints one line per mismatch:
#   <id> step <n> <what>: expected <X> got <Y>
# It also writes bin/vectors/capture/<name>.suggested.json: the vector with each
# mismatching expected value replaced by the actual one (enum ordinals turned
# into names). Nothing under shared/vectors is written; review the suggestion
# and copy it over yourself. The probe sources and .prg are deleted on exit;
# the run log stays at bin/vectors/capture/<name>.run.log.
set -euo pipefail
TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TOOL_DIR/../.." && pwd)"
die() { echo "capture.sh: error: $*" >&2; exit 1; }
[[ $# -eq 1 ]] || die "usage: tools/vectorgen/capture.sh <vector.json>"
VEC="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
[[ -f "$VEC" ]] || die "$1 not found"
NAME="$(basename "$VEC" .json)"
OUT="$ROOT/bin/vectors/capture"
WORK="$OUT/$NAME"
PRG="$WORK/out/$NAME.prg"   # monkeyc writes its side files next to it
LOG="$OUT/$NAME.run.log"
SUGGEST="$OUT/$NAME.suggested.json"

# shellcheck source=../../scripts/build.sh
source "$ROOT/scripts/build.sh"
cleanup() {
  [[ -n "${SIM_CONTAINER:-}" ]] && docker rm -f "$SIM_CONTAINER" >/dev/null 2>&1 || true
  rm -rf "$WORK" "$OUT/$NAME.jungle" "$OUT/$NAME.build.log"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

rm -rf "$WORK" "$SUGGEST"
mkdir -p "$WORK/in" "$WORK/src" "$WORK/out"
cp "$VEC" "$WORK/in/"
( cd "$ROOT" && node tools/vectorgen/gen.mjs --vectors "$WORK/in" --out "$WORK/src" ) \
  || die "gen.mjs failed for $VEC"
src="$(ls "$WORK"/src/Vec*Test.mc 2>/dev/null || true)"
[[ -n "$src" ]] || die "$VEC generates no Garmin test (no vector targets garmin)"
# Log-instead-of-fail: only the per-step `if (!ok) { return false; }` blocks.
# The periodStats.size guard stays, because indexing a short list would crash.
perl -0pi -e 's/if \(!ok\) \{\s*return false;\s*\}/ok = true;/g' "$src"
cp "$ROOT/garmin/test/Fakes.mc" "$ROOT/garmin/test/Prng.mc" "$WORK/src/"
printf 'base.sourcePath = %s;%s\n' "$GARMIN_DIR/source" "$WORK/src" > "$OUT/$NAME.jungle"
echo "Building probe for $(basename "$VEC")..."
if ! ( JUNGLE="$JUNGLE;$OUT/$NAME.jungle" compile "$PRG" --unit-test ) >"$OUT/$NAME.build.log" 2>&1; then
  tail -n 30 "$OUT/$NAME.build.log" >&2
  die "probe build failed"
fi
docker_sim
echo "Running probe in the simulator..."
rc=0
run_prg_in_sim "$PRG" "$LOG" "futbol-capture-$$" || rc=$?
SIM_CONTAINER=""
grep -Eq '^(PASSED|FAILED) \(passed=' "$LOG" || { tail -n 30 "$LOG" >&2; die "no test result in $LOG (exit $rc)"; }
node "$TOOL_DIR/capture.mjs" "$VEC" "$LOG" "$SUGGEST" "$ROOT/garmin/source/core"
