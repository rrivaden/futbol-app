#!/usr/bin/env bash
# Run on the dev desktop: ask the Mac watcher (scripts/mac-sim.sh --watch) to do
# one allowlisted action, and wait for its result. The dev desktop cannot reach
# the Mac, so this drops ~/futbol-sim/requests/<id>.req and the Mac picks it up
# on its next poll, then writes ~/futbol-sim/results/<id>.txt (and <id>.png).
#
# Usage: scripts/sim-request.sh <action> [--timeout SEC]
#   actions: screenshot | upload-fit | upload-logs | report-latest | reload | ping
set -euo pipefail
BASE="$HOME/futbol-sim"
REQ_DIR="$BASE/requests"
RES_DIR="$BASE/results"
FIT_DIR="$BASE/fit"
TIMEOUT=60
die() { echo "sim-request: error: $*" >&2; exit 1; }
usage() {
  cat <<EOF
Usage: $(basename "$0") <action> [--timeout SEC]
Asks the Mac watcher (mac-sim.sh --watch) to run one action and prints the result.
Actions:
  screenshot   Capture the simulator window; saved as $RES_DIR/<id>.png
  upload-fit   Search for and upload new FIT files now (to $FIT_DIR/)
  upload-logs  Upload changed simulator logs (to ~/futbol-sim/logs/, plus latest.log)
  report-latest
               Render the match report for the newest uploaded FIT file
               (~/futbol-sim/reports/<name>.html here and on the Mac)
  reload       Restart the app in the simulator with the current build (new log)
  ping         Check that the watcher is alive
Options:
  --timeout SEC  Seconds to wait for the result (default: $TIMEOUT)
  --help         Show this help.
EOF
}
ACTION=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --timeout) [[ $# -ge 2 ]] || die "--timeout needs a value"; TIMEOUT="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; die "unknown option: $1" ;;
    *) [[ -z "$ACTION" ]] || die "only one action allowed"; ACTION="$1"; shift ;;
  esac
done
[[ -n "$ACTION" ]] || { usage >&2; die "missing action"; }
case "$ACTION" in   # same allowlist as mac-sim.sh
  screenshot|upload-fit|upload-logs|report-latest|reload|ping) ;;
  *) usage >&2; die "unknown action: $ACTION" ;;
esac
[[ "$TIMEOUT" =~ ^[1-9][0-9]*$ ]] || die "--timeout must be a positive integer (got '$TIMEOUT')"

mkdir -p "$REQ_DIR" "$RES_DIR" "$FIT_DIR"
chmod 700 "$REQ_DIR" "$RES_DIR" "$FIT_DIR"
id="$(date +%Y%m%d-%H%M%S)-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
req="$REQ_DIR/$id.req"
res="$RES_DIR/$id.txt"
png="$RES_DIR/$id.png"
# Write a hidden temp file, then rename: the watcher never sees a half-written request.
printf '%s\n' "$ACTION" >"$REQ_DIR/.$id.tmp"
mv -f "$REQ_DIR/.$id.tmp" "$req"
echo "==> Request $id: $ACTION (waiting up to ${TIMEOUT}s)"

deadline=$((SECONDS + TIMEOUT))
while [[ ! -s "$res" ]]; do
  if (( SECONDS >= deadline )); then
    rm -f "$req"   # don't let a stale request run later
    die "no result after ${TIMEOUT}s. Is 'mac-sim.sh --watch' running on the Mac (without --no-upload)?"
  fi
  sleep 1
done
sleep 1   # the result is copied in by scp; give it a moment to finish
cat "$res"
[[ -f "$png" ]] && echo "Screenshot: $png"
case "$(head -n 1 "$res")" in
  ok\ *) exit 0 ;;
  *) exit 2 ;;
esac
