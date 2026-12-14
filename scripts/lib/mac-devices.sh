# Sourced by scripts/apple.sh, scripts/android.sh and scripts/lib/mac-sweep.sh (not run on its
# own). "One device set at a time" policy for the Mac (16 GB): before a command that needs
# devices, stop the emulators and simulators it does not need; after it (EXIT trap), stop
# everything that was not running once that first stop was done: simulators, Android emulators
# (also an emulator process that is not in `adb devices` yet) and the simulator GUI apps
# (DeviceHub, Simulator) the run opened. Devices and apps running before the run stay. Each
# cleanup is checked again (up to 3 rounds, MD_SETTLE s apart) and ends with one check line.
# Normal shutdowns only: never erase, never -wipe-data, never delete an AVD or simulator, so the
# Wear-phone pairing and the HealthKit grant survive. The GUI apps are quit with kill -TERM, not
# an AppleScript quit (an Apple event could raise an Automation permission prompt in an
# unattended run). The Connect IQ simulator is left alone (the watcher owns it and starts it on
# demand).
#
# KEEP_DEVICES=1 skips every stop and shutdown (manual debugging).
# All functions are no-ops off macOS. Must stay bash 3.2 compatible: lists are
# space-separated strings, no arrays.
# Test hooks: MD_OS (default uname -s), MD_ADB_WAIT (seconds, default 60), MD_SETTLE (seconds
# between a cleanup round and its check, default 3), MD_GUI_WAIT (seconds for an app to quit
# after TERM, default 15).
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
MD_GUI_APPS="DeviceHub Simulator"   # simulator GUI processes (Xcode 27; Xcode 26 and older)
MD_SNAP=""           # set by md_snapshot: the lists below are known
MD_KEEP_EMUS=""      # emulator serials running at snapshot time (left running)
MD_KEEP_QEMU=""      # emulator process ids running at snapshot time (left running)
MD_KEEP_GUI=""       # GUI apps running at snapshot time (left running)
MD_LEFT=""           # set by md_leftovers: what still runs that was not running at snapshot time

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
    if md_in "$s" "$@"; then md_log "keeping Android emulator $s (needed, or running before)"; continue; fi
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
md_booted_sims() { # Booted or Booting; no such device is not an error (grep status, set -e -o pipefail)
  { md_tmo 30 xcrun simctl list devices 2>/dev/null | grep -E '\((Booted|Booting)\)' \
    | sed -nE 's/.*\(([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\).*/\1/p'; } || true
}
# stop_apple_simulators [except-udids...]: `simctl shutdown` every Booted
# simulator not in the list (60 s limit each). Never erase.
stop_apple_simulators() {
  local u n=0
  md_on || return 0
  for u in $(md_booted_sims); do
    if md_in "$u" "$@"; then md_log "keeping simulator $u (needed, or running before)"; continue; fi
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
# --- processes (simulator GUI apps, emulator processes) ----------------------------
md_words() { tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//'; }   # lines -> one space-separated line
md_gui_pids() { pgrep -x "$1" 2>/dev/null | md_words || true; }
# Android emulator processes (qemu-system-*, started with -avd); not other qemu VMs.
md_qemu_pids() { pgrep -f 'qemu-system[^ ]* .*-avd ' 2>/dev/null | md_words || true; }
md_alive() { local p; for p in "$@"; do kill -0 "$p" 2>/dev/null && return 0; done; return 1; }
# md_term <what> <pids...>: kill -TERM, wait up to MD_GUI_WAIT s, then kill -KILL what is left.
md_term() {
  local what="$1" i=0
  shift
  kill -TERM "$@" 2>/dev/null || true
  while [ "$i" -lt "${MD_GUI_WAIT:-15}" ] && md_alive "$@"; do sleep 1; i=$((i + 1)); done
  if md_alive "$@"; then
    md_log "warning: $what still running after ${MD_GUI_WAIT:-15}s; kill -KILL"
    kill -KILL "$@" 2>/dev/null || true
  else
    md_log "$what stopped after ${i}s"
  fi
}
# md_quit_gui <app>: quit a GUI app (it was not running at snapshot time).
md_quit_gui() {
  local p
  p="$(md_gui_pids "$1")"
  [ -n "$p" ] || return 0
  md_log "quitting $1 (pid $p): opened during this run; kill -TERM"
  # shellcheck disable=SC2086
  md_term "$1" $p
}
# md_stop_qemu [wait]: stop emulator processes that were not running at snapshot time and are
# still there after `adb emu kill` (an emulator still booting is not in `adb devices` yet). With
# "wait" (an emu kill just ran), give them MD_GUI_WAIT s to exit by themselves first.
md_stop_qemu() {
  local p left="" i=0
  for p in $(md_qemu_pids); do
    # shellcheck disable=SC2086
    md_in "$p" $MD_KEEP_QEMU || left="$left $p"
  done
  [ -n "$left" ] || return 0
  if [ "${1:-}" = wait ]; then
    # shellcheck disable=SC2086
    while [ "$i" -lt "${MD_GUI_WAIT:-15}" ] && md_alive $left; do sleep 1; i=$((i + 1)); done
    left=""
    for p in $(md_qemu_pids); do
      # shellcheck disable=SC2086
      md_in "$p" $MD_KEEP_QEMU || left="$left $p"
    done
    [ -n "$left" ] || return 0
  fi
  md_log "stopping emulator process(es)$left (not in adb devices): kill -TERM"
  # shellcheck disable=SC2086
  md_term "emulator process(es)$left" $left
}

# --- snapshot, cleanup and check ---------------------------------------------------
# md_snapshot: record what runs now (call after the stops before the run, before anything
# starts a device or a GUI app): it is left running at the end. Simulators: MD_KEPT (from
# md_claim_sims). The emulators and GUI apps are only stopped at the end once this ran.
md_snapshot() {
  local a adb
  md_on || return 0
  MD_KEEP_GUI=""
  for a in $MD_GUI_APPS; do
    if [ -n "$(md_gui_pids "$a")" ]; then MD_KEEP_GUI="$MD_KEEP_GUI $a"; fi
  done
  MD_KEEP_GUI="${MD_KEEP_GUI# }"
  MD_KEEP_EMUS=""
  if adb="$(md_adb)"; then MD_KEEP_EMUS="$({ md_emulators "$adb" || true; } | md_words)"; fi
  MD_KEEP_QEMU="$(md_qemu_pids)"
  MD_SNAP=1
  md_log "running before (left running at the end): simulators:${MD_KEPT:- none}; emulators: ${MD_KEEP_EMUS:-none} (processes: ${MD_KEEP_QEMU:-none}); apps: ${MD_KEEP_GUI:-none}"
  return 0
}
# md_leftovers: set MD_LEFT to what runs now and did not at snapshot time (simulators always;
# emulators and GUI apps only after md_snapshot).
md_leftovers() {
  local u s p a adb
  MD_LEFT=""
  for u in $(md_booted_sims); do
    # shellcheck disable=SC2086
    md_in "$u" $MD_KEPT || MD_LEFT="$MD_LEFT simulator:$u"
  done
  [ -n "$MD_SNAP" ] || return 0
  if adb="$(md_adb)"; then
    for s in $(md_emulators "$adb" || true); do
      # shellcheck disable=SC2086
      md_in "$s" $MD_KEEP_EMUS || MD_LEFT="$MD_LEFT $s"
    done
  fi
  for p in $(md_qemu_pids); do
    # shellcheck disable=SC2086
    md_in "$p" $MD_KEEP_QEMU || MD_LEFT="$MD_LEFT emulator-pid:$p"
  done
  for a in $MD_GUI_APPS; do
    # shellcheck disable=SC2086
    if [ -n "$(md_gui_pids "$a")" ] && ! md_in "$a" $MD_KEEP_GUI; then MD_LEFT="$MD_LEFT $a"; fi
  done
  return 0
}
# md_sweep: stop what md_leftovers finds, GUI apps first (so they cannot boot a device again),
# then check again after MD_SETTLE s; up to 3 rounds, because a device can still be starting
# (or be booted again) when the run ends. Leaves MD_LEFT set.
md_sweep() {
  local r=1 a n
  while :; do
    if [ -n "$MD_SNAP" ]; then
      for a in $MD_GUI_APPS; do
        # shellcheck disable=SC2086
        md_in "$a" $MD_KEEP_GUI || md_quit_gui "$a"
      done
    fi
    # shellcheck disable=SC2086
    stop_apple_simulators $MD_KEPT
    if [ -n "$MD_SNAP" ]; then
      n=$MD_STOPPED_ANDROID
      # shellcheck disable=SC2086
      stop_android_emulators $MD_KEEP_EMUS
      if [ "$MD_STOPPED_ANDROID" -gt "$n" ]; then md_stop_qemu wait; else md_stop_qemu; fi
    fi
    sleep "${MD_SETTLE:-3}"
    md_leftovers
    [ -n "$MD_LEFT" ] || break
    if [ "$r" -ge 3 ]; then md_log "warning: still running after $r cleanup rounds:$MD_LEFT"; break; fi
    md_log "cleanup round $r: still running:$MD_LEFT; one more round"
    r=$((r + 1))
  done
  return 0
}
# md_check_line <label> <run|action>: what runs now, each item marked "(from before)" when it
# was running at snapshot time, and what is left over from this run (should be none).
md_check_line() {
  local u s a adb sims="" emus="" gui="" left
  for u in $(md_booted_sims); do
    # shellcheck disable=SC2086
    if md_in "$u" $MD_KEPT; then sims="$sims, $u (from before)"; else sims="$sims, $u"; fi
  done
  if adb="$(md_adb)"; then
    for s in $(md_emulators "$adb" || true); do
      # shellcheck disable=SC2086
      if [ -z "$MD_SNAP" ] || md_in "$s" $MD_KEEP_EMUS; then emus="$emus, $s (from before)"; else emus="$emus, $s"; fi
    done
  fi
  for a in $MD_GUI_APPS; do
    # shellcheck disable=SC2086
    if [ -z "$(md_gui_pids "$a")" ]; then gui="$gui; $a: not running"
    elif [ -z "$MD_SNAP" ] || md_in "$a" $MD_KEEP_GUI; then gui="$gui; $a: running (from before)"
    else gui="$gui; $a: running"; fi
  done
  md_leftovers
  left="$(echo "$MD_LEFT" | sed 's/^ //; s/ /, /g')"
  sims="${sims#, }"; emus="${emus#, }"
  echo "$1: booted simulators: ${sims:-none}; emulators: ${emus:-none}$gui; left over from this $2: ${left:-none}"
}
# md_cleanup: EXIT hook, runs after the command's own cleanups. Stops every Booted simulator
# except those already running at claim time (this also catches a phone that Xcode booted by
# itself next to the watch) and, once md_snapshot ran, every emulator and GUI app that was not
# running then. Idempotent. Logs the summary line and the check line.
md_cleanup() {
  [ -n "$MD_ACTIVE" ] || return 0
  MD_ACTIVE=""
  md_on || return 0
  MD_PRE=$((MD_STOPPED_SIMS + MD_STOPPED_ANDROID))
  md_sweep
  MD_SHUT_AFTER=$((MD_STOPPED_SIMS + MD_STOPPED_ANDROID - MD_PRE))
  md_log_raw "$(md_summary_line)${MD_KEPT:+ (kept, were running before:$MD_KEPT)}"
  md_log_raw "$(md_check_line "devices after cleanup (script)" run)"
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
