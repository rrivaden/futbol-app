#!/usr/bin/env bash
# Run on the build host: ask the Mac watcher (scripts/mac-sim.sh --watch) to do
# one allowlisted action, and wait for its result. The build host cannot reach
# the Mac, so this drops ~/futbol-sim/requests/<id>.req and the Mac picks it up
# on its next poll, then writes ~/futbol-sim/results/<id>.txt (and <id>.png;
# build actions also upload files to ~/futbol-sim/results/<id>/).
#
# Usage: scripts/sim-request.sh <action> [--timeout SEC]
#   actions: screenshot | upload-fit | upload-logs | report-latest | reload | ping
#   build actions (Mac started with --allow-build-actions):
#            android-emu-test | apple-core-test | watch-test | watch-ui-test | ios-test | sync-e2e
# The watcher starts the Connect IQ simulator only when a request needs it: the
# first screenshot or reload after it starts (unless it runs with --garmin) loads
# the current bin/futbol.prg and starts the simulator, which can take up to a
# minute; use --timeout 120 for that one. The other words never start it.
# While a build action runs, the watcher uploads the end of its log to
# ~/futbol-sim/results/<id>.progress about every 30 s; this script prints each
# new line of it once, as "mac| <line>", after a "==> Mac: ..." status line.
# Exit status: 0 ok, 2 error, 3 needs-user (do the step shown, then run again).
set -euo pipefail
BASE="$HOME/futbol-sim"
REQ_DIR="$BASE/requests"
RES_DIR="$BASE/results"
FIT_DIR="$BASE/fit"
TIMEOUT=60
BUILD_TIMEOUT=1800
die() { echo "sim-request: error: $*" >&2; exit 1; }
usage() {
  cat <<EOF
Usage: $(basename "$0") <action> [--timeout SEC]
Asks the Mac watcher (mac-sim.sh --watch) to run one action and prints the result.
Actions:
  screenshot   Capture the simulator window; saved as $RES_DIR/<id>.png
               (starts the simulator and the app first if the watcher has not)
  upload-fit   Search for and upload new FIT files now (to $FIT_DIR/)
  upload-logs  Upload changed simulator logs (to ~/futbol-sim/logs/, plus latest.log)
  report-latest
               Render the match report for the newest uploaded FIT file
               (~/futbol-sim/reports/<name>.html here and on the Mac)
  reload       Restart the app in the simulator with the current build (new log;
               starts the simulator first if the watcher has not)
  ping         Check that the watcher is alive
Build actions (only if the Mac runs mac-sim.sh --watch --allow-build-actions;
otherwise "error: build actions not enabled"). Each syncs this tree into
~/futbol-src on the Mac, runs the command there and uploads the summary, log
and screenshots to $RES_DIR/<id>/:
  android-emu-test  scripts/android.sh emu-test
  apple-core-test   scripts/apple.sh core-test
  watch-test        scripts/apple.sh watch-test
  watch-ui-test     scripts/apple.sh watch-ui-test
  ios-test          scripts/apple.sh ios-test
  sync-e2e          scripts/apple.sh sync-e2e (steps from apple/e2e.select; empty fails, none = install only)
While they run, new lines of the Mac's action log are printed as "mac| ..."
(the watcher sends them about every 30 s).
A result starting "needs-user: <step>" means: do that step, then run again.
Options:
  --timeout SEC  Seconds to wait for the result (default: $TIMEOUT; build
                 actions: $BUILD_TIMEOUT). The first screenshot or reload
                 that starts the simulator may need 120.
  --help         Show this help.
Exit status: 0 ok, 2 error, 3 needs-user.
EOF
}
ACTION=""
TIMEOUT_SET=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --timeout) [[ $# -ge 2 ]] || die "--timeout needs a value"; TIMEOUT_SET="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; die "unknown option: $1" ;;
    *) [[ -z "$ACTION" ]] || die "only one action allowed"; ACTION="$1"; shift ;;
  esac
done
[[ -n "$ACTION" ]] || { usage >&2; die "missing action"; }
case "$ACTION" in   # same allowlist as mac-sim.sh
  screenshot|upload-fit|upload-logs|report-latest|reload|ping) ;;
  android-emu-test|apple-core-test|watch-test|watch-ui-test|ios-test|sync-e2e) TIMEOUT="$BUILD_TIMEOUT" ;;
  *) usage >&2; die "unknown action: $ACTION" ;;
esac
[[ -z "$TIMEOUT_SET" ]] || TIMEOUT="$TIMEOUT_SET"
[[ "$TIMEOUT" =~ ^[1-9][0-9]*$ ]] || die "--timeout must be a positive integer (got '$TIMEOUT')"

mkdir -p "$REQ_DIR" "$RES_DIR" "$FIT_DIR"
chmod 700 "$REQ_DIR" "$RES_DIR" "$FIT_DIR"
id="$(date +%Y%m%d-%H%M%S)-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
req="$REQ_DIR/$id.req"
res="$RES_DIR/$id.txt"
png="$RES_DIR/$id.png"
prog="$RES_DIR/$id.progress"
# Write a hidden temp file, then rename: the watcher never sees a half-written request.
printf '%s\n' "$ACTION" >"$REQ_DIR/.$id.tmp"
mv -f "$REQ_DIR/.$id.tmp" "$req"
echo "==> Request $id: $ACTION (waiting up to ${TIMEOUT}s)"

# show_progress: print what is new in the progress file the watcher uploads
# while a build action runs: its "# " header when it changed, then each
# "<line number><TAB><text>" line above the last number printed (so nothing is
# printed twice). Lines that dropped out of the window before we saw them are
# counted, not printed.
shown_line=0
shown_head=""
show_progress() {
  local content line n text head="" skipped
  [[ -f "$prog" ]] || return 0
  content="$(cat "$prog" 2>/dev/null)" || return 0   # the watcher may remove it at any time
  while IFS= read -r line; do
    case "$line" in
      '# '*) head="${line#\# }"
             [[ "$head" == "$shown_head" ]] || { echo "==> Mac: $head"; shown_head="$head"; } ;;
      *$'\t'*)
        n="${line%%$'\t'*}"; text="${line#*$'\t'}"
        if [[ ! "$n" =~ ^[1-9][0-9]*$ ]] || (( n <= shown_line )); then continue; fi
        skipped=$((n - shown_line - 1))
        (( skipped == 0 )) || echo "mac| ... ($skipped lines not shown; the full action.log comes with the result)"
        printf 'mac| %s\n' "$text"
        shown_line="$n" ;;
    esac
  done <<<"$content"
}
deadline=$((SECONDS + TIMEOUT))
while [[ ! -s "$res" ]]; do
  show_progress
  if (( SECONDS >= deadline )); then
    rm -f "$req"   # don't let a stale request run later
    die "no result after ${TIMEOUT}s. Is 'mac-sim.sh --watch' running on the Mac (without --no-upload)?"
  fi
  sleep 1
done
sleep 1   # the result is copied in by scp; give it a moment to finish
cat "$res"
[[ -f "$png" ]] && echo "Screenshot: $png"
[[ -d "$RES_DIR/$id" ]] && echo "Files: $RES_DIR/$id/"
case "$(head -n 1 "$res")" in
  ok\ *) exit 0 ;;
  needs-user:\ *) exit 3 ;;
  *) exit 2 ;;
esac
