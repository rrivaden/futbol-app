#!/usr/bin/env bash
# Spike S1 (Mac toolchain), run on the Mac. Records the toolchain versions,
# generates the throwaway Xcode project with XcodeGen, builds it for the watchOS
# simulator without a development team, checks the HealthKit entitlement,
# installs and launches it with -S1RequestAuth YES, reads the HealthKit
# workout sharing status the app writes to stderr, and takes a screenshot.
#
# Works from any directory: by hand from a checkout, or from ~/futbol-src when
# the Mac watcher runs it for the Mailbox word spike-s1 (mac-sim.sh --watch
# --allow-build-actions). The watcher sets FUTBOL_RESULT_DIR; summary.txt,
# s1.log, s1-status.txt and s1-sheet.png then go there (and are uploaded to the
# Build_Host by the watcher). By hand they go to ~/futbol-sim/s1/ (summary as
# s1-summary.txt, log as s1-<timestamp>.log), and if DEVDESK is set the summary
# and screenshot are copied to ~/futbol-sim/s1/ on the build host.
#
# Exit status: 0 pass, 1 fail, 3 a step needs the user (last summary line
# "needs-user: <step>"; do it and run again). The first run on a simulator
# ends with "needs-user: accept the Health Access sheet on the watch simulator";
# after accepting it, the next run passes.
#
# Usage: ./run-s1.sh            ("Apple Watch Series 12 (42mm)" on the newest
#                                watchOS runtime, else its first device)
#        S1_SIM_UDID=<udid> ./run-s1.sh   (or SIM_UDID=<udid>)
#        S1_SIM_NAME="<device name>" ./run-s1.sh
#
# Must stay compatible with macOS /bin/bash 3.2.
set -euo pipefail
cd "$(dirname "$0")"
if [[ -n "${FUTBOL_RESULT_DIR:-}" ]]; then
  OUT="$FUTBOL_RESULT_DIR"
  LOG="$OUT/s1.log"
  SUM="$OUT/summary.txt"
else
  OUT="$HOME/futbol-sim/s1"
  LOG="$OUT/s1-$(date +%Y%m%d-%H%M%S).log"
  SUM="$OUT/s1-summary.txt"
fi
mkdir -p "$OUT"
PNG="$OUT/s1-sheet.png"
STATUS_FILE="$OUT/s1-status.txt"
BUNDLE_ID="io.github.rrivaden.spike.s1watch"
SHEET_STEP="accept the Health Access sheet on the watch simulator"
: >"$SUM"
log() { echo "$*" >>"$LOG"; }
sum() { echo "$*" | tee -a "$SUM"; }
run() { log "\$ $*"; "$@" >>"$LOG" 2>&1; }
fail() { sum "RESULT: FAIL ($*)"; sum "Full log: $LOG"; exit 1; }
needs_user() { sum "Full log: $LOG"; sum "needs-user: $*"; exit 3; }
# copy_back: by hand only; under the watcher, mac-sim.sh uploads the results.
copy_back() {
  [[ -z "${FUTBOL_RESULT_DIR:-}" && -n "${DEVDESK:-}" ]] || return 0
  if ssh "$DEVDESK" 'mkdir -p futbol-sim/s1 && chmod 700 futbol-sim/s1' \
     && scp -q "$SUM" "$PNG" "$DEVDESK:futbol-sim/s1/"; then
    echo "Copied summary and screenshot to $DEVDESK:futbol-sim/s1/"
  else
    echo "Copy to $DEVDESK failed; copy $SUM and $PNG by hand." >&2
  fi
}
sum "# Spike S1 $(date '+%Y-%m-%d %H:%M:%S %z')"
# --- versions ----------------------------------------------------------------
sum "macOS: $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
sum "CPU: $(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown), arch $(uname -m), $(sysctl -n hw.ncpu) cores, $(( $(sysctl -n hw.memsize) / 1073741824 )) GB RAM"
sum "xcode-select: $(xcode-select -p 2>/dev/null || echo none)"
# If the active developer directory is the Command Line Tools (no xcodebuild,
# no simctl), use an installed Xcode.app through DEVELOPER_DIR for this run
# instead of asking for sudo xcode-select -s.
if ! xcodebuild -version >/dev/null 2>&1; then
  XCODE_APP=""
  for cand in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app \
              $(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" 2>/dev/null); do
    if [[ -x "$cand/Contents/Developer/usr/bin/xcodebuild" ]]; then XCODE_APP="$cand"; break; fi
  done
  [[ -n "$XCODE_APP" ]] || needs_user "install Xcode from the App Store and open it once (only the Command Line Tools are installed)"
  export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
  sum "DEVELOPER_DIR: $DEVELOPER_DIR (xcode-select points to the Command Line Tools)"
  xcodebuild -version >/dev/null 2>>"$LOG" || needs_user "open $XCODE_APP once and accept the license (or run: sudo xcodebuild -license accept)"
fi
sum "Xcode: $(xcodebuild -version | tr '\n' ' ')"
sum "Swift: $(xcrun swift --version 2>/dev/null | head -n 1)"
sum "SDKs: $(xcodebuild -showsdks 2>/dev/null | grep -Eo -- '-sdk (watchsimulator|iphonesimulator|watchos|iphoneos)[0-9.]+' | sed 's/-sdk //' | tr '\n' ' ')"
run xcrun simctl list runtimes
sum "Runtimes:"
{ xcrun simctl list runtimes 2>/dev/null | grep -E '^(watchOS|iOS) ' || echo "(no watchOS or iOS runtimes)"; } | sed 's/^/  /' | tee -a "$SUM"
if command -v xcodegen >/dev/null 2>&1; then
  sum "XcodeGen: $(xcodegen --version 2>/dev/null | tail -n 1)"
else
  needs_user "install XcodeGen on the Mac (brew install xcodegen)"
fi
# --- simulator ---------------------------------------------------------------
# Pinned so every run (and S6/S7) uses the same simulator and keeps its HealthKit
# grant: S1_SIM_UDID or SIM_UDID if set, else the device named S1_SIM_NAME
# (default below) in the newest watchOS section, else the first device there.
S1_SIM_NAME="${S1_SIM_NAME:-Apple Watch Series 12 (42mm)}"
UDID_RE='[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}'
UDID="${S1_SIM_UDID:-${SIM_UDID:-}}"
SIM_PICK="env"
if [[ -z "$UDID" ]]; then
  # Device lines of the last "-- watchOS x.y --" section of the available devices.
  WATCH_DEVS="$(xcrun simctl list devices available | awk '
    /^-- watchOS / { buf = ""; insec = 1; next }
    /^-- /         { if (insec) keep = buf; insec = 0; next }
    insec          { buf = buf $0 "\n" }
    END            { if (insec) keep = buf; printf "%s", keep }')"
  # Exact name match: the trimmed line is "<name> (<UDID>) (<state>)".
  UDID="$(printf '%s\n' "$WATCH_DEVS" | awk -v n="$S1_SIM_NAME (" '
    { sub(/^[ \t]+/, "") }
    index($0, n) == 1 && substr($0, length(n) + 1) ~ /^[0-9A-F]+-[0-9A-F]+-/ { print; exit }' \
    | sed -nE "s/.*\\(($UDID_RE)\\).*/\\1/p" | head -n 1)"
  SIM_PICK="name \"$S1_SIM_NAME\""
  if [[ -z "$UDID" ]]; then
    UDID="$(printf '%s\n' "$WATCH_DEVS" \
      | sed -nE "s/.*\\(($UDID_RE)\\).*/\\1/p" | head -n 1)"
    SIM_PICK="first device (no \"$S1_SIM_NAME\" on the newest watchOS runtime)"
  fi
fi
[[ -n "$UDID" ]] || needs_user "add an Apple Watch simulator (Xcode > Window > Devices and Simulators) or install a watchOS runtime (Xcode > Settings > Components)"
SIM_LINE="$(xcrun simctl list devices | grep -F "$UDID" | head -n 1 | sed 's/^ *//')"
SIM_OS="$(xcrun simctl list devices | awk -v u="$UDID" '/^-- /{s=$0} index($0,u){print s; exit}' | sed 's/^-- //; s/ --$//')"
sum "Watch simulator: $SIM_LINE on $SIM_OS (picked by $SIM_PICK)"
# --- generate and build ------------------------------------------------------
run xcodegen generate || fail "xcodegen generate failed"
rm -rf build
if ! run xcodebuild build -project S1Watch.xcodeproj -scheme S1Watch \
      -sdk watchsimulator -destination "id=$UDID" -derivedDataPath build; then
  grep -E 'error:|requires a development team|Signing' "$LOG" | head -n 5 | tee -a "$SUM" || true
  fail "xcodebuild build failed"
fi
APP="$(find build/Build/Products -maxdepth 2 -name 'S1Watch.app' -type d | head -n 1)"
[[ -n "$APP" ]] || fail "S1Watch.app not found under build/Build/Products"
sum "Build: ok without DEVELOPMENT_TEAM ($APP)"
# Simulator builds may carry the entitlements in the signature or only in the
# binary's __entitlements section; check both.
ENT="no"
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q 'com.apple.developer.healthkit'; then
  ENT="yes (code signature)"
elif strings "$APP/S1Watch" 2>/dev/null | grep -q 'com.apple.developer.healthkit'; then
  ENT="yes (binary __entitlements section)"
fi
run codesign -dvv "$APP" || true
sum "HealthKit entitlement in app: $ENT"
[[ "$ENT" != no ]] || fail "HealthKit entitlement missing from the built app"
# --- install and run ---------------------------------------------------------
xcrun simctl boot "$UDID" >>"$LOG" 2>&1 || true   # already booted is fine
run xcrun simctl bootstatus "$UDID" -b || fail "simulator did not boot"
# The Health Access sheet can only be accepted in the Simulator window, so the
# simulator GUI must be running. Up to Xcode 26 that is Simulator.app (bundle id
# com.apple.iphonesimulator, process "Simulator"). Xcode 27 replaced it with
# Device Hub: Xcode.app/Contents/Applications/DeviceHub.app, process "DeviceHub"
# (seen in request 20261201-174802-0d846875), and "open -a Simulator" or
# "open -b com.apple.iphonesimulator" find nothing. Accept either; open the
# first one found.
SIM_BUNDLE="com.apple.iphonesimulator"
sim_gui_running() { pgrep -x DeviceHub >/dev/null 2>&1 || pgrep -x Simulator >/dev/null 2>&1; }
open_sim_gui() {
  local dev cand
  open -b "$SIM_BUNDLE" --args -CurrentDeviceUDID "$UDID" >>"$LOG" 2>&1 && return 0
  dev="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
  { echo "$dev/../Applications/DeviceHub.app"
    echo "$dev/Applications/Simulator.app"
    mdfind "kMDItemFSName == 'DeviceHub.app' || kMDItemCFBundleIdentifier == '$SIM_BUNDLE'" 2>/dev/null
  } | while IFS= read -r cand; do
    [[ -n "$cand" && -d "$cand" ]] || continue
    log "opening $cand"
    open "$cand" >>"$LOG" 2>&1 && exit 0   # exits the pipeline subshell only
  done
}
if ! sim_gui_running; then
  log "simulator GUI (DeviceHub or Simulator) not running; opening it"
  open_sim_gui || true
  i=0
  while ! sim_gui_running && (( i < 15 )); do sleep 1; i=$((i + 1)); done
fi
if sim_gui_running; then
  sum "Simulator GUI: running ($(pgrep -x DeviceHub >/dev/null 2>&1 && echo DeviceHub || echo Simulator))"
else
  log "--- processes matching simulator/devicehub ---"
  ps -axo pid=,args= 2>/dev/null | grep -i -E 'simulator|devicehub' | grep -v -E 'grep|simruntime|CoreSimulator' | cut -c1-250 >>"$LOG" || true
  needs_user "open the Simulator app (Xcode > Device Hub) so the watch screen is visible"
fi
run xcrun simctl install "$UDID" "$APP" || fail "simctl install failed"
xcrun simctl terminate "$UDID" "$BUNDLE_ID" >>"$LOG" 2>&1 || true   # not running is fine
: >"$STATUS_FILE"
# The app writes "S1 STATUS <workout sharing status>" to stderr on every change.
run xcrun simctl launch --stderr="$STATUS_FILE" "$UDID" "$BUNDLE_ID" -S1RequestAuth YES || fail "simctl launch failed"
sum "Launch: ok"
sleep 8
if run xcrun simctl io "$UDID" screenshot "$PNG"; then
  sum "Screenshot: $PNG"
else
  sum "Screenshot: failed"
fi
STATUS="$(sed -n 's/^S1 STATUS //p' "$STATUS_FILE" 2>/dev/null | tail -n 1)" || STATUS=""
sum "HealthKit workout sharing: ${STATUS:-not reported (see $STATUS_FILE and the screenshot)}"
copy_back
case "$STATUS" in
  sharingAuthorized)
    sum "RESULT: pass (built without a team, HealthKit entitlement present, launched, workout sharing authorized)"
    sum "Full log: $LOG" ;;
  sharingDenied)
    needs_user "allow S1Watch workout sharing on the watch simulator (Settings > Health > Data Access & Devices > S1Watch), or erase the simulator, then run spike-s1 again" ;;
  *)
    # notDetermined: the sheet is up and waiting. Nothing reported: check the screenshot.
    needs_user "$SHEET_STEP" ;;
esac
