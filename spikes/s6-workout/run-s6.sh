#!/usr/bin/env bash
# Spike S6 (watchOS workout), run on the Mac. Builds the throwaway S6Workout
# app and its UI tests for the pinned watch simulator, then:
#   1. DoubleTapProbeTest: is the zero-opacity Primary button in the tree?
#   2. HealthAuthSetupTest run 1: accepts the HealthKit sheet for the new
#      bundle id (or finds it already granted); run 2: the grant persists.
#   3. Plays pitch-loop.gpx with `simctl location start`, launches the app with
#      -S6Scenario workout (.soccer session: prepare, 15 s, start, 75 s running,
#      pause, 150 s paused) and moves it away from the foreground (Always On
#      through a Device Hub menu item if one exists and can be clicked, else by
#      launching another watch app) during the running and paused parts.
#   4. Kills the app, relaunches it with -S6Scenario recover:
#      recoverActiveWorkoutSession, end, finishWorkout, finishRoute, query.
# The app writes `S6 RESULT key=value` lines (stderr and Documents/s6.log in
# its data container); they go into summary.txt with the verdicts below.
# No heart rate values or coordinates are written anywhere.
#
# Never erases the simulator. If the HealthKit sheet cannot be accepted by the
# UI test, ends with "needs-user: ..." (exit 3).
#
# Usage: ./run-s6.sh   (same simulator pick as run-s1.sh: S6_SIM_UDID or
#        SIM_UDID, else S6_SIM_NAME, default "Apple Watch Series 12 (42mm)",
#        on the newest watchOS runtime, else its first device)
# Under the Mac watcher (Mailbox word spike-s6) FUTBOL_RESULT_DIR is set and
# everything goes there; by hand it goes to ~/futbol-sim/s6/.
# Exit status: 0 pass, 1 fail, 3 needs-user. Must stay compatible with /bin/bash 3.2.
set -euo pipefail
cd "$(dirname "$0")"
HERE="$(pwd)"
if [[ -n "${FUTBOL_RESULT_DIR:-}" ]]; then
  OUT="$FUTBOL_RESULT_DIR"
else
  OUT="$HOME/futbol-sim/s6/$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT"
LOG="$OUT/s6.log"
SUM="$OUT/summary.txt"
# Fresh bundle id (run 20261201-231045 found the old one ...s6workout already
# granted by hand, so the setup test never saw the sheet). A new id gets a
# notDetermined HealthKit state without erasing the simulator.
BUNDLE_ID="io.github.rrivaden.spike.s6workout2"
: >"$SUM"
log() { echo "$*" >>"$LOG"; }
sum() { echo "$*" | tee -a "$SUM"; }
run() { log "\$ $*"; "$@" >>"$LOG" 2>&1; }
fail() { sum "RESULT: FAIL ($*)"; sum "Full log: $LOG"; exit 1; }
needs_user() { sum "Full log: $LOG"; sum "needs-user: $*"; exit 3; }
# with_timeout <sec> <cmd...>: macOS has no timeout(1).
with_timeout() { local t="$1"; shift; perl -e 'alarm shift; exec @ARGV' "$t" "$@"; }
sum "# Spike S6 $(date '+%Y-%m-%d %H:%M:%S %z')"
# --- toolchain (as run-s1.sh) -------------------------------------------------
if ! xcodebuild -version >/dev/null 2>&1; then
  XCODE_APP=""
  for cand in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
    if [[ -x "$cand/Contents/Developer/usr/bin/xcodebuild" ]]; then XCODE_APP="$cand"; break; fi
  done
  [[ -n "$XCODE_APP" ]] || needs_user "install Xcode from the App Store and open it once"
  export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
fi
sum "Xcode: $(xcodebuild -version | tr '\n' ' ')"
command -v xcodegen >/dev/null 2>&1 || needs_user "install XcodeGen on the Mac (brew install xcodegen)"
# --- simulator (same rule as run-s1.sh, see docs/testing.md "Pinned watch simulator")
S6_SIM_NAME="${S6_SIM_NAME:-Apple Watch Series 12 (42mm)}"
UDID_RE='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'
UDID="${S6_SIM_UDID:-${SIM_UDID:-}}"
SIM_PICK="env"
if [[ -z "$UDID" ]]; then
  WATCH_DEVS="$(xcrun simctl list devices available | awk '
    /^-- watchOS / { buf = ""; insec = 1; next }
    /^-- /         { if (insec) keep = buf; insec = 0; next }
    insec          { buf = buf $0 "\n" }
    END            { if (insec) keep = buf; printf "%s", keep }')"
  UDID="$(printf '%s\n' "$WATCH_DEVS" | awk -v n="$S6_SIM_NAME (" '
    { sub(/^[ \t]+/, "") }
    index($0, n) == 1 && substr($0, length(n) + 1) ~ /^[0-9A-F]+-[0-9A-F]+-/ { print; exit }' \
    | sed -nE "s/.*\\(($UDID_RE)\\).*/\\1/p" | head -n 1)"
  SIM_PICK="name \"$S6_SIM_NAME\""
  if [[ -z "$UDID" ]]; then
    UDID="$(printf '%s\n' "$WATCH_DEVS" | sed -nE "s/.*\\(($UDID_RE)\\).*/\\1/p" | head -n 1)"
    SIM_PICK="first device (no \"$S6_SIM_NAME\" on the newest watchOS runtime)"
  fi
fi
[[ -n "$UDID" ]] || needs_user "add an Apple Watch simulator (Xcode > Window > Devices and Simulators)"
SIM_LINE="$(xcrun simctl list devices | grep -F "$UDID" | head -n 1 | sed 's/^ *//')"
SIM_OS="$(xcrun simctl list devices | awk -v u="$UDID" '/^-- /{s=$0} index($0,u){print s; exit}' | sed 's/^-- //; s/ --$//')"
sum "Watch simulator: $SIM_LINE on $SIM_OS (picked by $SIM_PICK)"
# --- generate and build ---------------------------------------------------------
run xcodegen generate || fail "xcodegen generate failed"
rm -rf build
BUILD_LOG="$OUT/build.log"
if ! xcodebuild build-for-testing -project S6Workout.xcodeproj -scheme S6Workout \
      -sdk watchsimulator -destination "id=$UDID" -derivedDataPath build >"$BUILD_LOG" 2>&1; then
  grep -E 'error:' "$BUILD_LOG" | sort -u | head -n 25 | tee -a "$SUM" || true
  fail "xcodebuild build-for-testing failed (build.log)"
fi
APP="$(find build/Build/Products -maxdepth 2 -name 'S6Workout.app' -type d | head -n 1)"
[[ -n "$APP" ]] || fail "S6Workout.app not found under build/Build/Products"
sum "Build: ok (app and UI tests, no DEVELOPMENT_TEAM)"
# --- boot and simulator GUI (as run-s1.sh) ----------------------------------------
xcrun simctl boot "$UDID" >>"$LOG" 2>&1 || true
run xcrun simctl bootstatus "$UDID" -b || fail "simulator did not boot"
sim_gui_running() { pgrep -x DeviceHub >/dev/null 2>&1 || pgrep -x Simulator >/dev/null 2>&1; }
if ! sim_gui_running; then
  dev="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
  open -b com.apple.iphonesimulator --args -CurrentDeviceUDID "$UDID" >>"$LOG" 2>&1 \
    || { [[ -d "$dev/../Applications/DeviceHub.app" ]] && open "$dev/../Applications/DeviceHub.app" >>"$LOG" 2>&1; } || true
  i=0
  while ! sim_gui_running && (( i < 15 )); do sleep 1; i=$((i + 1)); done
fi
sim_gui_running || needs_user "open the Simulator app (Xcode > Device Hub) so the watch screen is visible"
GUI_PROC="$(pgrep -x DeviceHub >/dev/null 2>&1 && echo DeviceHub || echo Simulator)"
sum "Simulator GUI: running ($GUI_PROC)"
run xcrun simctl install "$UDID" "$APP" || fail "simctl install failed"
# --- UI tests ------------------------------------------------------------------------
RESULTS="$HERE/build/results"
mkdir -p "$RESULTS"
# ui_test <name> <TestClass>: runs one UI test class, log in $OUT/<name>.log,
# copies its S6 RESULT lines into the summary, exports screenshots best effort.
ui_test() {
  local name="$1" cls="$2" rc=0 i=0 f
  rm -rf "$RESULTS/$name.xcresult" "$RESULTS/$name-att"
  with_timeout 300 xcodebuild test-without-building -project S6Workout.xcodeproj -scheme S6Workout \
    -destination "id=$UDID" -derivedDataPath build -only-testing:"S6WorkoutUITests/$cls" \
    -resultBundlePath "$RESULTS/$name.xcresult" >"$OUT/$name.log" 2>&1 || rc=$?
  grep -oE 'S6 RESULT .*' "$OUT/$name.log" | sort -u | sed "s/^/  [$name] /" | tee -a "$SUM" || true
  if xcrun xcresulttool export attachments --path "$RESULTS/$name.xcresult" \
       --output-path "$RESULTS/$name-att" >>"$LOG" 2>&1; then
    for f in "$RESULTS/$name-att"/*.png "$RESULTS/$name-att"/*.jpeg "$RESULTS/$name-att"/*.jpg; do
      [[ -f "$f" ]] || continue
      i=$((i + 1)); cp "$f" "$OUT/$name-$i.${f##*.}"
    done
    # XCTest's own failure hierarchies ("App UI hierarchy for ...") are .txt.
    local j=0
    for f in "$RESULTS/$name-att"/*.txt; do
      [[ -f "$f" ]] || continue
      j=$((j + 1)); cp "$f" "$OUT/$name-hierarchy-$j.txt"
    done
    cp "$RESULTS/$name-att/manifest.json" "$OUT/$name-attachments.json" 2>/dev/null || true
  fi
  # The test's own tree dumps and tap notes.
  sed -n '/^S6 TREE /,/^S6 TREE END/p' "$OUT/$name.log" >"$OUT/$name-trees.txt" 2>/dev/null || true
  grep -E '^S6 NOTE (tapped|confirm)' "$OUT/$name.log" | sed "s/^/  [$name] /" | tee -a "$SUM" || true
  log "ui_test $name ($cls): exit $rc, $i screenshots"
  return "$rc"
}
sum "UI test DoubleTapProbeTest:"
ui_test probe DoubleTapProbeTest || sum "  probe test exit non-zero (probe.log)"
sum "UI test HealthAuthSetupTest run 1:"
AUTH1=pass
ui_test auth1 HealthAuthSetupTest || AUTH1=fail
sum "  run 1: $AUTH1"
if [[ "$AUTH1" != pass ]]; then
  grep -E 'error:|failed|XCTAssert' "$OUT/auth1.log" | head -n 8 | sed 's/^/  /' | tee -a "$SUM" || true
  xcrun simctl io "$UDID" screenshot "$OUT/auth1-after.png" >>"$LOG" 2>&1 || true
  if grep -qE 'S6 RESULT auth_ui=not_accepted status=(sharingDenied|partial)' "$OUT/auth1.log"; then
    fail "HealthKit answered without all types for $BUNDLE_ID (sharingDenied/partial); only an erase resets it. Do not erase the pinned simulator; ask before doing so"
  fi
  needs_user "the UI test could not accept the HealthKit sheet. On the Mac, in Device Hub, open S6Workout on the Apple Watch Series 12 (42mm) simulator (it may still show the Health Access sheet; if not, launch S6Workout and tap Request). Tap Review, turn on every category (Turn On All, including Workouts), then Allow. NEVER tap the X or Don't Allow (that gives sharingDenied, which only an erase undoes). Then send spike-s6 again"
fi
sum "UI test HealthAuthSetupTest run 2 (persistence, no erase):"
AUTH2=pass
ui_test auth2 HealthAuthSetupTest || AUTH2=fail
sum "  run 2: $AUTH2"
# --- discovery: Device Hub menus (Always On, Double Tap) ---------------------------------
MENU_FILE="$OUT/devicehub-menus.txt"
# The ASCII-only list of "<menu> > <item>" lines, or an error text.
with_timeout 25 osascript >"$MENU_FILE" 2>&1 <<EOF || true
tell application "System Events"
  if not (exists process "$GUI_PROC") then return "no process $GUI_PROC"
  tell process "$GUI_PROC"
    set out to ""
    repeat with m in menu bar items of menu bar 1
      set mn to name of m as text
      try
        repeat with mi in menu items of menu 1 of m
          set out to out & mn & " > " & (name of mi as text) & linefeed
        end repeat
      end try
    end repeat
    return out
  end tell
end tell
EOF
MENU_LINES="$(grep -c ' > ' "$MENU_FILE" 2>/dev/null || true)"
sum "Device Hub menus: ${MENU_LINES:-0} items listed ($(head -c 160 "$MENU_FILE" | tr '\n' ' ' | grep -iE 'not allowed|assistive|error|-17' >/dev/null && echo 'osascript blocked: no Accessibility permission' || echo 'see devicehub-menus.txt'))"
# Never the macOS "Apple" menu: its "Lock Screen" locks the Mac itself
# (run 20261201-231045 picked it). Only Device Hub's own device menus.
pick_menu() { grep -iE "$1" "$MENU_FILE" 2>/dev/null | grep -E '^(Controls|Device|Features|Hardware) > ' | grep -viE 'unlock' | head -n 1 || true; }
AOD_ITEM="$(pick_menu '> (always on|toggle always on)')"
[[ -n "$AOD_ITEM" ]] || AOD_ITEM="$(pick_menu '^Controls > Lock$')"
DTAP_ITEM="$(pick_menu 'double tap|double-tap|hand gesture|pinch')"
sum "  Always On / Lock item: ${AOD_ITEM:-none}"
sum "  Double Tap item: ${DTAP_ITEM:-none}"
click_menu() {   # click_menu "<menu> > <item>"
  local top="${1%% > *}" item="${1#* > }"
  with_timeout 15 osascript >>"$LOG" 2>&1 <<EOF
tell application "System Events" to tell process "$GUI_PROC"
  set frontmost to true
  click menu item "$item" of menu 1 of menu bar item "$top" of menu bar 1
end tell
EOF
}
run xcrun simctl help ui || true
# Another watch app to launch when no Always On menu item works.
APPS="$(xcrun simctl listapps "$UDID" 2>/dev/null || true)"
OTHER_APP=""
for cand in com.apple.NanoWorldClock com.apple.NanoStopwatch com.apple.NanoAlarm com.apple.NanoCompass com.apple.NanoSettings; do
  if printf '%s' "$APPS" | grep -qF "\"$cand\""; then OTHER_APP="$cand"; break; fi
done
sum "  Fallback app for backgrounding: ${OTHER_APP:-none}"
AWAY_METHOD=""
go_away() {
  if [[ -n "$AOD_ITEM" ]] && click_menu "$AOD_ITEM"; then AWAY_METHOD="menu:$AOD_ITEM"; return 0; fi
  if [[ -n "$OTHER_APP" ]] && run xcrun simctl launch "$UDID" "$OTHER_APP"; then AWAY_METHOD="launched $OTHER_APP"; return 0; fi
  AWAY_METHOD="none"; return 1
}
come_back() { [[ "$AWAY_METHOD" == menu:* ]] && click_menu "$AOD_ITEM" || true; }
# --- workout scenario --------------------------------------------------------------------
DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" data 2>>"$LOG" || true)"
[[ -n "$DATA" && -d "$DATA" ]] || fail "no data container for $BUNDLE_ID"
APPLOG="$DATA/Documents/s6.log"
rm -f "$APPLOG"
wait_for() {   # wait_for <regex> <timeout s>
  local i=0
  while (( i < $2 )); do
    grep -qE "$1" "$APPLOG" 2>/dev/null && return 0
    sleep 2; i=$((i + 2))
  done
  return 1
}
run xcrun simctl privacy "$UDID" grant location "$BUNDLE_ID" || log "privacy grant location failed"
run xcrun simctl privacy "$UDID" grant location-always "$BUNDLE_ID" || log "privacy grant location-always failed"
WAYPOINTS="$(sed -nE 's/.*lat="([-0-9.]+)" lon="([-0-9.]+)".*/\1,\2/p' pitch-loop.gpx | tr '\n' ' ')"
[[ -n "$WAYPOINTS" ]] || fail "no waypoints in pitch-loop.gpx"
# shellcheck disable=SC2086  # waypoints are lat,lon words; repeat the loop 4 times
if run xcrun simctl location "$UDID" start --speed=3 $WAYPOINTS $WAYPOINTS $WAYPOINTS $WAYPOINTS; then
  sum "GPX: pitch-loop.gpx playing ($(echo "$WAYPOINTS" | wc -w | tr -d ' ') waypoints x4, 3 m/s, simctl location start)"
else
  sum "GPX: simctl location start failed (see s6.log)"
fi
RUN_ID="s6-$(date +%s)"
xcrun simctl terminate "$UDID" "$BUNDLE_ID" >>"$LOG" 2>&1 || true
run xcrun simctl launch --stderr="$OUT/app-stderr-1.txt" "$UDID" "$BUNDLE_ID" \
  -S6Scenario workout -S6RunId "$RUN_ID" || fail "simctl launch (workout) failed"
sum "Workout scenario launched (run id $RUN_ID)"
if ! wait_for '^S6 PHASE (running|abort)' 90; then
  cp "$APPLOG" "$OUT/s6-app.log" 2>/dev/null || true
  fail "workout never reached running (s6-app.log)"
fi
grep -q '^S6 PHASE abort' "$APPLOG" && { cp "$APPLOG" "$OUT/s6-app.log"; fail "workout aborted: $(grep '^S6 PHASE abort' "$APPLOG" | head -n 1)"; }
sleep 6
xcrun simctl io "$UDID" screenshot "$OUT/s6-running.png" >>"$LOG" 2>&1 || true
DTAP_RESULT="no menu item"
if [[ -n "$DTAP_ITEM" ]]; then
  if click_menu "$DTAP_ITEM"; then
    sleep 3
    grep -q 'double_tap_fired=yes' "$APPLOG" && DTAP_RESULT="fired" || DTAP_RESULT="menu clicked, button not fired"
  else
    DTAP_RESULT="menu click failed"
  fi
fi
sum "Double Tap via Device Hub: $DTAP_RESULT"
sleep 10
go_away || true
sum "Away while running: $AWAY_METHOD"
sleep 3
xcrun simctl io "$UDID" screenshot "$OUT/s6-away-running.png" >>"$LOG" 2>&1 || true
wait_for '^S6 PHASE paused' 120 || sum "  no paused phase within 120 s"
# For the menu method stay in Always On through the paused part as well.
sleep 5
xcrun simctl io "$UDID" screenshot "$OUT/s6-away-paused.png" >>"$LOG" 2>&1 || true
wait_for '^S6 PHASE ready_to_kill' 240 || sum "  no report within 240 s after pause"
come_back
# --- kill and recover ------------------------------------------------------------------
run xcrun simctl terminate "$UDID" "$BUNDLE_ID" || log "terminate failed"
sum "Killed app (simctl terminate)"
sleep 15
RELAUNCHED=no
xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -qF "$BUNDLE_ID" && RELAUNCHED=yes
sum "System relaunched the app within 15 s: $RELAUNCHED"
if [[ "$RELAUNCHED" == yes ]] && wait_for '^S6 RESULT recover_source=' 10; then
  sum "  recovery started by the relaunched process"
else
  run xcrun simctl launch --stderr="$OUT/app-stderr-2.txt" "$UDID" "$BUNDLE_ID" \
    -S6Scenario recover -S6RunId "$RUN_ID" || sum "  simctl launch (recover) failed"
fi
wait_for '^S6 PHASE (done|recover_failed)' 150 || sum "  recovery did not finish within 150 s"
xcrun simctl io "$UDID" screenshot "$OUT/s6-done.png" >>"$LOG" 2>&1 || true
run xcrun simctl location "$UDID" clear || true
xcrun simctl terminate "$UDID" "$BUNDLE_ID" >>"$LOG" 2>&1 || true
cp "$APPLOG" "$OUT/s6-app.log" 2>/dev/null || true
# --- results --------------------------------------------------------------------------
sum "App results (S6 RESULT lines from s6-app.log):"
grep -E '^S6 (RESULT|PHASE|SESSION)' "$APPLOG" 2>/dev/null | sed 's/^/  /' | tee -a "$SUM" || true
val() { grep -E "^S6 RESULT $1=" "$APPLOG" 2>/dev/null | tail -n 1 | sed -E "s/^S6 RESULT $1=//" || true; }
num() { printf '%s' "$1" | sed -nE "s/.*$2=([0-9]+).*/\\1/p"; }
LUM_SEEN="$(grep -c 'luminance_reduced=1' "$APPLOG" 2>/dev/null || true)"
sum "Verdicts:"
sum "  away method: $AWAY_METHOD; luminance_reduced=1 seen: ${LUM_SEEN:-0} times (Always On reached only if > 0)"
# Per part (running / paused) from every S6 TICK line, not only the "away"
# buckets: run 20261201-231045 showed watchOS bringing the workout app back to
# the foreground after a few seconds, so the 1 Hz timer is judged over the
# whole part: ticks, largest gap, and how many ticks were away (not active or
# luminance reduced). Expected ticks: running 75, paused 150.
tick_part() {   # tick_part <0|1> -> "ticks=N max_gap_ms=N away=N lum=N"
  grep -E '^S6 TICK ' "$APPLOG" 2>/dev/null | awk -v p="paused=$1" '
    index($0, p) {
      n++; g = $0; sub(/.*gap_ms=/, "", g); if (g + 0 > m) m = g + 0
      if ($0 ~ /lum=1/) l++
      if ($0 ~ /lum=1/ || $0 !~ /state=active/) a++
    }
    END { printf "ticks=%d max_gap_ms=%d away=%d lum=%d", n, m, a, l }'
}
for part in 0 1; do
  v="$(tick_part "$part")"
  t="$(num "$v" ticks)"; g="$(num "$v" max_gap_ms)"; aw="$(num "$v" away)"
  want=$([[ "$part" == 0 ]] && echo 70 || echo 140)
  name=$([[ "$part" == 0 ]] && echo running || echo paused)
  if (( ${t:-0} >= want && ${g:-99999} < 3000 )); then
    sum "  timer $name: kept running, never suspended ($v)"
  else
    sum "  timer $name: GAPS or too few ticks ($v): app suspended or throttled"
  fi
  [[ "$part" == 1 ]] && { PT="$t"; PG="$g"; PA="$aw"; PV="$v"; }
done
if (( ${PT:-0} >= 140 && ${PG:-99999} < 3000 && ${PA:-0} >= 10 )); then
  sum "  S6 fallback: not needed (paused session: $PV; away from the foreground for ${PA} ticks without a gap)"
elif (( ${PT:-0} >= 140 && ${PG:-99999} < 3000 )); then
  sum "  S6 fallback: undecided (timer never stopped, but the app was away for only ${PA:-0} ticks: $PV)"
else
  sum "  S6 fallback: NEEDED (paused session did not keep the 1 Hz timer running: $PV)"
fi
QF="$(val query_workouts_found)"; QA="$(val query_activity_type)"
sum "  finishWorkout queryable: $([[ "${QF%% *}" =~ ^[1-9] && "$QA" == soccer ]] && echo yes || echo "no ($QF, $QA)")"
sum "  recoverActiveWorkoutSession: $(val recover_session) (source $(val recover_source))"
sum "  HealthKit grant: run 1 $AUTH1, run 2 $AUTH2 ($(grep -oE 'auth_ui=[a-z_]+' "$OUT/auth2.log" | tail -n 1))"
sum "  HR before startActivity: $(val hr_samples_before_start); basal energy collected: $(val basal_energy_collected)"
sum "  Haptics and Double Tap gesture: not verifiable on the simulator (play(.click) calls counted; Double Tap: $DTAP_RESULT)"
sum "Full log: $LOG"
if [[ "$AUTH1" == pass && "$AUTH2" == pass && "${QF%% *}" =~ ^[1-9] && "$QA" == soccer ]]; then
  sum "RESULT: pass (see verdicts; a NEEDED fallback is a finding, not a failure)"
  exit 0
fi
sum "RESULT: FAIL (see verdicts)"
exit 1
