# Sourced by scripts/apple.sh and scripts/android.sh (not run on its own).
# "One device set at a time" policy for the Mac (16 GB): before a command that
# needs devices, stop the emulators and simulators it does not need; after it
# (EXIT trap), stop what it booted. Normal shutdowns only: never erase, never
# -wipe-data, never delete an AVD or simulator, so the Wear-phone pairing and
# the HealthKit grant survive. The Connect IQ simulator is left alone (the
# watcher owns it and starts it on demand).
#
# KEEP_DEVICES=1 skips every stop and shutdown (manual debugging).
# All functions are no-ops off macOS. Must stay bash 3.2 compatible: lists are
# space-separated strings, no arrays.
# Test hooks: MD_OS (default uname -s), MD_ADB_WAIT (seconds, default 60).
#
# Needs from the caller: nothing required; $LOG (action log) is used if set.

MD_OS="${MD_OS:-$(uname -s)}"
MD_STOPPED_ANDROID=0
MD_STOPPED_SIMS=0
MD_BOOTED=0          # simulators this run had to boot (not Booted at claim time)
MD_SHUT_AFTER=0
MD_PRE=0             # devices stopped before the run (set when cleanup starts)
MD_KEPT=""           # claimed simulators that were already Booted at start
MD_ACTIVE=""         # set by md_arm; md_cleanup does nothing before

md_log_raw() { echo "$*" >>"${LOG:-/dev/null}"; }
md_log() { echo "devices: $*" >>"${LOG:-/dev/null}"; }
md_on() { [ "$MD_OS" = Darwin ] && [ "${KEEP_DEVICES:-}" != 1 ]; }
md_in() { # <word> <list...>
  local w="$1" x
  shift
  for x in "$@"; do [ "$x" = "$w" ] && return 0; done
  return 1
}
# md_tmo <seconds> <cmd...>: run with a time limit (macOS has no timeout(1)).
md_tmo() {
  local secs="$1" pid rc=0 wd
  shift
  "$@" &
  pid=$!
  ( i=0
    while [ "$i" -lt "$secs" ]; do sleep 1; kill -0 "$pid" 2>/dev/null || exit 0; i=$((i + 1)); done
    md_log "timeout after ${secs}s: $*"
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

# --- Android emulators ---------------------------------------------------------
md_adb() { # prints the adb to use, if any
  local c
  if command -v adb >/dev/null 2>&1; then command -v adb; return 0; fi
  for c in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk"; do
    [ -n "$c" ] && [ -x "$c/platform-tools/adb" ] && { echo "$c/platform-tools/adb"; return 0; }
  done
  return 1
}
md_emulators() { md_tmo 20 "$1" devices 2>/dev/null | awk '/^emulator-[0-9]+/ {print $1}'; }

# stop_android_emulators [except-serials...]: `adb emu kill` every running
# emulator not in the list, then wait (<= MD_ADB_WAIT s, default 60) until it
# is gone from `adb devices`.
stop_android_emulators() {
  local adb s gone i left="" wait="${MD_ADB_WAIT:-60}"
  md_on || return 0
  adb="$(md_adb)" || { md_log "no adb found; no Android emulators to stop"; return 0; }
  for s in $(md_emulators "$adb" || true); do
    if md_in "$s" "$@"; then md_log "keeping Android emulator $s (needed)"; continue; fi
    md_log "stopping Android emulator $s ($("$adb" -s "$s" emu avd name 2>/dev/null | tr -d '\r' | head -n 1)): adb emu kill"
    md_tmo 20 "$adb" -s "$s" emu kill >>"${LOG:-/dev/null}" 2>&1 || true
    left="$left $s"
    MD_STOPPED_ANDROID=$((MD_STOPPED_ANDROID + 1))
  done
  for s in $left; do
    i=0
    while [ "$i" -lt "$wait" ]; do
      gone=1
      md_emulators "$adb" | grep -x "$s" >/dev/null 2>&1 && gone=""
      [ -n "$gone" ] && break
      sleep 1; i=$((i + 1))
    done
    if [ -n "$gone" ]; then md_log "Android emulator $s stopped after ${i}s"
    else md_log "warning: Android emulator $s still listed after ${wait}s"; fi
  done
  return 0
}

# --- Apple simulators ----------------------------------------------------------
md_booted_sims() { # no Booted device is not an error (grep status, set -e -o pipefail)
  { md_tmo 30 xcrun simctl list devices 2>/dev/null | grep -F '(Booted)' \
    | sed -nE 's/.*\(([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\).*/\1/p'; } || true
}
# stop_apple_simulators [except-udids...]: `simctl shutdown` every Booted
# simulator not in the list (60 s limit each). Never erase.
stop_apple_simulators() {
  local u n=0
  md_on || return 0
  for u in $(md_booted_sims); do
    if md_in "$u" "$@"; then md_log "keeping simulator $u (needed)"; continue; fi
    md_log "shutting down simulator $u: simctl shutdown"
    md_tmo 60 xcrun simctl shutdown "$u" >>"${LOG:-/dev/null}" 2>&1 || md_log "warning: shutdown $u failed"
    n=$((n + 1))
  done
  MD_STOPPED_SIMS=$((MD_STOPPED_SIMS + n))
  return 0
}
md_arm() { MD_ACTIVE=1; }
# md_claim_sims <udids...>: call right after picking, before anything boots
# them. Records which were already Booted (kept at the end) and which this run
# will have to boot (shut down at the end).
md_claim_sims() {
  local u b
  md_arm
  md_on || return 0
  b="$(md_booted_sims)"
  for u in "$@"; do
    if printf '%s\n' "$b" | grep -x "$u" >/dev/null 2>&1; then MD_KEPT="$MD_KEPT $u"
    else MD_BOOTED=$((MD_BOOTED + 1)); md_log "simulator $u is not booted; this run boots it and shuts it down after"; fi
  done
}
# md_cleanup: EXIT hook, runs after the command's own cleanups. Shuts down
# every Booted simulator except those already running at claim time (this also
# catches a phone that Xcode booted by itself next to the watch); with
# MD_CLEAN_ANDROID=1 (android.sh) also every running emulator. Idempotent.
# Logs the one summary line.
md_cleanup() {
  [ -n "$MD_ACTIVE" ] || return 0
  MD_ACTIVE=""
  md_on || return 0
  MD_PRE=$((MD_STOPPED_SIMS + MD_STOPPED_ANDROID))
  # shellcheck disable=SC2086
  stop_apple_simulators $MD_KEPT
  if [ "${MD_CLEAN_ANDROID:-}" = 1 ]; then stop_android_emulators; fi
  MD_SHUT_AFTER=$((MD_STOPPED_SIMS + MD_STOPPED_ANDROID - MD_PRE))
  md_log_raw "$(md_summary_line)${MD_KEPT:+ (kept, were running before:$MD_KEPT)}"
}
# md_summary_line: stopped = before the run; booted = devices this run booted.
md_summary_line() {
  if [ "${KEEP_DEVICES:-}" = 1 ]; then echo "devices: KEEP_DEVICES=1, nothing stopped"; return 0; fi
  echo "devices: stopped $MD_PRE, booted $MD_BOOTED, shut down $MD_SHUT_AFTER after"
}
# md_start_line: the summary.txt line written once the devices are set up
# (the "shut down after" part cannot go there: the last summary lines are the
# result, so it is in the log only).
md_start_line() {
  if [ "${KEEP_DEVICES:-}" = 1 ]; then echo "devices: KEEP_DEVICES=1, nothing stopped"; return 0; fi
  echo "devices: stopped $((MD_STOPPED_SIMS + MD_STOPPED_ANDROID)) ($MD_STOPPED_ANDROID Android, $MD_STOPPED_SIMS simulators), booting $MD_BOOTED; they are shut down after the run (see the log)"
}
