# Paired-emulator sync end to end (task 6.7, design "Sync end to end"): selection `sync` of
# `scripts/android.sh emu-test`. Host-driven like the recovery phases: `am instrument` runs of
# futbol.wear.e2e.SyncE2eTest on the watch and futbol.phone.sync.SyncedRecordCheckTest on the
# phone, with adb checks of both app stores in between (debug builds: `run-as`).
#   sync-pairing    the paired phone is a connected node of the watch (S5 precondition)
#   sync-save       demo Match saved on the watch, phone app force-stopped: the phone stores it,
#                   acks, the watch outbox clears, Health Connect state `written` and the session
#                   readable from Health Connect
#   sync-duplicate  the acked record re-put with the same id (lost ack): the phone logs a
#                   duplicate, re-acks, and the watch outbox clears again
#   sync-phone-off  the phone's adb forward to tcp:5601 removed, its Play services process
#                   force-stopped and the watch put in airplane mode (else Wi-Fi and data off;
#                   the emulators are not restarted); once the watch reports no connected phone
#                   node (else SKIP, real-device checklist), a second demo Match is saved and
#                   must not arrive within 45 s; the network and forward are restored, and the
#                   record must arrive (passively, else after a PreMatch re-send trigger) and be acked
# The emulators are never restarted here, and the watch network and the forward are restored on
# every exit path (sync_restore_forward, called from android.sh's on_exit).
# Sourced by scripts/android.sh after its helpers (wadb, instrument, phase, ...); macOS
# /bin/bash 3.2 compatible (no arrays, no timeout).
HC_PERMS="android.permission.health.WRITE_EXERCISE android.permission.health.WRITE_EXERCISE_ROUTE android.permission.health.WRITE_HEART_RATE android.permission.health.WRITE_SPEED android.permission.health.WRITE_DISTANCE android.permission.health.WRITE_TOTAL_CALORIES_BURNED"
E2E_CLS=futbol.wear.e2e.SyncE2eTest
PHONE_CHECK_CLS=futbol.phone.sync.SyncedRecordCheckTest
GMS=com.google.android.gms
SYNC_ID=""
SYNC_FWD_REMOVED="" # local specs (tcp:N) removed by sync-phone-off and not yet restored
SYNC_WATCH_OFF=""   # airplane | radios: how sync-phone-off cut the watch's network, until restored
padb() { adb -s "$PHONE" "$@"; }
phone_has() { padb shell run-as "$PKG" ls files/matches 2>/dev/null | tr -d '\r' | grep -x "$1.json" >/dev/null; }
phone_health() { padb shell run-as "$PKG" cat "files/matches/$1.health" 2>/dev/null | tr -d '\r' | head -n 1; }
watch_has() { wadb shell run-as "$PKG" ls files/outbox 2>/dev/null | tr -d '\r' | grep -x "$1.json" >/dev/null; }
watch_gone() { ! watch_has "$1"; }
watch_state() { wadb shell run-as "$PKG" cat "files/outbox/$1.state" 2>/dev/null | tr -d '\r' | head -n 1; }
health_written() { [ "$(phone_health "$1")" = written ]; }
# wait_until <secs> <command...>: runs the command every 2 s until it succeeds; true if it did.
# Sets WAITED to the seconds waited.
wait_until() {
  local secs="$1"
  shift
  WAITED=0
  while [ "$WAITED" -lt "$secs" ]; do
    if "$@"; then return 0; fi
    sleep 2; WAITED=$((WAITED + 2))
  done
  "$@"
}
plog() { padb logcat -d -v time 2>/dev/null | tr -d '\r' | grep -E 'Futbol\.|FutbolE2e|AndroidRuntime' >"$RD/$1-phone-logcat.txt" || true; }
# e2e <name> <method> [am instrument -e pairs]: one SyncE2eTest method on the watch.
e2e() {
  local name="$1" m="$2"
  shift 2
  instrument "$name" "$E2E_CLS#$m" -e futbolE2e 1 ${1+"$@"}
}
e2e_id() { { sed -n 's/.*EMU RESULT sync\.id=\([0-9a-f-]*\).*/\1/p' "$RD/$1-logcat.txt" 2>/dev/null || true; } | tail -n 1; }
# phone_instrument <name> <class> [options]: one `am instrument` run on the phone; true on OK.
phone_instrument() {
  local name="$1" cls="$2"
  shift 2
  md_tmo 300 adb -s "$PHONE" shell am instrument -w -r ${1+"$@"} -e class "$cls" "$TEST_PKG/$RUNNER" \
    >"$RD/$name-instrument.raw" 2>&1 || true
  tr -d '\r' <"$RD/$name-instrument.raw" >"$RD/$name-instrument.txt"; rm -f "$RD/$name-instrument.raw"
  plog "$name"
  grep -o 'E2E RESULT .*' "$RD/$name-phone-logcat.txt" | sed 's/^E2E RESULT /  phone./' | tee -a "$RD/phases.txt" >>"$SUMMARY_OR_NULL" || true
  if grep -q '^OK (' "$RD/$name-instrument.txt" && ! grep -q 'INSTRUMENTATION_STATUS_CODE: -2' "$RD/$name-instrument.txt"; then
    step "$name: $(grep '^OK (' "$RD/$name-instrument.txt" | head -n 1)"
    return 0
  fi
  step "$name: FAILED ($(grep -m1 -E '^Tests run|INSTRUMENTATION_FAILED|shortMsg|Process crashed' "$RD/$name-instrument.txt" || echo 'no summary'))"
  grep -E 'AssertionError|Exception' "$RD/$name-instrument.txt" | head -n 4 | sed 's/^/  /' | while read -r l; do say "$l"; done
  return 1
}
# phone_forwards: local specs of the adb forwards from the Mac to the phone's tcp:5601.
phone_forwards() { adb forward --list 2>/dev/null | tr -d '\r' | awk -v s="$PHONE" '$1 == s && $3 == "tcp:5601" {print $2}'; }
watch_airplane() { wadb shell settings get global airplane_mode_on 2>/dev/null | tr -d '\r' | head -n 1; }
# watch_cut_radio: cuts the watch emulator's network so the open TCP connection to the phone
# (watch -> 10.0.2.2:5601 -> adb forward -> phone) drops. Airplane mode first; if the shell
# cannot set it, Wi-Fi and mobile data off. Sets SYNC_WATCH_OFF for sync_restore_forward.
watch_cut_radio() {
  if [ "$(watch_airplane)" = 1 ]; then say "  warning: watch already in airplane mode before the phase (left as is)"; return 0; fi
  wadb shell cmd connectivity airplane-mode enable >>"$LOG" 2>&1 || true
  if [ "$(watch_airplane)" = 1 ]; then
    SYNC_WATCH_OFF=airplane; say "  watch $WATCH in airplane mode (cmd connectivity airplane-mode enable)"; return 0
  fi
  SYNC_WATCH_OFF=radios
  wadb shell svc wifi disable >>"$LOG" 2>&1 || true
  wadb shell svc data disable >>"$LOG" 2>&1 || true
  say "  airplane mode not settable by shell on $WATCH; Wi-Fi and mobile data disabled (svc wifi/data disable)"
}
# watch_restore_radio: undoes watch_cut_radio (called from sync_restore_forward, every exit path).
watch_restore_radio() {
  case "$SYNC_WATCH_OFF" in
    airplane) wadb shell cmd connectivity airplane-mode disable >>"$LOG" 2>&1 || say "warning: could not leave airplane mode on $WATCH"
              say "  watch $WATCH out of airplane mode" ;;
    radios) wadb shell svc wifi enable >>"$LOG" 2>&1 || say "warning: could not enable Wi-Fi on $WATCH"
            wadb shell svc data enable >>"$LOG" 2>&1 || say "warning: could not enable mobile data on $WATCH"
            say "  watch $WATCH Wi-Fi and mobile data enabled again" ;;
  esac
  SYNC_WATCH_OFF=""
}
sync_restore_forward() {
  local f
  watch_restore_radio
  [ -n "$SYNC_FWD_REMOVED" ] || return 0
  for f in $SYNC_FWD_REMOVED; do adb -s "$PHONE" forward "$f" tcp:5601 >>"$LOG" 2>&1 || say "warning: could not restore adb forward $f -> tcp:5601 on $PHONE"; done
  say "  restored adb forward$(for f in $SYNC_FWD_REMOVED; do printf ' %s' "$f"; done) -> tcp:5601 on $PHONE"
  SYNC_FWD_REMOVED=""
}
# health_or_retry <id>: Health Connect state `written`, from the listener's write (60 s) or else
# from the foreground retry (plan D6) after opening the phone app (60 s). Sets HEALTH_PATH.
health_or_retry() {
  HEALTH_PATH=listener
  wait_until 60 health_written "$1" && return 0
  say "  Health Connect state '$(phone_health "$1")' after 60 s; opening the phone app (foreground retry)"
  HEALTH_PATH=foreground-retry
  padb shell am start -W -n "$PKG/futbol.phone.MainActivity" >>"$LOG" 2>&1 || true
  wait_until 60 health_written "$1"
}
ph_sync_pairing() {
  phase sync-pairing
  if [ -z "$(phone_forwards)" ]; then
    # As run-s5.sh: after an emulator restart Android Studio re-pairs, but the forward may be gone.
    say "  no adb forward to tcp:5601 on $PHONE; adding tcp:5601 -> tcp:5601 (loopback, as run-s5.sh)"
    padb forward tcp:5601 tcp:5601 >>"$LOG" 2>&1 || true
  fi
  say "  forwards to the phone's tcp:5601: $(phone_forwards | tr '\n' ' ')"
  e2e sync-pairing phoneConnected || { fail_phase "the watch sees no connected phone node (repeat the one-time pairing, docs/testing.md S5)"; return 1; }
  phase_ok
}
ph_sync_save() {
  local id short
  phase sync-save
  padb logcat -c >/dev/null 2>&1 || true
  padb shell am force-stop "$PKG" >>"$LOG" 2>&1 || true
  say "  phone app force-stopped (stopped state, as S5 'closed')"
  e2e sync-save saveDemoMatch || { fail_phase "watch: demo Match not saved or not put"; return 1; }
  id="$(e2e_id sync-save)"; short="$(printf '%s' "$id" | cut -c1-8)"
  [ -n "$id" ] || { fail_phase "no sync.id in the watch log"; return 1; }
  if ! wait_until 120 phone_has "$id"; then plog sync-save; fail_phase "$short not in the phone store within 120 s (watch state $(watch_state "$id"))"; return 1; fi
  say "  phone stored $short after about $WAITED s"
  if ! wait_until 60 watch_gone "$id"; then plog sync-save; fail_phase "watch outbox still holds $short 60 s after the phone stored it (state $(watch_state "$id"))"; return 1; fi
  say "  watch outbox cleared (ack) after about $WAITED s more"
  plog sync-save
  grep "Futbol\.Intake.*stored $short" "$RD/sync-save-phone-logcat.txt" >/dev/null || say "  note: no 'stored $short' line in the phone log"
  if ! health_or_retry "$id"; then fail_phase "Health Connect state '$(phone_health "$id")', not written"; return 1; fi
  say "  Health Connect state written ($HEALTH_PATH)"
  echo "  sync-save.id=$id health=$HEALTH_PATH" >>"$RD/phases.txt"
  phone_instrument sync-check "$PHONE_CHECK_CLS" -e futbolMatchId "$id" || { fail_phase "phone check (store, validator, Health Connect read)"; return 1; }
  SYNC_ID="$id"
  phase_ok
}
ph_sync_duplicate() {
  local short
  phase sync-duplicate
  [ -n "$SYNC_ID" ] || { fail_phase "no record from sync-save"; return 1; }
  short="$(printf '%s' "$SYNC_ID" | cut -c1-8)"
  padb logcat -c >/dev/null 2>&1 || true
  e2e sync-duplicate resendAcked -e futbolMatchId "$SYNC_ID" || { plog sync-duplicate; fail_phase "re-put of the acked record not re-acked"; return 1; }
  plog sync-duplicate
  grep "Futbol\.Intake.*duplicate $short" "$RD/sync-duplicate-phone-logcat.txt" >/dev/null \
    || { fail_phase "no 'duplicate $short' line on the phone"; return 1; }
  say "  phone took the duplicate path for $short and re-acked; watch outbox cleared"
  phase_ok
}
ph_sync_phone_off() {
  local id short f m
  phase sync-phone-off
  SYNC_FWD_REMOVED="$(phone_forwards | tr '\n' ' ')"
  [ -n "$(printf '%s' "$SYNC_FWD_REMOVED" | tr -d ' ')" ] || { SYNC_FWD_REMOVED=""; fail_phase "no adb forward to the phone's tcp:5601 to remove"; return 1; }
  for f in $SYNC_FWD_REMOVED; do padb forward --remove "$f" >>"$LOG" 2>&1 || true; done
  # Removing the forward stops new connections only: the established one survived it (request
  # 20261213-202705-c27bf3b0), so the watch's network is cut too (airplane mode, else Wi-Fi and
  # data off); adb to the emulator does not use it. Play services and the phone app are
  # force-stopped as before (they restart on demand; the emulators keep running).
  padb shell am force-stop "$GMS" >>"$LOG" 2>&1 || true
  padb shell am force-stop "$PKG" >>"$LOG" 2>&1 || true
  watch_cut_radio
  m="forward-removed+gms-stopped+watch-${SYNC_WATCH_OFF:-unchanged}"
  echo "  sync-phone-off.method=$m" >>"$RD/phases.txt"
  say "  disconnecting: removed adb forward(s)$(printf ' %s' $SYNC_FWD_REMOVED) -> tcp:5601, force-stopped $GMS and the phone app"
  if ! e2e sync-off-nodes phoneDisconnected; then
    sync_restore_forward
    step "  SKIP: disconnect not possible on emulators (real-device checklist): the watch still saw a phone node after 60 s (method $m)"
    echo "SKIP sync-phone-off: disconnect not possible on emulators (real-device checklist)" >>"$RD/phases.txt"
    return 0
  fi
  say "  watch reports no connected phone node"
  padb logcat -c >/dev/null 2>&1 || true
  e2e sync-off-save saveDemoMatch || { sync_restore_forward; fail_phase "watch: demo Match not saved while disconnected"; return 1; }
  id="$(e2e_id sync-off-save)"; short="$(printf '%s' "$id" | cut -c1-8)"
  [ -n "$id" ] || { sync_restore_forward; fail_phase "no sync.id in the watch log"; return 1; }
  if wait_until 45 phone_has "$id"; then
    sync_restore_forward
    fail_phase "disconnect did not hold: $short reached the phone after about $WAITED s (method ineffective; real-device checklist)"
    return 1
  fi
  say "  $short not on the phone after 45 s disconnected (watch state $(watch_state "$id"))"
  echo "  sync-phone-off.offline=45s watch_state=$(watch_state "$id")" >>"$RD/phases.txt"
  sync_restore_forward
  if wait_until 150 phone_has "$id"; then
    say "  delivered after reconnect, no trigger, about $WAITED s"; echo "  sync-phone-off.delivery=passive ${WAITED}s" >>"$RD/phases.txt"
  else
    say "  not delivered 150 s after reconnect; opening the phone app (binds Play services) and the watch app (PreMatch re-send trigger)"
    padb shell am start -W -n "$PKG/futbol.phone.MainActivity" >>"$LOG" 2>&1 || true
    wadb shell am start -W -n "$MAIN_ACT" >>"$LOG" 2>&1 || true
    if ! wait_until 120 phone_has "$id"; then plog sync-phone-off; fail_phase "$short not delivered after reconnect (state $(watch_state "$id"))"; return 1; fi
    say "  delivered after the PreMatch trigger, about $WAITED s"; echo "  sync-phone-off.delivery=prematch-trigger ${WAITED}s" >>"$RD/phases.txt"
    wadb shell input keyevent KEYCODE_HOME >>"$LOG" 2>&1 || true
  fi
  if ! wait_until 60 watch_gone "$id"; then plog sync-phone-off; fail_phase "watch outbox still holds $short after delivery (state $(watch_state "$id"))"; return 1; fi
  plog sync-phone-off
  say "  watch outbox cleared (ack)"
  if ! health_or_retry "$id"; then fail_phase "Health Connect state '$(phone_health "$id")', not written"; return 1; fi
  say "  Health Connect state written ($HEALTH_PATH)"
  echo "  sync-phone-off.id=$id health=$HEALTH_PATH" >>"$RD/phases.txt"
  phase_ok
}
run_sync() {
  local p
  : >"$RD/phases.txt"
  step "sync: watch $WATCH ($(avd_of "$WATCH")), phone $PHONE ($(avd_of "$PHONE"))"
  install_wear
  step "installing :phone debug and androidTest APKs on $PHONE"
  ANDROID_SERIAL="$PHONE" gradle_or_die "emu-test install phone" :phone:installDebug :phone:installDebugAndroidTest
  for p in $HC_PERMS; do padb shell pm grant "$PKG" "$p" >>"$LOG" 2>&1 || say "  warning: pm grant $p failed on the phone"; done
  # android.sh runs with set -e: a phase returns 1 on failure (after fail_phase), so each call
  # is guarded; sync-duplicate needs sync-save's record and checks SYNC_ID itself.
  if ph_sync_pairing; then
    ph_sync_save || true
    ph_sync_duplicate || true
    ph_sync_phone_off || true
  fi
  sync_restore_forward
  wadb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true
  padb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true
  rm -f "$RD/.flog" "$RD/.clocks"
  cp "$RD/phases.txt" "$RD/emu-test-phases.txt" 2>/dev/null || true
}
