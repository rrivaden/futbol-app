# Decision 3 C end to end on the paired emulators (task 6.34, Requirements 13.7, 18.3, 18.5,
# 19.1, 19.2, 21.1): selection `d3c` of `scripts/android.sh emu-test`. Host-driven like `sync`
# (scripts/lib/android-sync.sh, whose helpers it uses): `am instrument` runs of
# futbol.wear.e2e.D3cE2eTest on the watch and futbol.phone.e2e.{SettingsLiveE2ETest,FitImportE2ETest}
# on the phone, with adb checks of the watch's settings-pending.json in between.
#   sync-pairing   the paired phone is a connected node of the watch (S5 precondition)
#   d3c-settings   watch app force-stopped (closed); Half Length edited in the phone UI; the push
#                  reaches the closed watch (kept in settings-pending.json); the watch app opened:
#                  the push applies (appliedSeq, nothing pending) and the phone shows the report
#   d3c-pending    demo Match on the watch (background run); the phone pushes a Half Length; it
#                  stays pending during the Match and applies after Discard; the phone shows it
#   d3c-live       demo Match on the watch (background run); the phone's Live screen gets a status
#                  within 12 s and the goal at once; after Back the stream stops within 30 s
#   d3c-fit        FIT_Import through the stubbed picker (phone only)
#   d3c-restore    the Half Length and ET Length found before d3c-settings pushed back and applied
# The emulators are never restarted. macOS /bin/bash 3.2 compatible (no arrays, no timeout).
D3C_WCLS=futbol.wear.e2e.D3cE2eTest
D3C_PCLS=futbol.phone.e2e.SettingsLiveE2ETest
D3C_FCLS=futbol.phone.e2e.FitImportE2ETest
D3C_ORIG_HALF=""
D3C_ORIG_ET=""
watch_pending() { wadb shell run-as "$PKG" cat files/settings-pending.json 2>/dev/null | tr -d '\r'; }
pending_has() { watch_pending | grep -F "$1" >/dev/null; }
# applied_seq <seq>: the watch applied push <seq> (appliedSeq = seq, nothing pending).
applied_seq() { pending_has "\"appliedSeq\":$1" && pending_has '"push":null'; }
# presult <name> <key>: value of `E2E RESULT d3c.<key>=` in the phone log of run <name>.
presult() { { sed -n "s/.*E2E RESULT d3c\.$2=\([^ ]*\).*/\1/p" "$RD/$1-phone-logcat.txt" 2>/dev/null || true; } | tail -n 1; }
# wresult <name> <key>: value of `EMU RESULT d3c.<key>=` in the watch log of run <name>.
wresult() { { sed -n "s/.*EMU RESULT d3c\.$2=\([^ ]*\).*/\1/p" "$RD/$1-logcat.txt" 2>/dev/null || true; } | tail -n 1; }
# d3c_phone <name> <method> [-e pairs]: one SettingsLiveE2ETest method on the phone (log cleared first).
d3c_phone() {
  local name="$1" m="$2"
  shift 2
  padb logcat -c >/dev/null 2>&1 || true
  phone_instrument "$name" "$D3C_PCLS#$m" -e futbolD3c 1 ${1+"$@"}
}
watch_started() { wadb logcat -d -s FutbolEmu:I 2>/dev/null | grep 'EMU RESULT d3c.match=started' >/dev/null; }
# d3c_watch_bg <name> <method>: starts one D3cE2eTest method on the watch in the background
# (D3C_WPID) and waits until its demo Match runs. False when it did not start within 90 s.
d3c_watch_bg() {
  wadb logcat -c >/dev/null 2>&1 || true
  INSTR_LIMIT=420 instrument "$1" "$D3C_WCLS#$2" -e futbolE2e 1 &
  D3C_WPID=$!
  sleep 3
  wait_until 90 watch_started
}
# d3c_watch_wait: waits for the background watch run; true when it passed.
d3c_watch_wait() { wait "$D3C_WPID"; }
ph_d3c_settings() {
  local seq v
  phase d3c-settings
  wadb shell am force-stop "$PKG" >>"$LOG" 2>&1 || true
  say "  watch app force-stopped (Wear_App closed)"
  d3c_phone d3c-edit editHalfLength || { fail_phase "phone: Half Length edit not pending"; return 1; }
  seq="$(presult d3c-edit seq)"; v="$(presult d3c-edit half)"
  D3C_ORIG_HALF="$(presult d3c-edit orig_half)"; D3C_ORIG_ET="$(presult d3c-edit orig_et)"
  echo "  d3c-settings.half=$v seq=$seq orig_half=$D3C_ORIG_HALF orig_et=$D3C_ORIG_ET" >>"$RD/phases.txt"
  [ -n "$seq" ] && [ -n "$v" ] || { fail_phase "no seq or half in the phone log"; return 1; }
  say "  phone pushed Half Length $v (seq $seq; shown before: $D3C_ORIG_HALF, ET $D3C_ORIG_ET)"
  if ! wait_until 90 pending_has "$seq"; then fail_phase "push $seq not in the closed watch's settings-pending.json within 90 s ($(watch_pending))"; return 1; fi
  say "  closed watch kept push $seq after about $WAITED s (not applied: $(watch_pending | cut -c1-60))"
  wadb shell am start -W -n "$MAIN_ACT" >>"$LOG" 2>&1 || true
  say "  watch app opened"
  if ! wait_until 30 applied_seq "$seq"; then fail_phase "push $seq not applied 30 s after opening the watch app ($(watch_pending))"; return 1; fi
  say "  watch applied push $seq after about $WAITED s"
  d3c_phone d3c-report reportShown -e futbolHalf "$v" -e futbolSeq "$seq" || { wadb shell input keyevent KEYCODE_HOME >>"$LOG" 2>&1 || true; fail_phase "phone: report not shown"; return 1; }
  say "  phone shows the report: Half Length $(presult d3c-report report_half), appliedSeq $(presult d3c-report report_seq) after $(presult d3c-report report_ms) ms"
  wadb shell input keyevent KEYCODE_HOME >>"$LOG" 2>&1 || true
  phase_ok
}
ph_d3c_pending() {
  local seq v wok=0
  phase d3c-pending
  d3c_watch_bg d3c-pending-watch pushDuringMatch || { wait "$D3C_WPID" || true; fail_phase "watch: demo Match not started within 90 s"; return 1; }
  say "  demo Match running on the watch"
  if ! d3c_phone d3c-pending-edit editHalfLength; then wait "$D3C_WPID" || true; fail_phase "phone: Half Length edit not pending"; return 1; fi
  seq="$(presult d3c-pending-edit seq)"; v="$(presult d3c-pending-edit half)"
  say "  phone pushed Half Length $v (seq $seq) during the Match"
  d3c_watch_wait || wok=1
  echo "  d3c-pending.half=$v seq=$seq watch_seq=$(wresult d3c-pending-watch pending_seq) held_ms=$(wresult d3c-pending-watch held_ms) applied=$(wresult d3c-pending-watch applied_after)" >>"$RD/phases.txt"
  [ "$wok" = 0 ] || { fail_phase "watch: push not held during the Match or not applied after Discard"; return 1; }
  say "  watch held push $(wresult d3c-pending-watch pending_seq) for $(wresult d3c-pending-watch held_ms) ms during the Match; applied after Discard"
  d3c_phone d3c-pending-report reportShown -e futbolHalf "$v" -e futbolSeq "$seq" || { fail_phase "phone: report after Discard not shown"; return 1; }
  phase_ok
}
ph_d3c_live() {
  local wok=0 first goal shown close last lag stop n
  phase d3c-live
  d3c_watch_bg d3c-live-watch liveDuringMatch || { wait "$D3C_WPID" || true; fail_phase "watch: demo Match not started within 90 s"; return 1; }
  say "  demo Match running on the watch"
  if ! d3c_phone d3c-live-phone liveView; then wait "$D3C_WPID" || true; fail_phase "phone: live view (status within 12 s, goal)"; return 1; fi
  d3c_watch_wait || wok=1
  first="$(presult d3c-live-phone first_status_ms)"; shown="$(presult d3c-live-phone goal_shown_epoch)"
  close="$(presult d3c-live-phone close_epoch)"; goal="$(wresult d3c-live-watch goal_epoch)"
  last="$(wresult d3c-live-watch last_send_epoch)"
  echo "  d3c-live.first_status_ms=$first watch_first_send_ms=$(wresult d3c-live-watch first_send_ms) goal_send_ms=$(wresult d3c-live-watch goal_send_ms) close_msg=$(wresult d3c-live-watch close_msg_epoch)" >>"$RD/phases.txt"
  [ "$wok" = 0 ] || { fail_phase "watch: first status, goal send or stream stop failed"; return 1; }
  case "$goal$shown$close$last" in *[!0-9]*|"") fail_phase "missing epochs (goal=$goal shown=$shown close=$close last=$last)"; return 1 ;; esac
  lag=$((shown - goal)); stop=$((last - close))
  echo "  d3c-live.goal_lag_ms=$lag stop_after_close_ms=$stop" >>"$RD/phases.txt"
  say "  first status after $first ms; goal shown $lag ms after it was scored (watch send $(wresult d3c-live-watch goal_send_ms) ms); last status $stop ms after the close"
  # Emulator clocks follow the Mac's; 5 s covers skew and the UI poll, well under the 10 s cadence.
  [ "$lag" -le 5000 ] || { fail_phase "goal shown $lag ms after it was scored (not at once)"; return 1; }
  [ "$stop" -le 30000 ] || { fail_phase "stream went on $stop ms after the screen closed (more than 30 s)"; return 1; }
  # First status, goal and at least one 10 s cadence status while the screen was open.
  n="$(wresult d3c-live-watch sends_before_close)"
  case "$n" in *[!0-9]*|"") fail_phase "no close message seen on the watch (sends before close: $n)"; return 1 ;; esac
  [ "$n" -ge 3 ] || { fail_phase "only $n statuses before the close (no 10 s cadence)"; return 1; }
  say "  $n statuses sent while the screen was open"
  phase_ok
}
ph_d3c_fit() {
  phase d3c-fit
  padb logcat -c >/dev/null 2>&1 || true
  phone_instrument d3c-fit "$D3C_FCLS" || { fail_phase "FIT import through the stubbed picker"; return 1; }
  phase_ok
}
ph_d3c_restore() {
  local seq
  phase d3c-restore
  case "$D3C_ORIG_HALF$D3C_ORIG_ET" in *[!0-9]*|"") say "  no original values from d3c-settings; nothing to restore"; phase_ok; return 0 ;; esac
  d3c_phone d3c-restore restore -e futbolHalf "$D3C_ORIG_HALF" -e futbolEt "$D3C_ORIG_ET" || { fail_phase "phone: restore push"; return 1; }
  seq="$(presult d3c-restore seq)"
  wadb shell am start -W -n "$MAIN_ACT" >>"$LOG" 2>&1 || true
  if ! wait_until 90 applied_seq "$seq"; then wadb shell input keyevent KEYCODE_HOME >>"$LOG" 2>&1 || true; fail_phase "restore push $seq not applied ($(watch_pending))"; return 1; fi
  wadb shell input keyevent KEYCODE_HOME >>"$LOG" 2>&1 || true
  say "  watch settings back to Half Length $D3C_ORIG_HALF, ET Length $D3C_ORIG_ET (seq $seq)"
  phase_ok
}
run_d3c() {
  local p
  : >"$RD/phases.txt"
  step "d3c: watch $WATCH ($(avd_of "$WATCH")), phone $PHONE ($(avd_of "$PHONE"))"
  install_wear
  step "installing :phone debug and androidTest APKs on $PHONE"
  ANDROID_SERIAL="$PHONE" gradle_or_die "emu-test install phone" :phone:installDebug :phone:installDebugAndroidTest
  for p in $HC_PERMS; do padb shell pm grant "$PKG" "$p" >>"$LOG" 2>&1 || say "  warning: pm grant $p failed on the phone"; done
  # android.sh runs with set -e: every phase is guarded; d3c-fit needs no watch.
  if ph_sync_pairing; then
    ph_d3c_settings || true
    ph_d3c_pending || true
    ph_d3c_live || true
  fi
  ph_d3c_fit || true
  ph_d3c_restore || true
  wadb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true
  padb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true
  rm -f "$RD/.flog" "$RD/.clocks"
  cp "$RD/phases.txt" "$RD/emu-test-phases.txt" 2>/dev/null || true
}
