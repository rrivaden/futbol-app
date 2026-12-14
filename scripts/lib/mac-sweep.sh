#!/usr/bin/env bash
# Device sweep around one Mailbox build action, run by scripts/mac-sim.sh (the watcher) from the
# synced tree in ~/futbol-src:
#   mac-sweep.sh before <state-file>   record the Booted simulators, the Android emulators (adb
#                                      serials and emulator processes) and the simulator GUI
#                                      apps (DeviceHub, Simulator) running before the action
#   mac-sweep.sh after <state-file>    after the action ended (pass, fail, timeout or kill):
#                                      stop everything that was not running before (simulators
#                                      shut down, emulators adb emu kill, GUI apps kill -TERM),
#                                      check again, and print one check line on stdout:
#   devices after cleanup: booted simulators: ...; emulators: ...; DeviceHub: ...; Simulator: ...; left over from this action: none
# This is the action's last line of defence: the script's own EXIT trap (md_cleanup) does the
# same, but it does not run when the watcher has to KILL the action after a timeout. What ran
# before the action is left running; nothing is erased or deleted (scripts/lib/mac-devices.sh).
# Progress lines go to $LOG (the watcher's action.log). No-op off macOS and with KEEP_DEVICES=1.
# Must stay compatible with macOS /bin/bash 3.2 (no timeout(1), no mapfile, no associative arrays).
set -u
# shellcheck source=scripts/lib/mac-devices.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/mac-devices.sh"
cmd="${1:-}"
state="${2:-}"
[ -n "$state" ] || { echo "usage: mac-sweep.sh before|after <state-file>" >&2; exit 2; }
case "$cmd" in
  before)
    if ! md_on; then echo off >"$state"; exit 0; fi
    MD_KEPT=" $(md_booted_sims | md_words)"
    [ "$MD_KEPT" != " " ] || MD_KEPT=""
    md_snapshot
    { echo "sims$MD_KEPT"; echo "emus $MD_KEEP_EMUS"; echo "qemu $MD_KEEP_QEMU"; echo "gui $MD_KEEP_GUI"; } >"$state"
    ;;
  after)
    if ! md_on || [ "$(head -n 1 "$state" 2>/dev/null)" = off ]; then
      echo "devices after cleanup: not checked (not macOS, or KEEP_DEVICES=1)"; exit 0
    fi
    if [ ! -f "$state" ]; then
      md_log "no record of what ran before the action ($state); nothing stopped"
      echo "devices after cleanup: not checked (no record from before the action)"; exit 0
    fi
    while read -r k v; do
      case "$k" in
        sims) MD_KEPT="${v:+ $v}" ;;
        emus) MD_KEEP_EMUS="$v" ;;
        qemu) MD_KEEP_QEMU="$v" ;;
        gui) MD_KEEP_GUI="$v" ;;
      esac
    done <"$state"
    # shellcheck disable=SC2034  # read by md_sweep and md_check_line
    MD_SNAP=1
    md_log "watcher sweep after the action; running before it:${MD_KEPT:- none} (simulators); ${MD_KEEP_EMUS:-none} (emulators); ${MD_KEEP_GUI:-none} (apps)"
    md_sweep
    md_check_line "devices after cleanup" action | tee -a "${LOG:-/dev/null}"
    ;;
  *) echo "usage: mac-sweep.sh before|after <state-file>" >&2; exit 2 ;;
esac
