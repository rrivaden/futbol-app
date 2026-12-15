#!/usr/bin/env bash
# Build and test helper for the Apple apps (apple/): Apple_Core (SwiftPM),
# XcodeGen and xcodebuild for the Watch_App and the iOS_Companion.
#
# Usage: scripts/apple.sh <command>   (scripts/apple.sh help lists them)
#
# Every command writes its full output to a log file and prints a short
# summary, like scripts/build.sh. By hand the log and summary go to
# apple/build/logs/ (<command>-<timestamp>.log, <command>-summary.txt). Under
# the Mac watcher (mac-sim.sh --watch --allow-build-actions sets
# FUTBOL_RESULT_DIR) they go to $FUTBOL_RESULT_DIR as apple-<command>.log and
# summary.txt, with the test screenshots, and are uploaded to the Build_Host.
#
# Exit status: 0 pass, 1 fail, 3 a step needs the user (last summary line
# "needs-user: <step>"; do it and run again).
#
# Simulators (design "Testing Strategy", spikes S1, S6, S7): the watch
# simulator is picked by name ("Apple Watch Series 12 (42mm)" on the newest
# watchOS runtime, override SIM_UDID or SIM_NAME); the iPhone is the watch's
# paired phone (override PHONE_UDID). A running Device Hub (Xcode 27) or
# Simulator (Xcode 26 and older) process is required. Simulators are never
# erased: the one-time manual HealthKit grant lives in the pinned watch
# simulator (docs/testing.md).
#
# One device set at a time (16 GB Mac): before watch-test, watch-ui-test,
# ios-test and sync-e2e every Android emulator and every Booted simulator the
# command does not need is shut down (normal shutdown, nothing erased); on exit
# the simulators the run booted are shut down again, and Device Hub or Simulator
# is quit if the run opened it. KEEP_DEVICES=1 turns that off. See
# scripts/lib/mac-devices.sh and docs/testing.md.
#
# Must stay compatible with macOS /bin/bash 3.2 (no timeout(1), no mapfile,
# no associative arrays).
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPLE_DIR="$PROJECT_ROOT/apple"
CORE_DIR="$APPLE_DIR/FutbolCore"
BUILD_DIR="$APPLE_DIR/build"
DERIVED="$BUILD_DIR/DerivedData"
RESULTS="$BUILD_DIR/results"
XCODEPROJ="$APPLE_DIR/Futbol.xcodeproj"
SWIFT_IMAGE="${SWIFT_IMAGE:-swift:6.4.2-bookworm}"   # tag follows the Mac's Swift (S1, S2)
SIM_NAME="${SIM_NAME:-Apple Watch Series 12 (42mm)}"
WATCH_BUNDLE="io.github.rrivaden.futbol.watchkitapp"
PHONE_BUNDLE="io.github.rrivaden.futbol"
TEST_TIMEOUT="${TEST_TIMEOUT:-1500}"
E2E_STEP_TIMEOUT="${E2E_STEP_TIMEOUT:-400}"   # sync-e2e: seconds per selected step
E2E_BUDGET="${E2E_BUDGET:-1500}"              # sync-e2e: seconds for all steps, from the start of the command
# One simulator at a time, no parallel clones (16 GB Mac).
XC_LIMITS="-parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1"
UDID_RE='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'

usage() {
  cat <<EOF
Usage: scripts/apple.sh <command>
Commands:
  core-test-docker
             Build Host (Linux): swift test for apple/FutbolCore in Docker
             ($SWIFT_IMAGE, repository mounted, FUTBOL_SHARED_DIR=/src/shared).
  core-test  swift test for apple/FutbolCore with the local toolchain (the
             Mac's Xcode; on Linux only if swift is on PATH, else use
             core-test-docker). Mailbox word: apple-core-test.
             Both skip CrossCoreRecordTests.testAndroidRecords (it needs the
             git-ignored Android records); both write the Apple records
             shared/fixtures/match-record/generated/apple-p3-NN.json.
  cross-core-test-docker
  cross-core-test
             Task 7.7: only CrossCoreRecordTests.testAndroidRecords, in Docker
             or with the local toolchain: decodes the Android records
             (generated/generated-*.json, written by scripts/android.sh
             core-test). Fails with "run scripts/android.sh core-test first"
             when there is none. No Mailbox word.
  gen        Mac: xcodegen generate (apple/project.yml -> apple/Futbol.xcodeproj).
  watch-build
             Mac: gen, then build FutbolWatch and its test bundles for the
             watch simulator (build-for-testing).
  watch-test Mac: gen, build, then HealthAuthSetupTest first (if it exists
             yet), then the FutbolWatchTests XCTest suite on the watch
             simulator. Mailbox word: watch-test.
  watch-ui-test
             Mac: as watch-test, then FutbolWatchUITests (XCUITest) instead of
             FutbolWatchTests; screenshots are exported from the result
             bundle. Mailbox word: watch-ui-test.
  ios-test   Mac: gen, build, then FutbolPhoneTests and FutbolPhoneUITests on
             the watch's paired iPhone simulator, or the lines of
             apple/ios-test.select (unit:<id>, ui:<id>) when it exists.
             Mailbox word: ios-test.
  sync-e2e   Mac: paired-simulator end to end (design "Sync end to end"):
             installs both apps, loads the simulator-only wcd shim in both
             simulators (removed again on every exit path), launches the phone
             app, then runs the steps of apple/e2e.select (one per line:
             watch:<only-testing id> or phone:<only-testing id>, in order;
             bgwatch:<id> starts a watch step in the background, alongside the
             next step; the single word none = install and launch only). An
             absent or empty selection FAILS. After a bgwatch pair, the phone
             log (phone-live.log) gives the "live stream stop:" line (the last
             received status at most LIVE_STOP_S s (30) after the last close)
             and the watch log (watch-live.log) the "watch live:" counts.
             Mailbox word: sync-e2e.
  lock       Mac: Device Hub "Controls > Lock" on the watch simulator (Always
             On). Needs Accessibility permission for the terminal (osascript).
  help       Show this help.
Environment:
  SIM_UDID     watch simulator UDID (default: by SIM_NAME)
  SIM_NAME     watch simulator name (default: $SIM_NAME)
  PHONE_UDID   iPhone simulator UDID (default: the watch's paired phone)
  SWIFT_IMAGE  Docker image for core-test-docker (default: $SWIFT_IMAGE)
  TEST_TIMEOUT seconds per xcodebuild or swift test run (default: $TEST_TIMEOUT)
  E2E_STEP_TIMEOUT  sync-e2e: seconds per selected step (default: $E2E_STEP_TIMEOUT)
  E2E_BUDGET   sync-e2e: seconds for all steps from the start (default: $E2E_BUDGET); a
               step that cannot finish inside it is "not run: budget" and fails
  KEEP_DEVICES 1: do not stop any emulator or simulator before or after (debugging)
  KEEP_PHONE   1: watch-test and watch-ui-test also keep the paired phone booted
  WCD_SHIM_SRC sync-e2e: shim source (default: apple/tools/wcd-shim/*.m,
               until task 0.9 moves it: spikes/s7-watchconnectivity/SimFix/s7wcdfix.m)
  SPAWN_T      sync-e2e: seconds per "simctl spawn ... launchctl" call of the shim (default: 30)
EOF
}

# --- output --------------------------------------------------------------------
CMD="${1:-help}"
case "$CMD" in help|-h|--help) usage; exit 0 ;; esac
if [[ -n "${FUTBOL_RESULT_DIR:-}" ]]; then
  OUT="$FUTBOL_RESULT_DIR"
  LOG="$OUT/apple-$CMD.log"
  SUM="$OUT/summary.txt"
else
  OUT="$BUILD_DIR/logs"
  LOG="$OUT/$CMD-$(date +%Y%m%d-%H%M%S).log"
  SUM="$OUT/$CMD-summary.txt"
fi
mkdir -p "$OUT"
: >"$SUM"
: >>"$LOG"
log() { echo "$*" >>"$LOG"; }
sum() { echo "$*" | tee -a "$SUM"; }
# tmo <seconds> <cmd...>: run cmd (a command or a function) with a time limit;
# macOS has no timeout(1). A watchdog subshell sends TERM (to cmd and its
# children), then KILL 3 s later. Returns cmd's status (143/137 when stopped).
tmo() {
  local secs="$1" pid wd rc=0
  shift
  "$@" &
  pid=$!
  ( i=0
    while (( i < secs )); do sleep 1; kill -0 "$pid" 2>/dev/null || exit 0; i=$((i + 1)); done
    echo "tmo: stopping after ${secs}s: $*" >>"$LOG"
    pkill -TERM -P "$pid" 2>/dev/null; kill -TERM "$pid" 2>/dev/null
    sleep 3
    pkill -KILL -P "$pid" 2>/dev/null; kill -KILL "$pid" 2>/dev/null
    exit 0 ) </dev/null >/dev/null 2>&1 &
  wd=$!
  wait "$pid" || rc=$?
  kill "$wd" 2>/dev/null || true
  wait "$wd" 2>/dev/null || true
  return "$rc"
}
# One device set at a time (scripts/lib/mac-devices.sh, docs/testing.md): the
# Mac has 16 GB. KEEP_DEVICES=1 skips every stop and shutdown.
# shellcheck source=lib/mac-devices.sh
. "$PROJECT_ROOT/scripts/lib/mac-devices.sh"
# Test selection files apple/e2e.select and apple/ios-test.select (phase 9 plan, D15).
# shellcheck source=lib/apple-select.sh
. "$PROJECT_ROOT/scripts/lib/apple-select.sh"
# Live stream stop check of sync-e2e (task 9.33).
# shellcheck source=lib/apple-live.sh
. "$PROJECT_ROOT/scripts/lib/apple-live.sh"
run_t() { local secs="$1"; shift; log "\$ $*"; tmo "$secs" "$@" >>"$LOG" 2>&1; }
run() { run_t 120 "$@"; }
fail() { sum "RESULT: FAIL ($*)"; sum "Full log: $LOG"; exit 1; }
needs_user() { sum "Full log: $LOG"; sum "needs-user: $*"; exit 3; }
pass() { sum "RESULT: pass ($*)"; sum "Full log: $LOG"; exit 0; }

# Exit path (every exit, also fail/needs_user and INT/TERM): run the cleanup
# hooks registered by the command (sync-e2e: wcd shim removal), then the device
# policy cleanup (md_cleanup: simulators this run booted are shut down, the GUI
# app it opened is quit; it logs the "devices: ..." and "devices after cleanup
# (script): ..." lines to the log only, so the summary still ends with the result).
CLEANUP=""
CLEANED=""
on_exit() {
  local rc=$? c
  trap - EXIT
  set +e
  if [[ -z "$CLEANED" ]]; then
    CLEANED=1
    for c in $CLEANUP; do "$c"; done
  fi
  md_cleanup
  exit "$rc"
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- toolchain -------------------------------------------------------------------
# mailbox_word <command>: the Mailbox word that runs it on the Mac, if any.
mailbox_word() {
  case "$1" in
    core-test) echo apple-core-test ;;
    watch-test|watch-ui-test|ios-test) echo "$1" ;;
    *) echo "" ;;
  esac
}
require_mac() {
  [[ "$(uname -s)" == Darwin ]] && return 0
  local w
  w="$(mailbox_word "$CMD")"
  if [[ -n "$w" ]]; then
    fail "$CMD needs Xcode on the Mac; run it via the Mailbox: scripts/sim-request.sh $w"
  fi
  fail "$CMD needs Xcode on the Mac; run scripts/apple.sh $CMD there (no Mailbox word for it)"
}
# require_xcode: xcodebuild works; if xcode-select points to the Command Line
# Tools, use an installed Xcode.app through DEVELOPER_DIR (as run-s1.sh).
require_xcode() {
  require_mac
  if ! tmo 60 xcodebuild -version >/dev/null 2>&1; then
    local cand app=""
    for cand in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
      if [[ -x "$cand/Contents/Developer/usr/bin/xcodebuild" ]]; then app="$cand"; break; fi
    done
    [[ -n "$app" ]] || needs_user "install Xcode from the App Store and open it once"
    export DEVELOPER_DIR="$app/Contents/Developer"
    tmo 60 xcodebuild -version >/dev/null 2>>"$LOG" \
      || needs_user "open $app once and accept the license (or run: sudo xcodebuild -license accept)"
  fi
  sum "Xcode: $(tmo 60 xcodebuild -version | tr '\n' ' ')"
}
require_xcodegen() {
  command -v xcodegen >/dev/null 2>&1 || needs_user "install XcodeGen 2.49.0 or later on the Mac (brew install xcodegen)"
  sum "XcodeGen: $(xcodegen --version 2>/dev/null | tail -n 1)"
}

# --- simulators --------------------------------------------------------------------
# newest_section <os>: device lines of the last "-- <os> x.y --" section of
# `simctl list devices available` (the newest runtime).
newest_section() {
  tmo 30 xcrun simctl list devices available | awk -v os="-- $1 " '
    index($0, os) == 1 { buf = ""; insec = 1; next }
    /^-- /             { if (insec) keep = buf; insec = 0; next }
    insec              { buf = buf $0 "\n" }
    END                { if (insec) keep = buf; printf "%s", keep }'
}
udid_of() { sed -nE "s/.*\\(($UDID_RE)\\).*/\\1/p" | head -n 1; }
dev_line() { tmo 30 xcrun simctl list devices | grep -F "$1" | head -n 1 | sed 's/^ *//'; }
dev_os() { tmo 30 xcrun simctl list devices | awk -v u="$1" '/^-- /{s=$0} index($0,u){print s; exit}' | sed 's/^-- //; s/ --$//'; }
WATCH=""
pick_watch() {
  local devs pick="env SIM_UDID"
  WATCH="${SIM_UDID:-}"
  if [[ -z "$WATCH" ]]; then
    devs="$(newest_section watchOS)"
    # Exact name match: the trimmed line is "<name> (<UDID>) (<state>)".
    WATCH="$(printf '%s\n' "$devs" | awk -v n="$SIM_NAME (" '
      { sub(/^[ \t]+/, "") }
      index($0, n) == 1 && substr($0, length(n) + 1) ~ /^[0-9A-F]+-[0-9A-F]+-/ { print; exit }' | udid_of)"
    pick="name \"$SIM_NAME\""
  fi
  [[ -n "$WATCH" ]] || needs_user "add an \"$SIM_NAME\" simulator on the newest watchOS runtime (Device Hub), or set SIM_UDID"
  sum "Watch simulator: $(dev_line "$WATCH") on $(dev_os "$WATCH") (picked by $pick)"
}
PHONE=""
# pick_phone: PHONE_UDID, else the phone paired with $WATCH (`simctl list pairs`
# prints "<pair-udid> (<state>)", then "Watch: ..." and "Phone: ..." lines).
pick_phone() {
  local line pick="env PHONE_UDID"
  PHONE="${PHONE_UDID:-}"
  if [[ -z "$PHONE" ]]; then
    line="$(tmo 30 xcrun simctl list pairs | awk -v w="$WATCH" '
      /^[0-9A-F-]+ \(/ { mine = 0; next }
      /Watch:/ && index($0, w) { mine = 1; next }
      /Phone:/ && mine { print; exit }')"
    PHONE="$(printf '%s\n' "$line" | udid_of)"
    pick="pair of $WATCH"
  fi
  [[ -n "$PHONE" ]] || needs_user "pair the watch simulator with an iPhone simulator once (xcrun simctl pair $WATCH <iphone-udid>, see docs/testing.md), or set PHONE_UDID"
  sum "iPhone simulator: $(dev_line "$PHONE") on $(dev_os "$PHONE") (picked by $pick)"
}
# require_sim_gui <udid>: Device Hub (Xcode 27, process DeviceHub) or Simulator
# (process Simulator) must run; open it if neither does.
sim_gui_running() { pgrep -x DeviceHub >/dev/null 2>&1 || pgrep -x Simulator >/dev/null 2>&1; }
require_sim_gui() {
  local dev i=0
  if ! sim_gui_running; then
    log "simulator GUI (DeviceHub or Simulator) not running; opening it"
    open -b com.apple.iphonesimulator --args -CurrentDeviceUDID "$1" >>"$LOG" 2>&1 || {
      dev="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
      [[ -d "$dev/../Applications/DeviceHub.app" ]] && open "$dev/../Applications/DeviceHub.app" >>"$LOG" 2>&1
    } || true
    while ! sim_gui_running && (( i < 15 )); do sleep 1; i=$((i + 1)); done
  fi
  sim_gui_running || needs_user "open Device Hub (Xcode > Open Developer Tool > Device Hub) so the simulator screens are visible"
  sum "Simulator GUI: $(pgrep -x DeviceHub >/dev/null 2>&1 && echo DeviceHub || echo Simulator)"
}
# device_policy <udid>...: stop every Android emulator and every Booted
# simulator except the listed ones (the ones this command needs), and arrange
# for the EXIT trap to stop what the run boots or opens (simulators, emulators,
# Device Hub or Simulator). Call right after picking the devices, before
# anything boots them or opens the simulator GUI (require_sim_gui).
device_policy() {
  md_claim_sims "$@"
  stop_android_emulators
  stop_apple_simulators "$@"
  md_snapshot
  sum "$(md_start_line)"
}
# boot <udid>: boot and wait. Never erase (the HealthKit grant lives there).
boot() {
  xcrun simctl boot "$1" >>"$LOG" 2>&1 || true   # already booted is fine
  run_t 300 xcrun simctl bootstatus "$1" -b || fail "simulator $1 did not boot"
}

# --- xcodebuild ----------------------------------------------------------------------
do_gen() {
  require_xcodegen
  ( cd "$APPLE_DIR" && run_t 120 xcodegen generate --spec project.yml ) || fail "xcodegen generate failed"
  [[ -d "$XCODEPROJ" ]] || fail "xcodegen did not write $XCODEPROJ"
  sum "Generated: apple/Futbol.xcodeproj"
}
# build_for_testing <scheme> <udid>
build_for_testing() {
  if ! run_t "$TEST_TIMEOUT" xcodebuild build-for-testing -project "$XCODEPROJ" -scheme "$1" \
        -destination "id=$2" -derivedDataPath "$DERIVED" -jobs 4 $XC_LIMITS; then
    grep -E 'error:|requires a development team|Signing' "$LOG" | head -n 8 | tee -a "$SUM" || true
    fail "xcodebuild build-for-testing $1 failed"
  fi
  sum "Build: $1 ok (build-for-testing, no DEVELOPMENT_TEAM)"
}
# xc_test <name> <scheme> <udid> <xcodebuild test args...>: test-without-building
# with a result bundle; log in $OUT/<name>.log; screenshots exported to $OUT.
# Returns the xcodebuild status.
xc_test() {
  local name="$1" scheme="$2" udid="$3" rc=0 i=0 t=0 f counts
  shift 3
  mkdir -p "$RESULTS"
  rm -rf "$RESULTS/$name.xcresult" "$RESULTS/$name-att"
  log "\$ xcodebuild test-without-building -scheme $scheme -destination id=$udid $* (log: $OUT/$name.log)"
  tmo "$TEST_TIMEOUT" xcodebuild test-without-building -project "$XCODEPROJ" -scheme "$scheme" \
    -destination "id=$udid" -derivedDataPath "$DERIVED" \
    -resultBundlePath "$RESULTS/$name.xcresult" $XC_LIMITS "$@" >"$OUT/$name.log" 2>&1 || rc=$?
  counts="$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$OUT/$name.log" | tail -n 1 | sed 's/^ *//')"
  grep -E 'error: -\[|: error: .*XCTAssert|XCTestCase.*failed' "$OUT/$name.log" | head -n 5 | sed "s/^/  [$name] /" | tee -a "$SUM" || true
  if [[ -d "$RESULTS/$name.xcresult" ]] \
     && xcrun xcresulttool export attachments --path "$RESULTS/$name.xcresult" \
          --output-path "$RESULTS/$name-att" >>"$LOG" 2>&1; then
    for f in "$RESULTS/$name-att"/*.png "$RESULTS/$name-att"/*.jpeg "$RESULTS/$name-att"/*.jpg; do
      [[ -f "$f" ]] || continue
      i=$((i + 1)); cp "$f" "$OUT/$name-$i.${f##*.}"
    done
    # UI hierarchy and element debug descriptions (text attachments), uploaded
    # with the results so a UI failure can be read on the Build_Host (cycle 6).
    # The export's manifest.json maps the file names to attachment names.
    t=0
    for f in "$RESULTS/$name-att"/*.txt "$RESULTS/$name-att"/manifest.json; do
      [[ -f "$f" ]] || continue
      t=$((t + 1)); cp "$f" "$OUT/$name-att-$t.${f##*.}"
    done
  fi
  sum "$name: $([[ $rc -eq 0 ]] && echo pass || echo "FAIL (exit $rc)")${counts:+, $counts}$([[ $i -gt 0 ]] && echo ", $i screenshots")"
  return "$rc"
}
# HealthAuthSetupTest (design "HealthKit authorization in tests", task 8.10)
# runs first in watch-test and watch-ui-test. Its failure fails the command but
# never stops the suites that follow (the read-back test checks the grant itself).
SETUP_ID="FutbolWatchUITests/HealthAuthSetupTest"
have_setup_test() { grep -rqs 'class HealthAuthSetupTest' "$APPLE_DIR/FutbolWatchUITests"; }
watch_prepare() {
  require_xcode
  do_gen
  pick_watch
  # The watch tests ran with only the watch booted (S1, S6), so the paired
  # phone is shut down too; KEEP_PHONE=1 keeps it (pick_phone, then both).
  if [[ "${KEEP_PHONE:-}" == 1 ]]; then pick_phone; device_policy "$WATCH" "$PHONE"; else device_policy "$WATCH"; fi
  require_sim_gui "$WATCH"
  boot "$WATCH"
  build_for_testing FutbolWatch "$WATCH"
  # Location for the GPX route (design "HealthKit authorization in tests").
  run xcrun simctl privacy "$WATCH" grant location "$WATCH_BUNDLE" || sum "Location grant: failed (see log)"
}
# watch_route_start: a moving simulated location for the workout read-back test
# (task 8.10; no scheme location exists for the test action): every 10th
# waypoint of shared/fixtures/routes/pitch-loop.gpx, the loop 4 times, 4 m/s,
# as spikes/s6-workout/run-s6.sh does. Restarted (clear, then start) just
# before each test run, because one start in watch_prepare no longer reached
# the app minutes later (phase 8 Mac cycle 4). A failure is a summary line, not
# fatal; the EXIT trap clears the location again.
WATCH_GPX="$PROJECT_ROOT/shared/fixtures/routes/pitch-loop.gpx"
WATCH_ROUTE_CLEANUP=""
watch_route_start() {   # watch_route_start <test run name>
  local wpts=""
  if [[ -f "$WATCH_GPX" ]]; then
    wpts="$(sed -nE 's/.*lat="([-0-9.]+)" lon="([-0-9.]+)".*/\1,\2/p' "$WATCH_GPX" | awk 'NR % 10 == 1' | tr '\n' ' ')" || wpts=""
  fi
  if [[ -z "$wpts" ]]; then
    sum "GPX: no waypoints in $WATCH_GPX"
    return 0
  fi
  if [[ -z "$WATCH_ROUTE_CLEANUP" ]]; then
    CLEANUP="$CLEANUP watch_route_clear"
    WATCH_ROUTE_CLEANUP=1
  fi
  watch_route_clear
  # shellcheck disable=SC2086  # waypoints are lat,lon words
  if run xcrun simctl location "$WATCH" start --speed=4 $wpts $wpts $wpts $wpts; then
    sum "GPX ($1): pitch-loop.gpx playing ($(echo "$wpts" | wc -w | tr -d ' ') waypoints x4, 4 m/s)"
  else
    sum "GPX ($1): simctl location start failed (see log)"
  fi
}
watch_route_clear() {
  run xcrun simctl location "$WATCH" clear >/dev/null 2>&1 || true
}
run_setup_test() {   # returns 1 if the setup test ran and failed
  if have_setup_test; then
    xc_test health-auth-setup FutbolWatch "$WATCH" -only-testing:"$SETUP_ID" || return 1
  else
    sum "health-auth-setup: not present yet (task 8.10)"
  fi
}

# --- commands --------------------------------------------------------------------------
# Task 7.7: the Apple_Core test that decodes the git-ignored Android records runs only in
# cross-core-test(-docker), so core-test(-docker) pass on a fresh checkout and on the Mac.
CROSS_TEST="CrossCoreRecordTests.testAndroidRecords"
core_args() {
  case "$CMD" in
    cross-core-test*) echo "--filter $CROSS_TEST" ;;
    *) echo "--skip $CROSS_TEST" ;;
  esac
}
cmd_core_test() {
  local swift="swift" rc=0 counts
  if [[ "$(uname -s)" == Darwin ]]; then
    require_xcode
    swift="xcrun swift"
  elif ! command -v swift >/dev/null 2>&1; then
    fail "no swift on PATH on this Linux host; use scripts/apple.sh core-test-docker (or the Mailbox word apple-core-test on the Mac)"
  fi
  sum "Swift: $($swift --version 2>/dev/null | head -n 1)"
  log "\$ (cd $CORE_DIR && $swift test -j 4 --scratch-path $BUILD_DIR/core-$(uname -s) $(core_args))"
  # core_args unquoted on purpose: two words, no spaces inside them.
  ( cd "$CORE_DIR" && FUTBOL_SHARED_DIR="${FUTBOL_SHARED_DIR:-$PROJECT_ROOT/shared}" \
      tmo "$TEST_TIMEOUT" $swift test -j 4 --scratch-path "$BUILD_DIR/core-$(uname -s)" $(core_args) ) >>"$LOG" 2>&1 || rc=$?
  core_result "$rc"
}
# core_result <rc>: summary from the swift test log (XCTest and Swift Testing lines).
core_result() {
  local counts
  # One XCTest total per test bundle ("All tests", or "Selected tests" under --skip/--filter),
  # and the Swift Testing total when it printed one (not under --skip/--filter). `|| true`: a
  # grep with no match must not end the script under set -e and pipefail.
  counts="$( { awk '/^Test Suite .(All|Selected) tests. (passed|failed)/ { getline; print }' "$LOG" || true
               grep -E 'Test run with [0-9]+ tests?' "$LOG" | tail -n 1 || true; } | sed 's/^[[:space:]]*//' | tr '\n' ';' | sed 's/;$//; s/;/; /g')"
  grep -E 'error:|failed \(' "$LOG" | head -n 8 | tee -a "$SUM" || true
  [[ "$1" -eq 0 ]] || fail "swift test exit $1${counts:+; $counts}"
  pass "FutbolCore swift test${counts:+: $counts}"
}
cmd_core_test_docker() {
  local root uid gid rc=0
  command -v docker >/dev/null 2>&1 || fail "docker not found on PATH"
  # Bind mounts need the real path (/home is a symlink on the Build_Host).
  root="$(realpath "$PROJECT_ROOT" 2>/dev/null || readlink -f "$PROJECT_ROOT")"
  uid="$(id -u)"; gid="$(id -g)"
  if ! docker image inspect "$SWIFT_IMAGE" >/dev/null 2>&1; then
    run_t 1200 docker pull "$SWIFT_IMAGE" || fail "docker pull $SWIFT_IMAGE failed"
  fi
  sum "Image: $SWIFT_IMAGE ($(docker image inspect --format '{{index .RepoDigests 0}}' "$SWIFT_IMAGE" 2>/dev/null | sed 's/.*@//'))"
  mkdir -p "$BUILD_DIR"
  local name="futbol-core-test-$$"
  log "\$ docker run --rm --name $name --user $uid:$gid -v $root:/src -w /src/apple/FutbolCore $SWIFT_IMAGE swift test --scratch-path /src/apple/build/core-linux $(core_args)"
  tmo "$TEST_TIMEOUT" docker run --rm --init --name "$name" --user "$uid:$gid" -e HOME=/tmp \
      -e FUTBOL_SHARED_DIR=/src/shared -v "$root:/src" -w /src/apple/FutbolCore \
      "$SWIFT_IMAGE" sh -c 'swift --version 2>&1 | head -n 1; exec swift test --scratch-path /src/apple/build/core-linux "$@"' sh $(core_args) \
      >>"$LOG" 2>&1 || rc=$?
  if [[ $rc -ne 0 ]]; then docker rm -f "$name" >/dev/null 2>&1 || true; fi
  sum "Swift: $(grep -m 1 -E '^Swift version' "$LOG" || echo unknown)"
  core_result "$rc"
}
cmd_gen() {
  require_xcode
  do_gen
  pass "xcodegen generate"
}
cmd_watch_build() {
  require_xcode
  do_gen
  pick_watch
  build_for_testing FutbolWatch "$WATCH"
  pass "FutbolWatch built for the watch simulator"
}
cmd_watch_test() {
  local bad=""
  watch_prepare
  watch_route_start health-auth-setup
  run_setup_test || bad="$bad health-auth-setup"
  watch_route_start watch-unit
  xc_test watch-unit FutbolWatch "$WATCH" -only-testing:FutbolWatchTests || bad="$bad watch-unit"
  [[ -z "$bad" ]] || fail "failed:$bad"
  pass "watch XCTest suites"
}
cmd_watch_ui_test() {
  local bad="" skip=""
  watch_prepare
  watch_route_start health-auth-setup
  run_setup_test || bad="$bad health-auth-setup"
  have_setup_test && skip="-skip-testing:$SETUP_ID"
  # The paired E2E steps need the phone and the wcd shim: they run only in sync-e2e (task 9.4).
  skip="$skip -skip-testing:FutbolWatchUITests/SyncE2EUITests"
  skip="$skip -skip-testing:FutbolWatchUITests/D3cE2EUITests"   # task 9.33, as above
  watch_route_start watch-ui
  xc_test watch-ui FutbolWatch "$WATCH" -only-testing:FutbolWatchUITests $skip || bad="$bad watch-ui"
  [[ -z "$bad" ]] || fail "failed:$bad"
  pass "watch XCUITest suites"
}
cmd_ios_test() {
  local bad="" sel="" units="" uis="" line
  # apple/ios-test.select (untracked, written by the Build_Host): absent or blank = the full run.
  if ! sel="$(apple_select "$APPLE_DIR/ios-test.select" unit ui)"; then
    fail "apple/ios-test.select has a bad line '$sel'; use unit:<id> or ui:<id>"
  fi
  if [[ -z "$sel" ]]; then
    sum "selection: absent (apple/ios-test.select), full run"
  else
    while IFS= read -r line; do
      [[ -n "$line" ]] || continue
      case "$line" in
        unit:*) units="$units -only-testing:${line#unit:}" ;;
        ui:*) uis="$uis -only-testing:${line#ui:}" ;;
      esac
    done <<SELECTION
$sel
SELECTION
    sum "selection: $(printf '%s\n' "$sel" | wc -l | tr -d ' ') step(s) (apple/ios-test.select)"
  fi
  require_xcode
  do_gen
  pick_watch
  pick_phone
  device_policy "$PHONE"
  require_sim_gui "$PHONE"
  boot "$PHONE"
  build_for_testing FutbolPhone "$PHONE"
  if [[ -z "$sel" ]]; then units=" -only-testing:FutbolPhoneTests"; uis=" -only-testing:FutbolPhoneUITests"; fi
  # The paired E2E steps need the watch and the wcd shim: they run only in sync-e2e (task 9.4).
  if [[ -n "$uis" ]]; then uis="$uis -skip-testing:FutbolPhoneUITests/SyncE2EUITests"; fi
  if [[ -n "$uis" ]]; then uis="$uis -skip-testing:FutbolPhoneUITests/D3cE2EUITests"; fi   # task 9.33
  # shellcheck disable=SC2086
  if [[ -n "$units" ]]; then xc_test phone-unit FutbolPhone "$PHONE" $units || bad="$bad phone-unit"; fi
  # shellcheck disable=SC2086
  if [[ -n "$uis" ]]; then xc_test phone-ui FutbolPhone "$PHONE" $uis || bad="$bad phone-ui"; fi
  [[ -z "$bad" ]] || fail "failed:$bad"
  pass "iOS XCTest and XCUITest suites"
}

# --- wcd shim (sync-e2e) ---------------------------------------------------------------
# In a simulator, IDS hands an incoming transferUserInfo / transferFile to wcd
# as a message wcd does not implement, so queued transfers vanish (S7). The
# simulator-only shim adds the method. It is compiled here, set with launchctl
# setenv DYLD_INSERT_LIBRARIES in both simulators for this run only, and the
# EXIT trap removes it and restarts wcd. It is never linked into an app target.
SHIM_DIR="$BUILD_DIR/wcd-shim"
SHIM_SET=""
shim_src() {
  local f
  if [[ -n "${WCD_SHIM_SRC:-}" ]]; then echo "$WCD_SHIM_SRC"; return; fi
  for f in "$APPLE_DIR"/tools/wcd-shim/*.m; do [[ -f "$f" ]] && { echo "$f"; return; }; done
  f="$PROJECT_ROOT/spikes/s7-watchconnectivity/SimFix/s7wcdfix.m"   # until task 0.9 moves it
  [[ -f "$f" ]] && echo "$f"
  return 0
}
# launchctl in a simulator can take more than 8 s on a just-booted phone (R3a
# 20261214-044636-975153a8: "launchctl list" stopped after 8 s, and under set -e and
# pipefail that 143 ended the whole run). Calls get SPAWN_T seconds and never fail.
SPAWN_T="${SPAWN_T:-30}"
wcd_line() { tmo "$SPAWN_T" xcrun simctl spawn "$1" launchctl list 2>/dev/null | awk '$3 == "com.apple.wcd"' | head -n 1 || true; }
shim_of() { tmo "$SPAWN_T" xcrun simctl spawn "$1" launchctl getenv DYLD_INSERT_LIBRARIES 2>/dev/null | head -n 1 || true; }
wcd_restart() {   # stop wcd (launchd starts it again on demand), then start it
  local pid
  pid="$(wcd_line "$1" | awk '{ print $1 }')"
  tmo "$SPAWN_T" xcrun simctl spawn "$1" launchctl stop com.apple.wcd >>"$LOG" 2>&1 || true
  if [[ "$pid" =~ ^[0-9]+$ ]]; then kill "$pid" >/dev/null 2>&1 || true; fi   # wcd runs as a host process
  sleep 1
  tmo "$SPAWN_T" xcrun simctl spawn "$1" launchctl start com.apple.wcd >>"$LOG" 2>&1 || true
  log "wcd restart on $1 (old pid ${pid:-none}); now: $(wcd_line "$1")"
}
shim_cleanup_dev() {
  tmo "$SPAWN_T" xcrun simctl spawn "$1" launchctl unsetenv DYLD_INSERT_LIBRARIES >>"$LOG" 2>&1 || true
  wcd_restart "$1"
  log "cleanup $1: DYLD_INSERT_LIBRARIES now '$(shim_of "$1")'"
}
shim_cleanup() {   # idempotent, both devices in parallel, at most ~200 s
  local d pids=""
  [[ -n "$SHIM_SET" ]] || return 0
  log "cleanup: removing the wcd shim from$SHIM_SET"
  for d in $SHIM_SET; do tmo 200 shim_cleanup_dev "$d" & pids="$pids $!"; done
  SHIM_SET=""
  for d in $pids; do wait "$d" 2>/dev/null || true; done
  sum "wcd shim: removed, wcd restarted"
}
shim_load() {   # shim_load <phone> <watch>
  local src arch sdk tgt d v
  CLEANUP="$CLEANUP shim_cleanup"
  # A leftover variable from an earlier, interrupted run is removed at exit too.
  for d in "$1" "$2"; do
    v="$(shim_of "$d")"
    if [[ -n "$v" ]]; then SHIM_SET="$SHIM_SET $d"; sum "wcd shim: leftover on $d ($v)"; fi
  done
  src="$(shim_src)"
  [[ -n "$src" && -f "$src" ]] || fail "wcd shim source not found (apple/tools/wcd-shim/*.m; set WCD_SHIM_SRC)"
  mkdir -p "$SHIM_DIR"
  arch="$(uname -m)"
  for sdk in iphonesimulator watchsimulator; do
    tgt="$arch-apple-ios17.0-simulator"; [[ $sdk == watchsimulator ]] && tgt="$arch-apple-watchos10.0-simulator"
    run_t 120 xcrun -sdk "$sdk" clang -dynamiclib -fobjc-arc -target "$tgt" -framework Foundation \
      -o "$SHIM_DIR/wcd-shim-$sdk.dylib" "$src" || fail "wcd shim build failed for $sdk"
    run_t 30 codesign -f -s - "$SHIM_DIR/wcd-shim-$sdk.dylib" || true
  done
  for d in "$1" "$2"; do
    sdk=iphonesimulator; [[ "$d" == "$2" ]] && sdk=watchsimulator
    case " $SHIM_SET " in *" $d "*) ;; *) SHIM_SET="$SHIM_SET $d" ;; esac
    run_t "$SPAWN_T" xcrun simctl spawn "$d" launchctl setenv DYLD_INSERT_LIBRARIES "$SHIM_DIR/wcd-shim-$sdk.dylib" || true
    wcd_restart "$d"
    [[ "$(shim_of "$d")" == "$SHIM_DIR/wcd-shim-$sdk.dylib" ]] || fail "wcd shim not set on $d (launchctl getenv mismatch)"
  done
  sum "wcd shim: loaded in both simulators ($(basename "$src"))"
  sleep 5
}
# A bgwatch:<id> step (task 9.33, live view) starts the watch test in the background; the next
# step runs alongside it and the background step is waited for after that step (or at the end).
# The background xcodebuild uses its own copy of Build/Products (APFS clone where possible), so
# the two test-without-building runs share no DerivedData. One background step at a time.
BG_PID=""
BG_STEP=""
e2e_bg_start() {   # e2e_bg_start <name> <only-testing id>
  local bgd="$DERIVED-bg"
  e2e_bg_wait || true
  rm -rf "$bgd"; mkdir -p "$bgd/Build"
  cp -Rc "$DERIVED/Build/Products" "$bgd/Build/" 2>>"$LOG" || cp -R "$DERIVED/Build/Products" "$bgd/Build/"
  ( trap - EXIT; DERIVED="$bgd" TEST_TIMEOUT="$E2E_STEP_TIMEOUT" xc_test "$1" FutbolWatch "$WATCH" -only-testing:"$2" ) &
  BG_PID=$!
  BG_STEP="$1($2)"
  sum "$1: started in the background: $2"
  case " $CLEANUP " in *" e2e_bg_stop "*) ;; *) CLEANUP="$CLEANUP e2e_bg_stop" ;; esac
}
e2e_bg_wait() {   # waits for the background step; returns its status (0 when none)
  local rc=0
  [[ -n "$BG_PID" ]] || return 0
  wait "$BG_PID" || rc=$?
  BG_PID=""
  return "$rc"
}
e2e_bg_stop() {   # exit path: stop a background step still running
  [[ -n "$BG_PID" ]] || return 0
  pkill -TERM -P "$BG_PID" 2>/dev/null; kill -TERM "$BG_PID" 2>/dev/null
  BG_PID=""
  return 0
}
# e2e_live_stop <started epoch>: after the live pair (the step after a bgwatch: step, and the
# background step waited for), read the phone app's "Futbol.Live" lines (PhoneSync rx, LiveClient
# closed; OSLogger writes them at notice level, so they are persisted) from the phone simulator's
# log over the run window into $OUT/phone-live.log, and check that the watch stopped streaming
# within LIVE_STOP_S s of the last close (scripts/lib/apple-live.sh). One summary line.
e2e_live_stop() {
  local mins r
  mins=$(( ( $(date +%s) - $1 ) / 60 + 2 ))
  tmo 180 xcrun simctl spawn "$PHONE" log show --style default --info --last "${mins}m" \
    --predicate "subsystem == \"$PHONE_BUNDLE\" AND eventMessage BEGINSWITH \"Futbol.Live \"" \
    >"$OUT/phone-live.log" 2>>"$LOG" || log "log show on $PHONE ended with $? (lines so far are used)"
  log "phone-live.log: $(grep -c 'Futbol.Live' "$OUT/phone-live.log" 2>/dev/null || echo 0) Futbol.Live line(s) over ${mins} min"
  r="$(live_stop_eval "$OUT/phone-live.log")" && { sum "live stream stop: $r"; return 0; }
  sum "live stream stop: $r"
  return 1
}
# e2e_watch_live <started epoch>: after the live pair, read the watch app's "Futbol.Live" lines
# (LiveSender: lease received, sent seq, dropped seq with the reason; WCSessionAdapter:
# didReceiveMessage, reachability; notice level, so persisted) from the watch simulator's log over
# the run window into $OUT/watch-live.log (uploaded with the results), the same way as the phone
# log. One summary line with the counts; it does not fail the run (the phone step and the stream
# stop line are the checks).
e2e_watch_live() {
  local mins f lo ds dr se sn rc
  mins=$(( ( $(date +%s) - $1 ) / 60 + 2 ))
  f="$OUT/watch-live.log"
  tmo 180 xcrun simctl spawn "$WATCH" log show --style default --info --last "${mins}m" \
    --predicate "subsystem == \"$WATCH_BUNDLE\" AND eventMessage BEGINSWITH \"Futbol.Live \"" \
    >"$f" 2>>"$LOG" || log "log show on $WATCH ended with $? (lines so far are used)"
  cnt() { grep -c "$1" "$f" 2>/dev/null || true; }
  lo="$(cnt 'Futbol.Live lease open received')"
  rc="$(cnt 'Futbol.Live lease close received')"
  dr="$(cnt 'Futbol.Live didReceiveMessage')"
  sn="$(cnt 'Futbol.Live sent seq=')"
  ds="$(cnt 'Futbol.Live dropped seq=.*not reachable')"
  se="$(cnt 'Futbol.Live dropped seq=.*send error')"
  sum "watch live: lease open received ${lo:-0}, close ${rc:-0} (didReceiveMessage ${dr:-0}), sent ${sn:-0}, dropped $(( ${ds:-0} + ${se:-0} )) (not reachable ${ds:-0}, send error ${se:-0}); reachability changes $(cnt 'Futbol.Live reachability') (watch-live.log)"
  return 0
}
# ensure_booted <udid> <what>: before installing, the simulator is still Booted (run 1 of task
# 9.33, 20261214-232715-eeed2c60: the iPhone simulator and Device Hub were gone after the builds,
# though nothing in this script shuts a claimed simulator down before the EXIT trap). If not, say
# so in the summary, open the GUI again and boot it again.
ensure_booted() {
  local st
  st="$(dev_line "$1" | sed -nE 's/.*\(([A-Za-z]+)\)[[:space:]]*$/\1/p')"
  [[ "$st" == Booted ]] && return 0
  sum "$2 simulator was '${st:-unknown}' after the builds; booting it again (Device Hub: $(pgrep -x DeviceHub >/dev/null 2>&1 && echo running || echo 'not running'))"
  require_sim_gui "$1"
  boot "$1"
}
cmd_sync_e2e() {
  local papp wapp t bad="" n=0 sel="" line started left scheme dev live=""
  started="$(date +%s)"
  # apple/e2e.select (untracked, written by the Build_Host, deleted after the request). An absent,
  # empty or all-blank selection FAILS: only the word none keeps "install and launch only".
  if ! sel="$(apple_select "$APPLE_DIR/e2e.select" watch bgwatch phone none)"; then
    fail "apple/e2e.select has a bad line '$sel'; use watch:<id>, bgwatch:<id>, phone:<id> or the word none"
  fi
  [[ -n "$sel" ]] || fail "apple/e2e.select is absent or empty; write steps or the word none"
  if [[ "$sel" == none ]]; then
    sum "selection: none (apple/e2e.select)"
  else
    sum "selection: $(printf '%s\n' "$sel" | wc -l | tr -d ' ') step(s) (apple/e2e.select)"
  fi
  require_xcode
  do_gen
  pick_watch
  pick_phone
  device_policy "$PHONE" "$WATCH"
  require_sim_gui "$WATCH"
  boot "$PHONE"
  boot "$WATCH"
  # The FutbolPhone scheme builds both apps (the watch app is embedded).
  build_for_testing FutbolPhone "$PHONE"
  build_for_testing FutbolWatch "$WATCH"
  papp="$(find "$DERIVED/Build/Products" -maxdepth 2 -path '*-iphonesimulator/FutbolPhone.app' -type d | head -n 1)"
  wapp="$(find "$DERIVED/Build/Products" -maxdepth 2 -path '*-watchsimulator/FutbolWatch.app' -type d | head -n 1)"
  [[ -n "$papp" && -n "$wapp" ]] || fail "FutbolPhone.app or FutbolWatch.app not found under $DERIVED/Build/Products"
  ensure_booted "$PHONE" iPhone
  ensure_booted "$WATCH" Watch
  run xcrun simctl install "$PHONE" "$papp" || fail "install FutbolPhone failed"
  run xcrun simctl install "$WATCH" "$wapp" || fail "install FutbolWatch failed"
  for t in "$PHONE" "$WATCH"; do
    tmo 20 xcrun simctl terminate "$t" "$PHONE_BUNDLE" >>"$LOG" 2>&1 || true
    tmo 20 xcrun simctl terminate "$t" "$WATCH_BUNDLE" >>"$LOG" 2>&1 || true
  done
  shim_load "$PHONE" "$WATCH"
  # The simulator does not wake the phone app in the background (S7): launch
  # it before waiting for any delivery. A selection that starts with a watch step
  # (R3b) continues the eight-step order, where the phone step before ended with the
  # phone app closed: launching it here would ack the Match that the watch step
  # expects to stay pending (R3b 20261214-050832-ceefd98e).
  if [[ "$sel" == none || "${sel%%:*}" == phone ]]; then
    run xcrun simctl launch "$PHONE" "$PHONE_BUNDLE" || fail "launch FutbolPhone failed"
    sum "Phone app: launched"
  else
    sum "Phone app: left closed (the first step is a watch step)"
  fi
  if [[ "$sel" == none ]]; then
    pass "selection none: apps installed, wcd shim loaded, phone app launched"
  fi
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    n=$((n + 1))
    t="${line#*:}"
    scheme=FutbolWatch; dev="$WATCH"
    if [[ "${line%%:*}" == phone ]]; then scheme=FutbolPhone; dev="$PHONE"; fi
    left=$(( E2E_BUDGET - ( $(date +%s) - started ) ))
    if (( left < E2E_STEP_TIMEOUT )); then
      sum "e2e-$n: not run: budget (${left}s left of ${E2E_BUDGET}s, step needs ${E2E_STEP_TIMEOUT}s): $line"
      bad="$bad e2e-$n(budget)"
      continue
    fi
    if [[ "${line%%:*}" == bgwatch ]]; then
      e2e_bg_start "e2e-$n" "$t"
      live=1
      continue
    fi
    TEST_TIMEOUT="$E2E_STEP_TIMEOUT" xc_test "e2e-$n" "$scheme" "$dev" -only-testing:"$t" || bad="$bad e2e-$n($t)"
    e2e_bg_wait || bad="$bad $BG_STEP"
    if [[ -n "$live" ]]; then
      live=""
      e2e_watch_live "$started"
      e2e_live_stop "$started" || bad="$bad live-stream-stop"
    fi
  done <<SELECTION
$sel
SELECTION
  e2e_bg_wait || bad="$bad $BG_STEP"
  [[ -z "$bad" ]] || fail "failed:$bad"
  pass "$n end-to-end step(s)"
}
cmd_lock() {
  local proc
  require_xcode
  pick_watch
  require_sim_gui "$WATCH"
  proc="$(pgrep -x DeviceHub >/dev/null 2>&1 && echo DeviceHub || echo Simulator)"
  # Only Device Hub's own "Controls" menu: the macOS Apple menu's "Lock Screen"
  # would lock the Mac itself (S6).
  if ! tmo 15 osascript >>"$LOG" 2>&1 <<EOF
tell application "System Events" to tell process "$proc"
  set frontmost to true
  click menu item "Lock" of menu 1 of menu bar item "Controls" of menu bar 1
end tell
EOF
  then
    needs_user "allow Accessibility for the terminal (System Settings > Privacy & Security > Accessibility), or choose Controls > Lock in $proc by hand"
  fi
  pass "$proc Controls > Lock (Always On)"
}

sum "# scripts/apple.sh $CMD $(date '+%Y-%m-%d %H:%M:%S %z')"
case "$CMD" in
  core-test-docker) cmd_core_test_docker ;;
  core-test)        cmd_core_test ;;
  cross-core-test-docker) cmd_core_test_docker ;;
  cross-core-test)  cmd_core_test ;;
  gen)              cmd_gen ;;
  watch-build)      cmd_watch_build ;;
  watch-test)       cmd_watch_test ;;
  watch-ui-test)    cmd_watch_ui_test ;;
  ios-test)         cmd_ios_test ;;
  sync-e2e)         cmd_sync_e2e ;;
  lock)             cmd_lock ;;
  *) usage >&2; fail "unknown command: $CMD" ;;
esac
