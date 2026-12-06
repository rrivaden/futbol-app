#!/usr/bin/env bash
# Spike S5 (Wear OS Data Layer, watch -> phone). Run on the Mac.
# Uses a running Wear OS emulator and a running Google Play phone emulator, or starts them headless
# (Wear AVD Wear_OS_XL_Round on port 5580, phone AVD Pixel_3a_API_34 on port 5590; running ones are found by AVD name;
# S5_WEAR_AVD / S5_PHONE_AVD override, S5_WATCH_SERIAL / S5_PHONE_SERIAL pick running devices).
# Emulators are left running afterwards; the script never stops one.
#   1. watch APK: prebuilt/wear-debug.apk, built on the Build_Host (Corretto 21; refresh there with
#      `./gradlew :wear:assembleDebug` and copy wear/build/outputs/apk/debug/wear-debug.apk to prebuilt/);
#      phone APK: built here with `./gradlew :phone:assembleDebug` and the JDK 21 of `java_home -v 21`.
#      Both use applicationId io.github.rrivaden.futbol and android/debug.keystore; apksigner checks
#      that the two signing certificates match.
#   2. pairing: the watch app reports its connected nodes; with none, ends with needs-user and the
#      one-time pairing steps (docs/testing.md, "Spike S5").
#   3. closed: `am force-stop` of the phone app, then the watch puts a 500 KB asset data item at
#      /futbol/match/<id> with setUrgent() and waits for /futbol/ack/<id> from the phone's
#      WearableListenerService (size and SHA-256 checked there).
#   4. only if 3 gets no ack: the same with the phone app opened (tells stopped-state from delivery).
# Results are `S5 RESULT key=value` lines; no node names, accounts or other personal data are logged.
#
# Works from any directory: by hand from a checkout, or from ~/futbol-src when the Mac watcher runs
# it for the Mailbox word spike-s5 (mac-sim.sh --watch --allow-build-actions). The watcher sets
# FUTBOL_RESULT_DIR; results then go there (and are uploaded to the Build_Host).
#
# Exit status: 0 pass, 1 fail or error, 3 a step needs the user (last summary line
# "needs-user: <step>"; do it and run again). Must stay compatible with macOS /bin/bash 3.2.
set -euo pipefail
cd "$(dirname "$0")"
OUT="${FUTBOL_RESULT_DIR:-results/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"
say() { echo "$*" | tee -a "$SUMMARY"; }
die() { say "error: $*"; say "RESULT: FAIL"; exit 1; }
needs_user() { say "needs-user: $*"; exit 3; }
PKG=io.github.rrivaden.futbol
WEAR_AVD="${S5_WEAR_AVD:-Wear_OS_XL_Round}"
PHONE_AVD="${S5_PHONE_AVD:-Pixel_3a_API_34}"
WEAR_PORT=5580
PHONE_PORT=5590
WATCH_APK=prebuilt/wear-debug.apk
PAIR_STEPS="pair the emulators once on the Mac, then send spike-s5 again: (1) Android Studio > Device Manager: if $PHONE_AVD or $WEAR_AVD is running without a window (started headless by a spike), stop it there and start it from Device Manager; (2) on the phone emulator open Play Store, sign in with a Google account and install the 'Google Pixel Watch' app; (3) Device Manager > $WEAR_AVD > the 3-dot menu > Pair Wearable > select $PHONE_AVD > Next, and follow the assistant (it may open the companion app on the phone) until it shows the watch as paired; (4) leave both emulators running"
# --- prerequisites ---
ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
export ANDROID_HOME
[ -d "$ANDROID_HOME/platform-tools" ] && PATH="$ANDROID_HOME/platform-tools:$PATH"
EMU="$ANDROID_HOME/emulator/emulator"
java_major() { "$1/bin/java" -version 2>&1 | sed -n 's/.* version "\([0-9][0-9]*\).*/\1/p' | head -n 1; }
pick_jdk() { # JAVA_HOME if it is 21, else java_home -v 21 (Corretto 21); never Android Studio's JBR 25
  local c
  for c in "${JAVA_HOME:-}" "$(/usr/libexec/java_home -v 21 2>/dev/null || true)"; do
    if [ -n "$c" ] && [ -x "$c/bin/javac" ] && [ "$(java_major "$c")" = 21 ]; then echo "$c"; return 0; fi
  done
  return 1
}
MISSING=""
missing() { MISSING="$MISSING
  - $*"; }
command -v adb >/dev/null || missing "adb not found in $ANDROID_HOME/platform-tools (Android Studio > Settings > Android SDK > SDK Tools: Android SDK Platform-Tools)"
[ -x "$EMU" ] || missing "Android Emulator not installed (Android Studio > Settings > Android SDK > SDK Tools: Android Emulator)"
pick_jdk >/dev/null || missing "no JDK 21: brew install --cask corretto@21 (then /usr/libexec/java_home -v 21 finds it)"
[ -f "$WATCH_APK" ] || missing "$WATCH_APK missing: build it on the Build_Host (./gradlew :wear:assembleDebug) and commit it"
[ -f ../../android/debug.keystore ] || missing "android/debug.keystore missing in the repository"
[ -z "$MISSING" ] || needs_user "on the Mac, then send spike-s5 again:$MISSING"
BT=$(ls -d "$ANDROID_HOME"/build-tools/*/ 2>/dev/null | sort -V | tail -n 1); BT=${BT%/}
# --- devices ---
is_watch() { adb -s "$1" shell getprop ro.build.characteristics 2>/dev/null | tr -d '\r' | grep watch > /dev/null; }
booted() { [ "$(adb -s "$1" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; }
avd_of() { adb -s "$1" emu avd name 2>/dev/null | tr -d '\r' | head -n 1; }
WATCH="${S5_WATCH_SERIAL:-}"; PHONE="${S5_PHONE_SERIAL:-}"
# Running emulators are found by AVD name (serials change when Android Studio restarts them), then
# by device type; a running pair is never stopped or restarted (that can lose the pairing).
DEVS=$(adb devices | tail -n +2 | awk '$2 == "device" {print $1}')
for s in $DEVS; do
  a=$(avd_of "$s")
  say "running device: $s avd=${a:-?}"
  [ "$a" = "$WEAR_AVD" ] && [ -z "$WATCH" ] && WATCH=$s
  [ "$a" = "$PHONE_AVD" ] && [ -z "$PHONE" ] && PHONE=$s
done
for s in $DEVS; do
  [ "$s" = "$WATCH" ] || [ "$s" = "$PHONE" ] && continue
  if is_watch "$s"; then [ -n "$WATCH" ] || WATCH=$s
  else [ -n "$PHONE" ] || PHONE=$s; fi
done
STARTED=""
start_avd() { # avd port: start headless, wait for boot
  local avd=$1 port=$2 s="emulator-$2" i=0
  "$EMU" -list-avds 2>/dev/null | grep -x "$avd" > /dev/null || needs_user "AVD $avd does not exist on the Mac (Android Studio > Device Manager); create it or set S5_WEAR_AVD / S5_PHONE_AVD, then send spike-s5 again"
  say "starting AVD $avd headless on port $port (log: $OUT/emulator-$avd.log)"
  nohup "$EMU" -avd "$avd" -port "$port" -no-window -no-audio -no-boot-anim -no-snapshot-save \
    </dev/null > "$OUT/emulator-$avd.log" 2>&1 &
  while [ $i -lt 160 ] && ! booted "$s"; do sleep 3; i=$((i + 1)); done
  booted "$s" || { tail -n 15 "$OUT/emulator-$avd.log" | tee -a "$SUMMARY"; die "$avd did not boot in 8 min"; }
  say "$avd booted after about $((i * 3)) s"
  STARTED="$STARTED $avd"
}
if [ -z "$WATCH" ]; then start_avd "$WEAR_AVD" "$WEAR_PORT"; WATCH="emulator-$WEAR_PORT"; fi
if [ -z "$PHONE" ]; then start_avd "$PHONE_AVD" "$PHONE_PORT"; PHONE="emulator-$PHONE_PORT"; fi
[ -z "$STARTED" ] || { say "waiting 30 s for Google Play services after boot"; sleep 30; }
is_watch "$WATCH" || die "$WATCH is not a watch device"
is_watch "$PHONE" && die "$PHONE is a watch device, not a phone"
W() { adb -s "$WATCH" "$@"; }
P() { adb -s "$PHONE" "$@"; }
pkg_ver() { "$1" shell dumpsys package "$2" 2>/dev/null | tr -d '\r' | grep -m1 versionName | sed 's/.*versionName=//' || true; }
{
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host: $(uname -sm)"
  echo "emulator: $("$EMU" -version 2>/dev/null | head -n 1)"
  for d in W P; do
    echo "[$d] serial: $([ $d = W ] && echo "$WATCH" || echo "$PHONE")"
    echo "[$d] avd: $($d emu avd name 2>/dev/null | tr -d '\r' | head -n 1)"
    echo "[$d] api: $($d shell getprop ro.build.version.sdk | tr -d '\r')"
    echo "[$d] fingerprint: $($d shell getprop ro.build.fingerprint | tr -d '\r')"
    echo "[$d] gms: $(pkg_ver $d com.google.android.gms)"
  done
  echo "[P] play store: $(pkg_ver P com.android.vending)"
  echo "[P] pixel watch app (com.google.android.apps.wear.companion): $(pkg_ver P com.google.android.apps.wear.companion)"
  echo "[P] wear os app (com.google.android.wearable.app): $(pkg_ver P com.google.android.wearable.app)"
  echo "[P] adb forwards: $(P forward --list | tr -d '\r' | awk '{print $2 "->" $3}' | tr '\n' ' ')"
} > "$OUT/environment.txt" 2>&1
say "S5 Data Layer spike -> $OUT"
say "S5 RESULT watch.serial=$WATCH watch.avd=$(sed -n 's/^\[W\] avd: //p' "$OUT/environment.txt") watch.api=$(sed -n 's/^\[W\] api: //p' "$OUT/environment.txt")"
say "S5 RESULT phone.serial=$PHONE phone.avd=$(sed -n 's/^\[P\] avd: //p' "$OUT/environment.txt") phone.api=$(sed -n 's/^\[P\] api: //p' "$OUT/environment.txt")"
say "S5 RESULT watch.fingerprint=$(sed -n 's/^\[W\] fingerprint: //p' "$OUT/environment.txt") watch.gms=$(sed -n 's/^\[W\] gms: //p' "$OUT/environment.txt")"
say "S5 RESULT phone.fingerprint=$(sed -n 's/^\[P\] fingerprint: //p' "$OUT/environment.txt") phone.gms=$(sed -n 's/^\[P\] gms: //p' "$OUT/environment.txt")"
VENDING=$(pkg_ver P com.android.vending); PIXEL_APP=$(pkg_ver P com.google.android.apps.wear.companion); WEAROS_APP=$(pkg_ver P com.google.android.wearable.app)
COMPANION="${PIXEL_APP:+pixel_watch=$PIXEL_APP}${WEAROS_APP:+ wear_os=$WEAROS_APP}"
say "S5 RESULT phone.play_store=${VENDING:-absent} phone.companion=[${COMPANION:-absent}] started_by_script=${STARTED:- none}"
[ -n "$VENDING" ] || die "$PHONE has no Google Play (com.android.vending); S5 needs a Google Play phone image"
# --- build the phone APK here, compare signing ---
JAVA_HOME="$(pick_jdk)"; export JAVA_HOME
say "jdk: $JAVA_HOME ($("$JAVA_HOME/bin/java" -version 2>&1 | head -n 1))"
echo "sdk.dir=$ANDROID_HOME" > local.properties
say "building :phone (log: $OUT/build.log)"
if ! ./gradlew --no-daemon :phone:assembleDebug > "$OUT/build.log" 2>&1; then
  tail -n 30 "$OUT/build.log" | tee -a "$SUMMARY"; die "phone build failed (see build.log)"
fi
PHONE_APK=phone/build/outputs/apk/debug/phone-debug.apk
cert() { "$BT/apksigner" verify --print-certs "$1" 2>/dev/null | sed -n 's/^Signer #1 certificate SHA-256 digest: //p' | head -n 1; }
perms() { "$BT/aapt2" dump permissions "$1" 2>/dev/null | grep -v '^package:' | sed 's/^uses-permission: name=//' | tr -d "'" | tr '\n' ' ' || true; }
WC=$(cert "$WATCH_APK"); PC=$(cert "$PHONE_APK")
say "S5 RESULT sign.watch_sha256=${WC:-?} sign.phone_sha256=${PC:-?} sign.match=$([ -n "$WC" ] && [ "$WC" = "$PC" ] && echo yes || echo no) (apksigner from $(basename "$BT"))"
WP=$(perms "$WATCH_APK"); PP=$(perms "$PHONE_APK")
say "S5 RESULT perms.watch=[$WP] perms.phone=[$PP] perms.internet_merged=$(case "$WP $PP" in *INTERNET*) echo yes ;; *) echo no ;; esac)"
[ -n "$WC" ] && [ "$WC" = "$PC" ] || die "watch and phone APK signing certificates differ"
# --- install ---
W install -r "$WATCH_APK" > "$OUT/install.txt" 2>&1 || die "watch install failed (see install.txt)"
P install -r "$PHONE_APK" >> "$OUT/install.txt" 2>&1 || die "phone install failed (see install.txt)"
say "installed: watch $WATCH, phone $PHONE"
# --- watch runs: am start SendActivity, wait for <tag>.done ---
watch_run() { # tag mode wait_s: runs SendActivity, copies the S5 lines to <tag>-watch.txt
  local tag=$1 mode=$2 wait=$3 i=0
  W shell input keyevent KEYCODE_WAKEUP > /dev/null 2>&1 || true
  W shell am start -W -n "$PKG/futbol.spike.s5.wear.SendActivity" --es s5mode "$mode" --es s5tag "$tag" --es s5wait "$wait" > "$OUT/$tag-start.txt" 2>&1 || true
  while [ $i -lt $((wait + 90)) ]; do
    W logcat -d -s S5:I > "$OUT/$tag-watch.txt" 2>&1 || true
    grep -q "RESULT $tag.done=" "$OUT/$tag-watch.txt" && break
    sleep 2; i=$((i + 2))
  done
  grep -o 'RESULT .*' "$OUT/$tag-watch.txt" | sed 's/^RESULT /S5 RESULT watch./' | tr -d '\r' | tee -a "$SUMMARY" || true
}
val() { grep -o "RESULT $1=[^ ]*" "$2" 2>/dev/null | head -n 1 | sed "s/^RESULT $1=//" | tr -d '\r' || true; }
# --- pairing ---
say ""
say "== pairing state"
FWD=$(P forward --list | tr -d '\r' | grep -c 'tcp:5601' || true)
say "S5 RESULT pair.phone_forward_5601=$([ "$FWD" -gt 0 ] && echo yes || echo no)"
W logcat -c
watch_run nodes nodes 5
NODES=$(val nodes.connected_nodes "$OUT/nodes-watch.txt")
if [ "${NODES:-0}" = 0 ] && [ -n "$COMPANION" ] && [ "$FWD" = 0 ]; then
  # Paired earlier, but the emulators restarted: the pairing assistant's forward is gone. Restore it
  # (adb forward listens on the Mac's loopback only) and check again.
  say "no connected node and no tcp:5601 forward; restoring it (adb -s $PHONE forward tcp:5601 tcp:5601)"
  P forward tcp:5601 tcp:5601 > /dev/null 2>&1 || true
  sleep 20
  W logcat -c
  watch_run nodes nodes 5
  NODES=$(val nodes.connected_nodes "$OUT/nodes-watch.txt")
fi
say "S5 RESULT pair.connected_nodes=${NODES:-?}"
if [ "${NODES:-0}" = 0 ]; then
  say "watch app sees no connected phone (companion app on the phone: ${COMPANION:-not installed})"
  needs_user "$PAIR_STEPS"
fi
# --- send cases ---
send_case() { # tag: watch puts the data item and waits for the ack; phone S5 lines go to <tag>-phone.txt
  local tag=$1
  W logcat -c; P logcat -c
  watch_run "$tag" send 120
  sleep 3
  P logcat -d -s S5:I > "$OUT/$tag-phone.txt" 2>&1 || true
  grep -o 'RESULT .*' "$OUT/$tag-phone.txt" | sed 's/^RESULT /S5 RESULT /' | tr -d '\r' | tee -a "$SUMMARY" || true
  say "S5 RESULT $tag.phone_pid_after=$(P shell pidof "$PKG" | tr -d '\r' || true)"
}
say ""
say "== case closed: phone app force-stopped before the send"
P shell am force-stop "$PKG"
sleep 2
say "S5 RESULT closed.phone_pid_before=$(P shell pidof "$PKG" | tr -d '\r' || echo none) closed.phone_stopped_state=$(P shell dumpsys package "$PKG" | tr -d '\r' | grep -m1 -o 'stopped=[a-z]*' || echo '?')"
send_case closed
ACK=$(val closed.ack "$OUT/closed-watch.txt")
CAP=$(val closed.capability.reachable "$OUT/closed-watch.txt")
PAYLOAD=$(grep -o 'RESULT closed.ack=received.*' "$OUT/closed-watch.txt" | head -n 1 || true)
OPENED=""
if [ "$ACK" != received ]; then
  say ""
  say "== case opened: phone app process running (activity started, then HOME)"
  P shell am start -W -n "$PKG/futbol.spike.s5.phone.MainActivity" > /dev/null 2>&1 || true
  P shell input keyevent KEYCODE_HOME > /dev/null 2>&1 || true
  sleep 3
  send_case opened
  OPENED=$(val opened.ack "$OUT/opened-watch.txt")
fi
# --- verdict ---
say ""
say "futbol_phone reachable nodes: ${CAP:-?}; ack with the phone app closed: ${ACK:-none}${OPENED:+; ack with the app opened: $OPENED}"
if [ "$ACK" = received ] && echo "$PAYLOAD" | grep -q 'payload=ack size=512000 size_ok=true sha_ok=true' && [ "${CAP:-0}" -ge 1 ]; then
  say "RESULT: pass"
else
  say "RESULT: FAIL (needs futbol_phone reachable and a verified ack with the phone app force-stopped)"
  exit 1
fi
