#!/usr/bin/env bash
# Spike S7 (WatchConnectivity), run on the Mac. Builds the throwaway S7Phone
# iOS app with its embedded S7Watch app, uses the pinned watch simulator's
# existing pair (or pairs it with an iOS simulator if it has none), installs
# the phone app (waits 60 s for the system to install the watch app, else
# installs it directly) and runs:
#   A. Phone app launched first and activated; then the watch app, which sends
#      only once isCompanionAppInstalled is true (relaunched up to 3 times):
#      watch transferFile (512,000 bytes) + transferUserInfo wprobe -> phone
#      session(_:didReceive file:) checks size and SHA-256 inside the delegate
#      -> phone acks with transferUserInfo(["ack": id]), updateApplicationContext
#      and (if reachable) sendMessage -> watch logs each. Then the watch probes
#      sendMessage (the design's S7 fallback); the phone answers with a pong
#      and a transferUserInfo probe and an applicationContext; then the watch
#      sends the 512,000 bytes with sendMessageData (chunked if too large).
#   B. Phone app terminated: the watch sends a second file (no message probe);
#      does iOS wake the phone app in the background within 90 s? If not, the
#      phone app is launched and the delivery after launch is recorded.
# Both apps write `S7 RESULT key=value` lines (stderr and Documents/s7.log in
# their data containers); they go into summary.txt with the verdicts. The
# apps' data container file lists and the WatchConnectivity system logs of
# both simulators (`log show`) are saved as diagnostics.
# No HealthKit: the apps have no entitlements, so no permission sheet appears.
#
# Never erases a simulator. Ends with "needs-user: ..." (exit 3) when a
# manual step is due. Every external command is time-bounded (tmo), the waits
# share a budget (S7_BUDGET, default 780 s), the RESULT line is written before
# the exit cleanup, and the cleanup (shim removal, wcd restart) runs on every
# exit path in at most ~30 s.
#
# Usage: ./run-s7.sh   (watch pick as run-s1.sh: S7_SIM_UDID or SIM_UDID, else
#        S7_SIM_NAME, default "Apple Watch Series 12 (42mm)", on the newest
#        watchOS runtime, else its first device. Phone: the watch's existing
#        pair; only if it has none, S7_PHONE_UDID or the first iPhone of the
#        newest iOS runtime, paired with `simctl pair`.)
# Under the Mac watcher (Mailbox word spike-s7) FUTBOL_RESULT_DIR is set and
# everything goes there; by hand it goes to ~/futbol-sim/s7/.
# Exit status: 0 pass, 1 fail, 3 needs-user. Must stay compatible with /bin/bash 3.2.
set -euo pipefail
cd "$(dirname "$0")"
if [[ -n "${FUTBOL_RESULT_DIR:-}" ]]; then
  OUT="$FUTBOL_RESULT_DIR"
else
  OUT="$HOME/futbol-sim/s7/$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT"
LOG="$OUT/s7.log"
SUM="$OUT/summary.txt"
PHONE_BUNDLE="io.github.rrivaden.spike.s7sync"
WATCH_BUNDLE="io.github.rrivaden.spike.s7sync.watchkitapp"
: >"$SUM"
log() { echo "$*" >>"$LOG"; }
sum() { echo "$*" | tee -a "$SUM"; }
# tmo <seconds> <cmd...>: run cmd (a command or a function) with a time limit;
# macOS has no timeout(1). A watchdog subshell sends TERM (to cmd and its
# children), then KILL 3 s later. Returns cmd's status (143/137 when stopped).
# The watchdog's output goes to /dev/null so a $(tmo ...) never waits on it.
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
run_t() { local secs="$1"; shift; log "\$ $*"; tmo "$secs" "$@" >>"$LOG" 2>&1; }   # run_t <s> <cmd...>
run() { run_t 120 "$@"; }
# Total time budget: the waits below are cut to what is left of S7_BUDGET
# (default 780 s from start), keeping ~2 min for diagnostics, results and
# cleanup, so the run ends within ~15 min (the watcher's limit is longer).
S7_BUDGET="${S7_BUDGET:-780}"
DEADLINE=$(( SECONDS + S7_BUDGET ))
# Exit path (every exit, also fail/needs_user and INT/TERM): stop background
# jobs, then the bounded, idempotent simulator cleanup (fix_cleanup, defined
# with the fix below; at most ~60 s).
CLEANED=""
on_exit() {
  local rc=$? p
  trap - EXIT
  set +e
  if [[ -z "$CLEANED" ]]; then
    CLEANED=1
    for p in $(jobs -p); do pkill -TERM -P "$p" 2>/dev/null; kill -TERM "$p" 2>/dev/null; done
    if declare -F fix_cleanup >/dev/null; then fix_cleanup; fi
    log "cleanup done at $SECONDS s (exit $rc)"
  fi
  exit "$rc"
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
fail() { sum "RESULT: FAIL ($*)"; sum "Full log: $LOG"; exit 1; }
needs_user() { sum "Full log: $LOG"; sum "needs-user: $*"; exit 3; }
sum "# Spike S7 $(date '+%Y-%m-%d %H:%M:%S %z')"
# --- toolchain (as run-s1.sh) -------------------------------------------------
if ! tmo 60 xcodebuild -version >/dev/null 2>&1; then
  XCODE_APP=""
  for cand in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
    if [[ -x "$cand/Contents/Developer/usr/bin/xcodebuild" ]]; then XCODE_APP="$cand"; break; fi
  done
  [[ -n "$XCODE_APP" ]] || needs_user "install Xcode from the App Store and open it once"
  export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
fi
sum "Xcode: $(tmo 60 xcodebuild -version | tr '\n' ' ')"
command -v xcodegen >/dev/null 2>&1 || needs_user "install XcodeGen on the Mac (brew install xcodegen)"
UDID_RE='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'
# newest_section <os>: the devices of the last "-- <os> x.y --" section of
# `simctl list devices available` (the newest runtime).
newest_section() {
  tmo 30 xcrun simctl list devices available | awk -v os="-- $1 " '
    index($0, os) == 1 { buf = ""; insec = 1; next }
    /^-- /             { if (insec) keep = buf; insec = 0; next }
    insec              { buf = buf $0 "\n" }
    END                { if (insec) keep = buf; printf "%s", keep }'
}
udid_of() { sed -nE "s/.*\\(($UDID_RE)\\).*/\\1/p" | head -n 1; }
# --- watch simulator (same rule as run-s1.sh, see docs/testing.md "Pinned watch simulator")
S7_SIM_NAME="${S7_SIM_NAME:-Apple Watch Series 12 (42mm)}"
WATCH="${S7_SIM_UDID:-${SIM_UDID:-}}"
SIM_PICK="env"
if [[ -z "$WATCH" ]]; then
  WATCH_DEVS="$(newest_section watchOS)"
  WATCH="$(printf '%s\n' "$WATCH_DEVS" | awk -v n="$S7_SIM_NAME (" '
    { sub(/^[ \t]+/, "") }
    index($0, n) == 1 && substr($0, length(n) + 1) ~ /^[0-9A-F]+-[0-9A-F]+-/ { print; exit }' | udid_of)"
  SIM_PICK="name \"$S7_SIM_NAME\""
  if [[ -z "$WATCH" ]]; then
    WATCH="$(printf '%s\n' "$WATCH_DEVS" | udid_of)"
    SIM_PICK="first device (no \"$S7_SIM_NAME\" on the newest watchOS runtime)"
  fi
fi
[[ -n "$WATCH" ]] || needs_user "add an Apple Watch simulator (Xcode > Window > Devices and Simulators)"
dev_line() { tmo 30 xcrun simctl list devices | grep -F "$1" | head -n 1 | sed 's/^ *//'; }
dev_os() { tmo 30 xcrun simctl list devices | awk -v u="$1" '/^-- /{s=$0} index($0,u){print s; exit}' | sed 's/^-- //; s/ --$//'; }
sum "Watch simulator: $(dev_line "$WATCH") on $(dev_os "$WATCH") (picked by $SIM_PICK)"
# --- pair ------------------------------------------------------------------------
# `simctl list pairs` prints, per pair:
#   <pair-udid> (active, connected)
#       Watch: <name> (<udid>) (<state>)
#       Phone: <name> (<udid>) (<state>)
# find_pair prints "<pair-udid>|<pair state>|<phone line>" for the pair of $WATCH.
find_pair() {
  tmo 30 xcrun simctl list pairs | awk -v w="$WATCH" '
    $1 ~ /^[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+$/ {
      pair = $1; st = $0; sub(/^[^ ]+ */, "", st); mine = 0; next }
    /Watch:/ { mine = index($0, w) > 0; next }
    /Phone:/ && mine { sub(/^[ \t]+/, ""); print pair "|" st "|" $0; exit }'
}
tmo 30 xcrun simctl list pairs >"$OUT/pairs-before.txt" 2>&1 || true
PAIR_INFO="$(find_pair)"
PAIR_ORIGIN="existing"
if [[ -z "$PAIR_INFO" ]]; then
  PHONE="${S7_PHONE_UDID:-}"
  if [[ -z "$PHONE" ]]; then
    PHONE="$(newest_section iOS | sed 's/^[ \t]*//' | grep -E '^iPhone ' | udid_of)"
  fi
  [[ -n "$PHONE" ]] || needs_user "add an iPhone simulator on the iOS 27.2 runtime (Xcode > Window > Devices and Simulators), then send spike-s7 again"
  sum "Watch has no pair; pairing with $(dev_line "$PHONE") on $(dev_os "$PHONE")"
  if ! run xcrun simctl pair "$WATCH" "$PHONE"; then
    # Pairing may need both devices shut down (shut down only, never erase).
    run xcrun simctl shutdown "$WATCH" || true
    run xcrun simctl shutdown "$PHONE" || true
    run xcrun simctl pair "$WATCH" "$PHONE" \
      || needs_user "pair the watch with an iPhone simulator by hand: xcrun simctl pair $WATCH <iphone-udid> (see s7.log for the simctl error), then send spike-s7 again"
  fi
  PAIR_ORIGIN="created by run-s7.sh"
  PAIR_INFO="$(find_pair)"
  [[ -n "$PAIR_INFO" ]] || fail "simctl pair reported success but list pairs has no pair for $WATCH"
fi
PAIR_ID="${PAIR_INFO%%|*}"
PAIR_REST="${PAIR_INFO#*|}"
PAIR_STATE="${PAIR_REST%%|*}"
PHONE_LINE="${PAIR_REST#*|}"
PHONE="$(printf '%s\n' "$PHONE_LINE" | udid_of)"
[[ -n "$PHONE" ]] || fail "no phone UDID in pair line: $PHONE_LINE"
sum "Pair: $PAIR_ID $PAIR_STATE ($PAIR_ORIGIN)"
sum "Phone simulator: $(dev_line "$PHONE") on $(dev_os "$PHONE")"
if printf '%s' "$PAIR_STATE" | grep -q unavailable; then
  needs_user "the watch's pair $PAIR_ID is unavailable ($PAIR_STATE; its phone runtime may be missing). Unpair it by hand (xcrun simctl unpair $PAIR_ID) only if you agree, then send spike-s7 again; run-s7.sh then pairs the watch with an iOS 27.2 iPhone"
fi
if ! printf '%s' "$PAIR_STATE" | grep -q '(active'; then
  run xcrun simctl pair_activate "$PAIR_ID" || sum "  pair_activate failed (see s7.log)"
fi
# --- generate and build ---------------------------------------------------------
run xcodegen generate || fail "xcodegen generate failed"
rm -rf build
BUILD_LOG="$OUT/build.log"
if ! tmo 600 xcodebuild build -project S7Sync.xcodeproj -scheme S7Phone \
      -destination "id=$PHONE" -derivedDataPath build >"$BUILD_LOG" 2>&1; then
  grep -E 'error:' "$BUILD_LOG" | sort -u | head -n 25 | tee -a "$SUM" || true
  fail "xcodebuild build (S7Phone) failed (build.log)"
fi
PHONE_APP="$(find build/Build/Products -maxdepth 2 -name 'S7Phone.app' -type d | head -n 1)"
[[ -n "$PHONE_APP" ]] || fail "S7Phone.app not found under build/Build/Products"
WATCH_APP="$(find build/Build/Products -maxdepth 2 -name 'S7Watch.app' -type d | head -n 1)"
if [[ -z "$WATCH_APP" ]]; then
  WATCH_BUILD_LOG="$OUT/build-watch.log"
  if ! tmo 600 xcodebuild build -project S7Sync.xcodeproj -scheme S7Watch \
        -destination "id=$WATCH" -derivedDataPath build >"$WATCH_BUILD_LOG" 2>&1; then
    grep -E 'error:' "$WATCH_BUILD_LOG" | sort -u | head -n 25 | tee -a "$SUM" || true
    fail "xcodebuild build (S7Watch) failed (build-watch.log)"
  fi
  WATCH_APP="$(find build/Build/Products -maxdepth 2 -name 'S7Watch.app' -type d | head -n 1)"
fi
[[ -n "$WATCH_APP" ]] || fail "S7Watch.app not found under build/Build/Products"
EMBEDDED="no"
[[ -d "$PHONE_APP/Watch/S7Watch.app" ]] && EMBEDDED="yes"
sum "Build: ok ($PHONE_APP, $WATCH_APP; watch app embedded in S7Phone.app/Watch: $EMBEDDED; no DEVELOPMENT_TEAM)"
tmo 30 codesign -dvv "$PHONE_APP" >>"$LOG" 2>&1 || true
tmo 30 codesign -d --entitlements - "$PHONE_APP" >>"$LOG" 2>&1 || true
# --- boot both and the simulator GUI (as run-s1.sh) ----------------------------------
for d in "$PHONE" "$WATCH"; do
  tmo 120 xcrun simctl boot "$d" >>"$LOG" 2>&1 || true
done
run_t 300 xcrun simctl bootstatus "$PHONE" -b || fail "phone simulator did not boot"
run_t 300 xcrun simctl bootstatus "$WATCH" -b || fail "watch simulator did not boot"
sim_gui_running() { pgrep -x DeviceHub >/dev/null 2>&1 || pgrep -x Simulator >/dev/null 2>&1; }
if ! sim_gui_running; then
  dev="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
  tmo 30 open -b com.apple.iphonesimulator --args -CurrentDeviceUDID "$WATCH" >>"$LOG" 2>&1 \
    || { [[ -d "$dev/../Applications/DeviceHub.app" ]] && tmo 30 open "$dev/../Applications/DeviceHub.app" >>"$LOG" 2>&1; } || true
  i=0
  while ! sim_gui_running && (( i < 15 )); do sleep 1; i=$((i + 1)); done
fi
sim_gui_running || needs_user "open the Simulator app (Xcode > Device Hub) so the watch screen is visible"
GUI_PROC="$(pgrep -x DeviceHub >/dev/null 2>&1 && echo DeviceHub || echo Simulator)"
sum "Simulator GUI: running ($GUI_PROC)"
CONNECTED="no"
i=0
while (( i < 90 )); do
  st="$(find_pair | cut -d'|' -f2)"
  if printf '%s' "$st" | grep -q 'active, connected'; then CONNECTED="yes"; break; fi
  sleep 3; i=$((i + 3))
done
tmo 30 xcrun simctl list pairs >"$OUT/pairs-after-boot.txt" 2>&1 || true
sum "Pair state after boot: $(find_pair | cut -d'|' -f2) (connected within ${i} s: $CONNECTED)"
# --- install ----------------------------------------------------------------------------
LOG_START="$(date '+%Y-%m-%d %H:%M:%S')"
# --- simulator fix: s7wcdfix.dylib in wcd on both devices ---------------------------------
# In a simulator, IDS hands an incoming transferUserInfo / transferFile resource
# to wcd as a message, which wcd does not implement, so the transfer vanishes on
# the receiver while the sender reports success (see ../../apple/tools/wcd-shim/s7wcdfix.m). The
# dylib adds the message method. It is set with launchctl setenv for the run
# only (a no-op in every process but wcd); the EXIT trap (on_exit) removes it
# and restarts wcd, so the simulators are left stock. S7_NO_FIX=1 skips it.
# Every simctl call here is bounded (tmo); cleanup runs both devices in
# parallel, at most ~30 s, and is idempotent (FIX_SET is emptied).
FIX_DIR="$PWD/build/simfix"
wcd_line() { tmo 8 xcrun simctl spawn "$1" launchctl list 2>/dev/null | awk '$3 == "com.apple.wcd"' | head -n 1; }
shim_of() { tmo 8 xcrun simctl spawn "$1" launchctl getenv DYLD_INSERT_LIBRARIES 2>/dev/null | head -n 1 || true; }
wcd_restart() {   # wcd_restart <dev>: stop wcd (launchd starts it again on demand), then start it
  local dev="$1" pid
  pid="$(wcd_line "$dev" | awk '{ print $1 }')"
  tmo 8 xcrun simctl spawn "$dev" launchctl stop com.apple.wcd >>"$LOG" 2>&1 || true
  # wcd runs as a host process; the kill covers a stop that did not take.
  if [[ "$pid" =~ ^[0-9]+$ ]]; then kill "$pid" >/dev/null 2>&1 || true; fi
  sleep 1
  tmo 8 xcrun simctl spawn "$dev" launchctl start com.apple.wcd >>"$LOG" 2>&1 || true
  log "wcd restart on $dev (old pid ${pid:-none}); now: $(wcd_line "$dev")"
}
fix_cleanup_dev() {   # fix_cleanup_dev <dev>: remove the shim variable, restart wcd
  tmo 8 xcrun simctl spawn "$1" launchctl unsetenv DYLD_INSERT_LIBRARIES >>"$LOG" 2>&1 || true
  wcd_restart "$1"
  log "cleanup $1: DYLD_INSERT_LIBRARIES now '$(shim_of "$1")'"
}
FIX_SET=""
fix_cleanup() {
  local d pids=""
  [[ -n "$FIX_SET" ]] || return 0
  log "cleanup: removing the shim from$FIX_SET"
  for d in $FIX_SET; do
    tmo 30 fix_cleanup_dev "$d" &
    pids="$pids $!"
  done
  FIX_SET=""
  for d in $pids; do wait "$d" 2>/dev/null || true; done
}
# State at start: the variable should be unset (the user restarts the
# simulators after a hung run). If an earlier run left it set, say so and make
# sure this run's cleanup removes it.
SHIM_BEFORE=""
for d in "$PHONE" "$WATCH"; do
  v="$(shim_of "$d")"
  if [[ -n "$v" ]]; then
    SHIM_BEFORE="$SHIM_BEFORE $d=$v"
    FIX_SET="$FIX_SET $d"
  fi
done
sum "Shim variable at start (launchctl getenv DYLD_INSERT_LIBRARIES): ${SHIM_BEFORE:- unset on both devices}"
FIX_STATE="off (S7_NO_FIX=1)"
if [[ "${S7_NO_FIX:-}" == 1 ]]; then
  if [[ -n "$FIX_SET" ]]; then fix_cleanup; FIX_STATE="off (S7_NO_FIX=1; leftover shim removed, wcd restarted)"; fi
else
  FIX_STATE="built"
  mkdir -p "$FIX_DIR"
  ARCH="$(uname -m)"
  for sdk in iphonesimulator watchsimulator; do
    tgt="$ARCH-apple-ios17.0-simulator"; [[ $sdk == watchsimulator ]] && tgt="$ARCH-apple-watchos10.0-simulator"
    if ! tmo 120 xcrun -sdk "$sdk" clang -dynamiclib -fobjc-arc -target "$tgt" -framework Foundation \
          -o "$FIX_DIR/s7wcdfix-$sdk.dylib" ../../apple/tools/wcd-shim/s7wcdfix.m >>"$LOG" 2>&1; then
      FIX_STATE="build failed for $sdk (s7.log)"; break
    fi
    tmo 30 codesign -f -s - "$FIX_DIR/s7wcdfix-$sdk.dylib" >>"$LOG" 2>&1 || true
  done
  if [[ "$FIX_STATE" == built ]]; then
    FIX_STATE="set on"
    for d in "$PHONE" "$WATCH"; do
      sdk=iphonesimulator; [[ "$d" == "$WATCH" ]] && sdk=watchsimulator
      case " $FIX_SET " in *" $d "*) ;; *) FIX_SET="$FIX_SET $d" ;; esac
      run_t 10 xcrun simctl spawn "$d" launchctl setenv DYLD_INSERT_LIBRARIES "$FIX_DIR/s7wcdfix-$sdk.dylib" || true
      wcd_restart "$d"
      if [[ "$(shim_of "$d")" == "$FIX_DIR/s7wcdfix-$sdk.dylib" ]]; then FIX_STATE="$FIX_STATE $d"
      else FIX_STATE="$FIX_STATE $d(getenv mismatch)"; fi
    done
    FIX_STATE="$FIX_STATE (wcd restarted)"
    sleep 5
  elif [[ -n "$FIX_SET" ]]; then
    fix_cleanup   # the dylib did not build: do not run with a leftover one
  fi
fi
sum "Simulator fix (s7wcdfix.dylib in wcd): $FIX_STATE"
for d in "$PHONE" "$WATCH"; do
  tmo 20 xcrun simctl terminate "$d" "$PHONE_BUNDLE" >>"$LOG" 2>&1 || true
  tmo 20 xcrun simctl terminate "$d" "$WATCH_BUNDLE" >>"$LOG" 2>&1 || true
done
# Uninstall the throwaway apps first so the auto-install check below is fresh.
tmo 60 xcrun simctl uninstall "$WATCH" "$WATCH_BUNDLE" >>"$LOG" 2>&1 || true
tmo 60 xcrun simctl uninstall "$PHONE" "$PHONE_BUNDLE" >>"$LOG" 2>&1 || true
run_t 180 xcrun simctl install "$PHONE" "$PHONE_APP" || fail "simctl install (phone) failed"
# Does the phone install alone put the embedded watch app on the watch (as the
# Watch app does on real devices)? Wait up to 60 s, then install it directly.
WATCH_AUTO="no"
i=0
while (( i < 15 )); do
  if tmo 15 xcrun simctl get_app_container "$WATCH" "$WATCH_BUNDLE" >/dev/null 2>&1; then WATCH_AUTO="yes"; break; fi
  sleep 3; i=$((i + 3))
done
sum "Watch app installed on the watch by the phone install alone (within 15 s): $WATCH_AUTO"
if [[ "$WATCH_AUTO" != yes ]]; then
  run_t 180 xcrun simctl install "$WATCH" "$WATCH_APP" || fail "simctl install (watch) failed"
fi
PDATA="$(tmo 15 xcrun simctl get_app_container "$PHONE" "$PHONE_BUNDLE" data 2>>"$LOG" || true)"
WDATA="$(tmo 15 xcrun simctl get_app_container "$WATCH" "$WATCH_BUNDLE" data 2>>"$LOG" || true)"
[[ -n "$PDATA" && -d "$PDATA" ]] || fail "no data container for $PHONE_BUNDLE"
[[ -n "$WDATA" && -d "$WDATA" ]] || fail "no data container for $WATCH_BUNDLE"
PLOG="$PDATA/Documents/s7.log"
WLOG="$WDATA/Documents/s7.log"
rm -f "$PLOG" "$WLOG"
rm -rf "$PDATA/Documents/inbox" "$WDATA/Documents/outbox"
lines_of() { if [[ -f "$1" ]]; then wc -l <"$1" | tr -d ' '; else echo 0; fi; }
wait_for() {   # wait_for <file> <regex> <timeout s> [lines to skip]: only lines after the skip count
  local i=0 skip="${4:-0}" limit="$3" left=$(( DEADLINE - SECONDS ))
  if (( left < limit )); then
    (( left > 0 )) || left=0
    log "wait_for: budget (S7_BUDGET=$S7_BUDGET s) leaves ${left} of ${limit} s for /$2/"
    limit=$left
  fi
  while :; do
    tail -n "+$((skip + 1))" "$1" 2>/dev/null | grep -E "$2" >/dev/null && return 0
    (( i < limit )) || return 1
    sleep 2; i=$((i + 2))
  done
}
shots() {   # shots <name>
  tmo 20 xcrun simctl io "$PHONE" screenshot "$OUT/s7-$1-phone.png" >>"$LOG" 2>&1 || true
  tmo 20 xcrun simctl io "$WATCH" screenshot "$OUT/s7-$1-watch.png" >>"$LOG" 2>&1 || true
}
ms_now() { echo $(( $(date +%s) * 1000 )); }
RUN_ID="s7-$(date +%s)"
ID_B="$RUN_ID-b"
# --- A: phone app running in the foreground ------------------------------------------------
sum "A. phone app running (launched first, activation awaited before the watch sends)"
run xcrun simctl launch --stderr="$OUT/phone-stderr-1.txt" "$PHONE" "$PHONE_BUNDLE" \
  || fail "simctl launch (phone) failed"
if wait_for "$PLOG" '^S7 RESULT phone_activation=' 30; then
  sum "  phone: activated, watch app installed (phone view): $(grep -E '^S7 RESULT phone_watch_app_installed=' "$PLOG" | tail -n 1 | sed 's/.*=//')"
else
  sum "  phone: no activation within 30 s"
fi
# The watch app sends only once isCompanionAppInstalled is true (it waits up
# to 30 s); if it gives up, relaunch it (run 20261201-235111 showed a fresh
# launch sees the companion). Up to 3 launches, each with its own transfer id.
ID_A=""
A_LAUNCHES=0
for try in 1 2; do
  A_LAUNCHES=$try
  skip="$(lines_of "$WLOG")"
  tag="a$try"
  run xcrun simctl launch --stderr="$OUT/watch-stderr-a$try.txt" "$WATCH" "$WATCH_BUNDLE" \
    -S7Scenario send -S7Tag "$tag" -S7RunId "$RUN_ID" || fail "simctl launch (watch) failed"
  wait_for "$WLOG" '^S7 RESULT watch_activation=' 30 "$skip" || sum "  watch launch $try: no activation within 30 s"
  if wait_for "$WLOG" '^S7 RESULT (watch_file_sent|watch_send)=' 45 "$skip"; then
    if tail -n "+$((skip + 1))" "$WLOG" | grep -E '^S7 RESULT watch_file_sent=' >/dev/null; then
      ID_A="$RUN_ID-$tag"
      sum "  watch launch $try: companion installed, file $ID_A sent"
      break
    fi
    sum "  watch launch $try: isCompanionAppInstalled stayed no for 30 s; relaunching"
  else
    sum "  watch launch $try: neither sent nor skipped within 45 s"
  fi
  tmo 20 xcrun simctl terminate "$WATCH" "$WATCH_BUNDLE" >>"$LOG" 2>&1 || true
  sleep 5
done
A_RECV="no"; A_ACK="no"
if [[ -n "$ID_A" ]]; then
  t0="$(ms_now)"
  wait_for "$PLOG" "^S7 RESULT phone_file_received=id=$ID_A " 90 && A_RECV="yes"
  sum "  phone didReceive file within 90 s: $A_RECV (waited $(( ($(ms_now) - t0) / 1000 )) s)"
  # The phone defers the ack until isPaired && isWatchAppInstalled and
  # retries it after a 7006 failure, so allow for one retry.
  wait_for "$WLOG" "^S7 RESULT watch_ack_received=ack=$ID_A " 60 && A_ACK="yes" \
    || sum "  watch: transferUserInfo ack for $ID_A not received within 60 s"
  # The sendMessage probe runs 2 s after the ack, or 60 s after sending; the
  # phone answers with a pong and a transferUserInfo probe.
  wait_for "$WLOG" '^S7 RESULT watch_message=' 70 || sum "  watch: no sendMessage probe result"
  wait_for "$WLOG" "^S7 RESULT watch_userinfo_probe_received=probe=$tag " 30 \
    || sum "  watch: transferUserInfo probe (phone -> watch, both apps open) not received within 30 s"
  wait_for "$PLOG" "^S7 RESULT phone_userinfo_received=wprobe=$ID_A " 10 \
    || sum "  phone: transferUserInfo wprobe (watch -> phone) not received"
  # After the pong: sendMessageData with the 512,000 bytes (chunked if too large).
  wait_for "$WLOG" '^S7 RESULT watch_data=' 60 || sum "  watch: no sendMessageData result within 60 s"
fi
shots a
# --- B: phone app not running -----------------------------------------------------------
sum "B. phone app terminated (transfer id $ID_B; no sendMessage probe, so only the file can wake the phone)"
run_t 20 xcrun simctl terminate "$PHONE" "$PHONE_BUNDLE" || log "terminate phone failed"
run_t 20 xcrun simctl terminate "$WATCH" "$WATCH_BUNDLE" || log "terminate watch failed"
sleep 3
PHONE_LAUNCHES_BEFORE="$(grep -c '^S7 RESULT phone_launch=' "$PLOG" 2>/dev/null || true)"
skip="$(lines_of "$WLOG")"
run xcrun simctl launch --stderr="$OUT/watch-stderr-b.txt" "$WATCH" "$WATCH_BUNDLE" \
  -S7Scenario send -S7Tag b -S7RunId "$RUN_ID" -S7Probe no || fail "simctl launch (watch, B) failed"
wait_for "$WLOG" '^S7 RESULT (watch_file_sent|watch_send)=' 45 "$skip" || sum "  watch: B neither sent nor skipped within 45 s"
B_BG="no"
if wait_for "$PLOG" "^S7 RESULT phone_file_received=id=$ID_B " 45; then
  B_BG="yes"
fi
PHONE_LAUNCHES_AFTER="$(grep -c '^S7 RESULT phone_launch=' "$PLOG" 2>/dev/null || true)"
sum "  delivered with the phone app not running (within 45 s): $B_BG (phone app launches by the system: $(( ${PHONE_LAUNCHES_AFTER:-0} - ${PHONE_LAUNCHES_BEFORE:-0} )))"
B_AFTER="n/a"
if [[ "$B_BG" != yes ]]; then
  run xcrun simctl launch --stderr="$OUT/phone-stderr-2.txt" "$PHONE" "$PHONE_BUNDLE" || sum "  simctl launch (phone, B) failed"
  if wait_for "$PLOG" "^S7 RESULT phone_file_received=id=$ID_B " 45; then B_AFTER="yes"; else B_AFTER="no"; fi
  sum "  delivered within 45 s after launching the phone app (foreground): $B_AFTER"
fi
B_ACK="no"
wait_for "$WLOG" "^S7 RESULT watch_ack_received=ack=$ID_B " 45 && B_ACK="yes"
sum "  transferUserInfo ack for $ID_B received by the watch: $B_ACK"
shots b
tmo 30 xcrun simctl list pairs >"$OUT/pairs-after.txt" 2>&1 || true
cp "$PLOG" "$OUT/s7-phone-app.log" 2>/dev/null || true
cp "$WLOG" "$OUT/s7-watch-app.log" 2>/dev/null || true
# --- diagnostics: container files and WatchConnectivity system logs -----------------------
# Where did the files land? (WatchConnectivity stages received files inside
# the app's data container before calling the delegate.)
( cd "$PDATA" && find . -type f -exec ls -l {} \; ) >"$OUT/phone-container.txt" 2>&1 || true
( cd "$WDATA" && find . -type f -exec ls -l {} \; ) >"$OUT/watch-container.txt" 2>&1 || true
WC_PRED='process BEGINSWITH "S7" OR process CONTAINS[c] "wcd" OR subsystem CONTAINS[c] "watchconnectivity" OR subsystem CONTAINS[c] "wcd" OR subsystem CONTAINS[c] "companion"'
for side in phone watch; do
  dev="$PHONE"; [[ "$side" == watch ]] && dev="$WATCH"
  { tmo 60 xcrun simctl spawn "$dev" log show --start "$LOG_START" --style compact --info --debug \
      --predicate "$WC_PRED" 2>&1 || true; } | head -n 40000 >"$OUT/$side-syslog.txt" || true
done
for d in "$PHONE" "$WATCH"; do
  tmo 20 xcrun simctl terminate "$d" "$PHONE_BUNDLE" >>"$LOG" 2>&1 || true
  tmo 20 xcrun simctl terminate "$d" "$WATCH_BUNDLE" >>"$LOG" 2>&1 || true
done
sum "Diagnostics:"
for side in phone watch; do
  sum "  $side S7FIX lines (wcd fix loaded / forwarded, first 8):"
  grep -F 'S7FIX' "$OUT/$side-syslog.txt" 2>/dev/null | cut -c1-260 | head -n 8 | sed 's/^/    /' | tee -a "$SUM" || true
done
sum "  phone container files: $(grep -c . "$OUT/phone-container.txt" 2>/dev/null || true) (phone-container.txt); .bin files: $(grep -c '\.bin' "$OUT/phone-container.txt" 2>/dev/null || true)"
sum "  phone syslog lines: $(grep -c . "$OUT/phone-syslog.txt" 2>/dev/null || true), watch syslog lines: $(grep -c . "$OUT/watch-syslog.txt" 2>/dev/null || true) (predicate: $WC_PRED)"
for side in phone watch; do
  sum "  $side syslog lines naming a transfer id or an error (first 25):"
  grep -iE "$RUN_ID|error|fail|denied|not installed|drop|discard" "$OUT/$side-syslog.txt" 2>/dev/null \
    | grep -v 'S7 RESULT' | cut -c1-300 | head -n 25 | sed 's/^/    /' | tee -a "$SUM" || true
done
# --- results ------------------------------------------------------------------------------
sum "App results (S7 RESULT lines):"
grep -E '^S7 RESULT ' "$WLOG" 2>/dev/null | sed 's/^/  [watch] /' | tee -a "$SUM" || true
grep -E '^S7 RESULT ' "$PLOG" 2>/dev/null | sed 's/^/  [phone] /' | tee -a "$SUM" || true
rline() { grep -E "^S7 RESULT $2=$3" "$1" 2>/dev/null | tail -n 1 | sed -E "s/^S7 RESULT $2=//" || true; }
RECV_A=""; ACK_A=""; CTX_A=""; MACK_A=""; PROBE_A=""; WPROBE_A=""; PCTX_A=""; WCTX_A=""
if [[ -n "$ID_A" ]]; then
  RECV_A="$(rline "$PLOG" phone_file_received "id=$ID_A ")"
  ACK_A="$(rline "$WLOG" watch_ack_received "ack=$ID_A ")"
  CTX_A="$(rline "$WLOG" watch_context_received "ack=$ID_A ")"
  MACK_A="$(rline "$WLOG" watch_message_ack_received "ack=$ID_A ")"
  PROBE_A="$(rline "$WLOG" watch_userinfo_probe_received "probe=$tag ")"
  WPROBE_A="$(rline "$PLOG" phone_userinfo_received "wprobe=$ID_A ")"
  PCTX_A="$(rline "$WLOG" watch_pcontext_received "pctx=$tag ")"
  WCTX_A="$(rline "$PLOG" phone_context_received "wctx=$ID_A ")"
  [[ -n "$WCTX_A" ]] || WCTX_A="$(rline "$PLOG" phone_context_at_activation ".*wctx=$ID_A")"
fi
MSG="$(rline "$WLOG" watch_message '')"
FILE_OK="no"
printf '%s' "$RECV_A" | grep -q 'size=512000 size_match=yes sha256_match=yes' && FILE_OK="yes"
# A retried ack counts: the verdict is whether the watch received an ack for
# ID_A at all; the phone's attempts, deferrals and 7006 retries are reported.
ACK_OK="no"
[[ -n "$ACK_A" ]] && ACK_OK="yes"
ACK_TRIES=""; ACK_DEFERRED=0; ACK_RETRIES=0; ACK_ERR=""
if [[ -n "$ID_A" ]]; then
  ACK_TRIES="$(grep -cE "^S7 RESULT phone_ack_queued=id=$ID_A " "$PLOG" 2>/dev/null || true)"
  ACK_DEFERRED="$(grep -E '^S7 RESULT phone_ack_deferred=' "$PLOG" 2>/dev/null | grep -cF "$ID_A" || true)"
  ACK_RETRIES="$(grep -E '^S7 RESULT phone_ack_retry=' "$PLOG" 2>/dev/null | grep -cF "$ID_A" || true)"
  ACK_ERR="$(grep -E '^S7 RESULT phone_userinfo_finished=' "$PLOG" 2>/dev/null | grep -vE 'error=none' | sed -E 's/^S7 RESULT phone_userinfo_finished=//' | head -n 3 | tr '\n' ';' || true)"
fi
sum "Verdicts:"
sum "  watch launches until isCompanionAppInstalled: $A_LAUNCHES (transfer id ${ID_A:-none})"
sum "  transferFile watch -> phone (A, 512,000 bytes, size and SHA-256 match): $FILE_OK${RECV_A:+ ($RECV_A)}"
sum "  transferUserInfo phone -> watch (A ack): $ACK_OK${ACK_A:+ ($ACK_A)}; phone sends: ${ACK_TRIES:-0}, deferred until watch app installed: ${ACK_DEFERRED:-0}, 7006 retries: ${ACK_RETRIES:-0}${ACK_ERR:+; failed transfers: $ACK_ERR}"
sum "  updateApplicationContext phone -> watch (A ack): ${CTX_A:-no}"
sum "  sendMessage phone -> watch (A ack, if reachable): ${MACK_A:-no}"
sum "  sendMessage probe watch -> phone: ${MSG:-no result}"
sum "  transferUserInfo phone -> watch probe (after the ping, both apps open): ${PROBE_A:-no}"
sum "  transferUserInfo watch -> phone wprobe: ${WPROBE_A:-no}"
sum "  updateApplicationContext phone -> watch (pctx after the ping): ${PCTX_A:-no}"
sum "  updateApplicationContext watch -> phone (wctx with the file): ${WCTX_A:-no}"
DATA_RES="$(rline "$WLOG" watch_data '')"
DATA_WHOLE="$(rline "$WLOG" watch_data_whole '')"
sum "  sendMessageData watch -> phone, 512,000 bytes, SHA-256 in the reply: ${DATA_RES:-no result}${DATA_WHOLE:+ (whole message: $DATA_WHOLE)}"
sum "  activation: watch $(rline "$WLOG" watch_activation '' | head -n 1), phone $(rline "$PLOG" phone_activation '' | head -n 1)"
sum "  watch isCompanionAppInstalled (last activation): $(rline "$WLOG" watch_companion_installed '')"
sum "  phone isPaired: $(rline "$PLOG" phone_is_paired ''); isWatchAppInstalled: $(rline "$PLOG" phone_watch_app_installed ''); isReachable: $(rline "$PLOG" phone_is_reachable '')"
sum "  B (phone app not running): woken in background $B_BG; after launch $B_AFTER; ack $B_ACK"
sum "Full log: $LOG"
if [[ "$FILE_OK" == yes && "$ACK_OK" == yes ]]; then
  sum "RESULT: pass (transferFile and transferUserInfo both delivered$( (( ${ACK_TRIES:-0} > 1 )) && echo "; ack delivered on a retry"))"
  exit 0
fi
sum "RESULT: FAIL (not both delivered; design S7 fallback: sendMessage while both apps are open, for tests only)"
exit 1
