#!/usr/bin/env bash
# Spike S4 (Wear OS emulator, Health Services, restart after process death). Run on the Mac.
# Finds a running Wear OS arm64 emulator, or starts (or first creates) one headless from the
# installed Wear system image with the highest API level
# ($ANDROID_HOME/system-images/android-*/android-wear*/arm64-v8a; S4_WEAR_IMAGE overrides it,
# as an sdkmanager package "system-images;android-37;android-wear;arm64-v8a" or that path),
# builds the throwaway Wear app with JDK 21, and then:
#   1. probe:   per permission set (none, BODY_SENSORS, health.READ_HEART_RATE, ACTIVITY_RECOGNITION,
#               ACCESS_FINE_LOCATION)
#               starts a SOCCER exercise with one data type at a time (S4ProbeTest);
#   2. data:    with every permission granted, Health Connect status, SOCCER capabilities,
#               first arrival per data type with emulator synthetic data, KEYCODE_STEM_1 (S4DataTest);
#               if the five types do not all arrive within 30 s, retries once with the legacy
#               synthetic providers broadcast (whs.USE_SYNTHETIC_PROVIDERS);
#   3. restart: starts the exercise from the activity, goes HOME, kills the process with
#               `adb root` + `kill -9` (or `am crash` if root is unavailable) and records the
#               START_STICKY restart's startForeground(health) outcome.
# Results are `S4 RESULT key=value` logcat lines; no heart rate value or coordinate is logged.
#
#   ./run-s4.sh                      build with ./gradlew (JDK 21), then run everything
#   APK_DIR=/path ./run-s4.sh        skip the build; APK_DIR holds app-debug.apk and app-debug-androidTest.apk
#   (no JDK 21 on the Mac and prebuilt/ holds both APKs: they are used, as with APK_DIR=prebuilt;
#    refresh them on the Build_Host after a source change: ./gradlew assembleDebug assembleDebugAndroidTest)
#   S4_WEAR_IMAGE="system-images;android-37;android-wear;arm64-v8a" ...  use this installed image
#   S4_SERIAL=emulator-5580 ...      use this Wear emulator (default: the first running watch device,
#                                    else start one on port 5580)
#
# Works from any directory: by hand from a checkout, or from ~/futbol-src when the Mac watcher runs
# it for the Mailbox word spike-s4 (mac-sim.sh --watch --allow-build-actions). The watcher sets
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
PKG=io.github.rrivaden.futbol.spike.s4
RUNNER=androidx.test.runner.AndroidJUnitRunner
WEAR_PORT=5580
HR_PERM=android.permission.health.READ_HEART_RATE
PERMS_ALL="android.permission.BODY_SENSORS $HR_PERM android.permission.ACTIVITY_RECOGNITION android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION"

# --- JDK 21 ---
java_major() { "$1/bin/java" -version 2>&1 | sed -n 's/.* version "\([0-9][0-9]*\).*/\1/p' | head -n 1; }
pick_jdk() {
  local c
  for c in "${JAVA_HOME:-}" \
           "/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
           "$HOME/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
           "$(/usr/libexec/java_home -v 21 2>/dev/null || true)"; do
    if [ -n "$c" ] && [ -x "$c/bin/javac" ] && [ "$(java_major "$c")" = 21 ]; then
      echo "$c"; return 0
    fi
  done
  return 1
}

# --- prerequisites: collect everything missing into one needs-user message ---
ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
export ANDROID_HOME
[ -d "$ANDROID_HOME/platform-tools" ] && PATH="$ANDROID_HOME/platform-tools:$PATH"
AVD_HOME="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
EMU="$ANDROID_HOME/emulator/emulator"
MISSING=""
missing() { MISSING="$MISSING
  - $*"; }
STUDIO="/Applications/Android Studio.app"
[ -d "$STUDIO" ] || [ -d "$HOME/Applications/Android Studio.app" ] \
  || missing "Android Studio is not in /Applications: install it from https://developer.android.com/studio, open it once and finish the setup wizard"
command -v adb >/dev/null \
  || missing "adb not found in $ANDROID_HOME/platform-tools: Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Tools tab: check 'Android SDK Platform-Tools', Apply"
[ -x "$EMU" ] \
  || missing "Android Emulator not installed: Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Tools tab: check 'Android Emulator', Apply"
if [ -z "${APK_DIR:-}" ] && ! pick_jdk >/dev/null && [ -f prebuilt/app-debug.apk ] && [ -f prebuilt/app-debug-androidTest.apk ]; then
  # No JDK 21 on the Mac: use the APKs built on the Build_Host (Corretto 21, Java 17 bytecode).
  JBR="$STUDIO/Contents/jbr/Contents/Home"
  say "no JDK 21 on the Mac (Android Studio JBR: $([ -x "$JBR/bin/java" ] && "$JBR/bin/java" -version 2>&1 | head -n 1 || echo none)); using the Build_Host APKs in prebuilt/"
  APK_DIR=prebuilt
fi
if [ -z "${APK_DIR:-}" ]; then
  pick_jdk >/dev/null \
    || missing "no JDK 21: Android Studio's bundled JBR 21 is used ('$STUDIO/Contents/jbr'); install Android Studio, or Corretto 21, or set JAVA_HOME to a JDK 21"
  [ -d "$ANDROID_HOME/platforms/android-37.1" ] || [ -f "$ANDROID_HOME/licenses/android-sdk-license" ] \
    || missing "SDK platform 37.1 missing and no accepted SDK license for Gradle to fetch it: SDK Manager > SDK Platforms tab: check 'Show Package Details', under Android 37 check 'Android SDK Platform 37.1', Apply"
fi
[ -z "$MISSING" ] || needs_user "on the Mac, then send spike-s4 again:$MISSING"

# --- Wear device ---
is_watch() { adb -s "$1" shell getprop ro.build.characteristics 2>/dev/null | tr -d '\r' | grep watch > /dev/null; }
SERIAL="${S4_SERIAL:-}"
if [ -z "$SERIAL" ]; then
  for s in $(adb devices | tail -n +2 | awk '$2 == "device" {print $1}'); do
    if is_watch "$s"; then SERIAL="$s"; say "using running watch device $s"; break; fi
  done
fi
# --- Wear system image: the installed arm64 Wear image with the highest API level, or S4_WEAR_IMAGE ---
list_wear_images() { # one line per installed image: "<sortkey> <api> <path relative to ANDROID_HOME>"
  local d rel plat v maj min
  for d in "$ANDROID_HOME"/system-images/android-*/android-wear*/arm64-v8a; do
    [ -d "$d" ] || continue
    [ -f "$d/system.img" ] || [ -f "$d/source.properties" ] || continue
    rel=${d#"$ANDROID_HOME"/}
    plat=$(basename "$(dirname "$(dirname "$d")")")
    v=${plat#android-}
    case "$v" in ''|*[!0-9.]*) # codename directory: take the API level from source.properties
      v=$(sed -n 's/^AndroidVersion\.ApiLevel=//p' "$d/source.properties" 2>/dev/null | tr -d '\r' | head -n 1) ;;
    esac
    case "$v" in ''|*[!0-9.]*) v=0 ;; esac
    maj=${v%%.*}; min=0
    case "$v" in *.*) min=${v#*.}; min=${min%%.*}; [ -n "$min" ] || min=0 ;; esac
    echo "$((maj * 100 + min)) $v $rel"
  done
}
WEAR_IMAGES=$(list_wear_images)
WEAR_LINE=""
if [ -n "${S4_WEAR_IMAGE:-}" ]; then
  want=$(echo "$S4_WEAR_IMAGE" | tr ';' '/'); want=${want%/}; want=${want#"$ANDROID_HOME"/}
  WEAR_LINE=$(echo "$WEAR_IMAGES" | awk -v r="$want" '$3 == r' | head -n 1)
  [ -n "$WEAR_LINE" ] || [ -n "$SERIAL" ] || needs_user "S4_WEAR_IMAGE=$S4_WEAR_IMAGE is not an installed arm64 Wear system image. Installed: $(echo "$WEAR_IMAGES" | awk '{print $3}' | tr '\n' ' ')(none means no image). Unset S4_WEAR_IMAGE or install that image, then send spike-s4 again"
else
  WEAR_LINE=$(echo "$WEAR_IMAGES" | sort -n -r | head -n 1)
fi
WEAR_API=""; WEAR_IMG_REL=""; WEAR_PKG=""; WEAR_TAG=""; WEAR_PLAT=""; AVD_NAME=""
if [ -n "$WEAR_LINE" ]; then
  WEAR_API=$(echo "$WEAR_LINE" | cut -d' ' -f2)
  WEAR_IMG_REL=$(echo "$WEAR_LINE" | cut -d' ' -f3)
  WEAR_PKG=$(echo "$WEAR_IMG_REL" | tr '/' ';')
  WEAR_TAG=$(basename "$(dirname "$WEAR_IMG_REL")")
  WEAR_PLAT=$(basename "$(dirname "$(dirname "$WEAR_IMG_REL")")")
  AVD_NAME="S4_Wear_API_$(echo "$WEAR_API" | tr '.' '_')"
  [ "$WEAR_TAG" = android-wear ] || AVD_NAME="${AVD_NAME}_$(echo "$WEAR_TAG" | tr -c 'A-Za-z0-9\n' '_')"
fi
img_prop() { sed -n "s/^$1=//p" "$ANDROID_HOME/$WEAR_IMG_REL/source.properties" 2>/dev/null | tr -d '\r' | head -n 1; }
find_wear_avd() { # first AVD whose image is the chosen Wear image
  local a cfg
  for a in $("$EMU" -list-avds 2>/dev/null); do
    cfg="$AVD_HOME/$a.avd/config.ini"
    if grep -q "^image\.sysdir\.1 *= *$WEAR_IMG_REL/*$" "$cfg" 2>/dev/null; then echo "$a"; return 0; fi
  done
  return 1
}
create_avd() { # writes the AVD files (what Device Manager writes for a Wear OS Large Round device)
  local tag_display
  tag_display=$(img_prop SystemImage.TagDisplay); [ -n "$tag_display" ] || tag_display="Wear OS"
  mkdir -p "$AVD_HOME/$AVD_NAME.avd"
  cat > "$AVD_HOME/$AVD_NAME.ini" <<EOF
avd.ini.encoding=UTF-8
path=$AVD_HOME/$AVD_NAME.avd
path.rel=avd/$AVD_NAME.avd
target=$WEAR_PLAT
EOF
  cat > "$AVD_HOME/$AVD_NAME.avd/config.ini" <<EOF
AvdId=$AVD_NAME
avd.ini.displayname=S4 Wear API $WEAR_API
avd.ini.encoding=UTF-8
abi.type=arm64-v8a
hw.cpu.arch=arm64
hw.cpu.ncore=4
hw.ramSize=2048
disk.dataPartition.size=2G
image.sysdir.1=$WEAR_IMG_REL/
tag.id=$WEAR_TAG
tag.display=$tag_display
target=$WEAR_PLAT
PlayStore.enabled=true
hw.device.manufacturer=Google
hw.device.name=wearos_large_round
hw.lcd.width=454
hw.lcd.height=454
hw.lcd.density=320
hw.initialOrientation=portrait
hw.keyboard=yes
hw.gps=yes
hw.accelerometer=yes
hw.gyroscope=yes
hw.sensors.orientation=yes
hw.sensors.proximity=no
hw.gpu.enabled=yes
hw.gpu.mode=auto
showDeviceFrame=no
EOF
}
if [ -z "$SERIAL" ]; then
  [ -n "$WEAR_LINE" ] || needs_user "no arm64 Wear OS system image is installed (looked for $ANDROID_HOME/system-images/android-*/android-wear*/arm64-v8a with system.img or source.properties). On the Mac: Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Platforms tab: check 'Show Package Details', under the newest Android version check its 'Wear OS ... ARM 64 v8a System Image', Apply and accept the license. Then send spike-s4 again (the script creates the AVD itself; S4_WEAR_IMAGE=<package> picks a specific image)"
  say "wear image: $WEAR_PKG (api $WEAR_API, $(img_prop SystemImage.TagDisplay), revision $(img_prop Pkg.Revision))"
  AVD=$(find_wear_avd || true)
  if [ -z "$AVD" ]; then
    AVD=$AVD_NAME
    say "no AVD for $WEAR_IMG_REL; creating $AVD in $AVD_HOME"
    create_avd
  else
    say "using existing AVD $AVD for $WEAR_IMG_REL"
  fi
  SERIAL="emulator-$WEAR_PORT"
  say "starting AVD $AVD headless on port $WEAR_PORT (log: $OUT/emulator.log)"
  nohup "$EMU" -avd "$AVD" -port "$WEAR_PORT" -no-window -no-audio -no-boot-anim -no-snapshot-save \
    </dev/null > "$OUT/emulator.log" 2>&1 &
  i=0
  while [ $i -lt 160 ]; do   # up to 8 min for a cold boot
    [ "$(adb -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
    sleep 3; i=$((i + 1))
  done
  if [ "$(adb -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != 1 ]; then
    tail -n 15 "$OUT/emulator.log" | tee -a "$SUMMARY"
    die "Wear emulator $AVD did not boot in 8 min (see emulator.log)"
  fi
  say "emulator booted after about $((i * 3)) s"
  sleep 20   # let Health Services and package manager settle
fi
export ANDROID_SERIAL="$SERIAL"
is_watch "$SERIAL" || die "$SERIAL is not a watch device (ro.build.characteristics has no 'watch')"

# --- environment ---
API=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
{
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host: $(uname -sm)"
  echo "serial: $SERIAL"
  echo "api: $API"
  echo "release: $(adb shell getprop ro.build.version.release | tr -d '\r')"
  echo "wear os: $(adb shell getprop ro.cw_build.platform_mr 2>/dev/null | tr -d '\r') $(adb shell getprop ro.cw.build.version 2>/dev/null | tr -d '\r')"
  echo "avd: $(adb emu avd name 2>/dev/null | tr -d '\r' | head -n 1)"
  echo "image: ${WEAR_PKG:-unknown} (api ${WEAR_API:-?})"
  echo "installed wear images:"; echo "$WEAR_IMAGES" | awk 'NF {print "  " $3}'
  echo "fingerprint: $(adb shell getprop ro.build.fingerprint | tr -d '\r')"
  echo "build type: $(adb shell getprop ro.build.type | tr -d '\r')"
  echo "debuggable: $(adb shell getprop ro.debuggable | tr -d '\r')"
  echo "abi: $(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
  echo "characteristics: $(adb shell getprop ro.build.characteristics | tr -d '\r')"
  echo "emulator: $("$EMU" -version 2>/dev/null | head -n 1)"
  echo "health packages:"; adb shell pm list packages | tr -d '\r' | grep -i -E 'health|fitness' || true
  for p in com.google.android.wearable.healthservices com.google.android.apps.healthdata \
           com.google.android.healthconnect.controller com.android.healthconnect.controller; do
    v=$(adb shell dumpsys package "$p" 2>/dev/null | tr -d '\r' | grep -m1 versionName || true)
    [ -n "$v" ] && echo "  $p $v"
  done
  echo "feature watch: $(adb shell pm has-feature android.hardware.type.watch 2>/dev/null | tr -d '\r')"
} > "$OUT/environment.txt" 2>&1
say "S4 Wear spike -> $OUT"
say "device $SERIAL api $API ($(grep '^fingerprint' "$OUT/environment.txt" | cut -d' ' -f2)), $(grep '^build type' "$OUT/environment.txt")"
say "health services: $(grep healthservices "$OUT/environment.txt" | sed 's/.*versionName=//' || echo unknown)"
say "S4 RESULT image.package=${WEAR_PKG:-unknown (running device)} image.api=${WEAR_API:-?} device.api=$API avd=$(grep '^avd:' "$OUT/environment.txt" | cut -d' ' -f2)"
say "S4 RESULT os.fingerprint=$(grep '^fingerprint' "$OUT/environment.txt" | cut -d' ' -f2) os.release=$(grep '^release:' "$OUT/environment.txt" | cut -d' ' -f2-)"
[ -z "$WEAR_API" ] || [ "${WEAR_API%%.*}" = "$API" ] || say "warning: device API $API differs from the chosen image's API $WEAR_API (a running watch device was used)"

# --- build ---
if [ -z "${APK_DIR:-}" ]; then
  [ -x ./gradlew ] || die "no ./gradlew"
  JAVA_HOME="$(pick_jdk)" || die "no JDK 21 found"
  export JAVA_HOME
  say "jdk: $JAVA_HOME ($("$JAVA_HOME/bin/java" -version 2>&1 | head -n 1))"
  say "building (log: $OUT/build.log)"
  if ! ./gradlew --no-daemon assembleDebug assembleDebugAndroidTest > "$OUT/build.log" 2>&1; then
    tail -n 30 "$OUT/build.log"; die "build failed (see $OUT/build.log)"
  fi
  APP_APK=app/build/outputs/apk/debug/app-debug.apk
  TEST_APK=app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
else
  APP_APK="$APK_DIR/app-debug.apk"; TEST_APK="$APK_DIR/app-debug-androidTest.apk"
fi
adb uninstall "$PKG" > /dev/null 2>&1 || true
adb uninstall "$PKG.test" > /dev/null 2>&1 || true
adb install -r -t "$APP_APK" > "$OUT/install.txt" 2>&1 || die "install app failed (see install.txt)"
adb install -r -t "$TEST_APK" >> "$OUT/install.txt" 2>&1 || die "install test failed (see install.txt)"

log_has() { # pattern: the S4 logcat lines contain it (no grep -q in a pipe: pipefail + SIGPIPE)
  adb logcat -d -s S4:I > "$OUT/.s4-logcat-now" 2>&1 || true
  grep -q "$1" "$OUT/.s4-logcat-now"
}
results_from() { grep -o 'RESULT .*' "$1" | sed 's/^RESULT /  /' | tr -d '\r' || true; }
instrument() { # name class [extra args...]; writes <name>-instrument.txt and <name>-logcat.txt
  local name=$1 cls=$2; shift 2
  adb logcat -c
  adb shell am instrument -w -r "$@" -e class "$cls" "$PKG.test/$RUNNER" | tr -d '\r' > "$OUT/$name-instrument.txt" 2>&1 || true
  adb logcat -d -v time -s S4:I TestRunner:* AndroidRuntime:E > "$OUT/$name-logcat.txt" 2>&1 || true
  if grep -q '^OK (' "$OUT/$name-instrument.txt"; then
    say "$name: $(grep '^OK (' "$OUT/$name-instrument.txt")"
  else
    say "$name: FAILED ($(grep -m1 -E '^Tests run|INSTRUMENTATION_FAILED|shortMsg' "$OUT/$name-instrument.txt" || echo 'no summary'))"
    grep -E '^[0-9]+\) |Exception' "$OUT/$name-instrument.txt" | head -n 6 | sed 's/^/  /' | tee -a "$SUMMARY" || true
  fi
  results_from "$OUT/$name-logcat.txt" | tee -a "$SUMMARY"
}
set_perms() { # granted permissions...: revoke all four, grant the given ones
  local p
  for p in $PERMS_ALL; do adb shell pm revoke "$PKG" "$p" > /dev/null 2>&1 || true; done
  for p in ${1+"$@"}; do grant "$p"; done
}
grant() { # permission: pm grant it; a failure goes to grant.txt and the summary (once per permission)
  local msg
  if msg=$(adb shell pm grant "$PKG" "$1" 2>&1); then
    echo "ok $1" >> "$OUT/grant.txt"
  else
    msg=$(echo "$msg" | tr -d '\r' | tr '\n' ' ' | cut -c1-200)
    echo "FAILED $1: $msg" >> "$OUT/grant.txt"
    case " $GRANT_FAILED " in *" $1 "*) ;; *) GRANT_FAILED="$GRANT_FAILED $1"; say "S4 RESULT grant.$1=FAILED $msg" ;; esac
  fi
}
GRANT_FAILED=""
permstate() { # name: the app's runtime permission state as the package manager reports it
  adb shell dumpsys package "$PKG" | tr -d '\r' | grep -E 'permission\.[A-Za-z_.]+: granted=' | sed 's/^ *//' | sort -u > "$OUT/permstate-$1.txt" || true
}

# --- 1. permission probe ---
say ""
say "== 1. permission probe (S4ProbeTest, one data type per exercise)"
: > "$OUT/grant.txt"
# With MainActivity in front (s4fg), as the Wear_App starts its exercise; location also without it.
FG="-e s4fg true"
# shellcheck disable=SC2086
{
set_perms;                                         permstate none;     instrument probe-none futbol.spike.s4.S4ProbeTest -e s4set none $FG
set_perms android.permission.BODY_SENSORS;         permstate body;     instrument probe-body futbol.spike.s4.S4ProbeTest -e s4set body $FG
set_perms "$HR_PERM";                              permstate hr;       instrument probe-hr futbol.spike.s4.S4ProbeTest -e s4set hr $FG
set_perms android.permission.ACTIVITY_RECOGNITION; permstate activity; instrument probe-activity futbol.spike.s4.S4ProbeTest -e s4set activity $FG
set_perms android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION
permstate location; instrument probe-location futbol.spike.s4.S4ProbeTest -e s4set location $FG
instrument probe-location-bg futbol.spike.s4.S4ProbeTest -e s4set location-bg
}

# --- 2. synthetic data, Health Connect status, STEM_1 ---
say ""
say "== 2. data with every permission granted (S4DataTest)"
# shellcheck disable=SC2086
set_perms $PERMS_ALL
grant android.permission.POST_NOTIFICATIONS
permstate all
say "granted (all): $(grep -c 'granted=true' "$OUT/permstate-all.txt" || true) runtime permissions; failed grants:${GRANT_FAILED:- none}"
say "synthetic mode: emulator default (Wear OS 4+ integrates synthetic data with the exercise)"
instrument data futbol.spike.s4.S4DataTest
SYNTH=default
if ! grep -q 'RESULT data.all_supported_within_30s=yes' "$OUT/data-logcat.txt"; then
  say "retrying with the legacy synthetic providers (am broadcast whs.USE_SYNTHETIC_PROVIDERS)"
  adb shell am broadcast -a whs.USE_SYNTHETIC_PROVIDERS com.google.android.wearable.healthservices > "$OUT/synth-broadcast.txt" 2>&1 || true
  adb shell am broadcast -a whs.synthetic.user.START_EXERCISE com.google.android.wearable.healthservices >> "$OUT/synth-broadcast.txt" 2>&1 || true
  instrument data-legacy-synth futbol.spike.s4.S4DataTest
  grep -q 'RESULT data.all_supported_within_30s=yes' "$OUT/data-legacy-synth-logcat.txt" && SYNTH=legacy
  adb shell am broadcast -a whs.synthetic.user.STOP_EXERCISE com.google.android.wearable.healthservices >> "$OUT/synth-broadcast.txt" 2>&1 || true
  adb shell am broadcast -a whs.USE_SENSOR_PROVIDERS com.google.android.wearable.healthservices >> "$OUT/synth-broadcast.txt" 2>&1 || true
fi

# --- 3. kill mid-exercise, START_STICKY restart ---
say ""
say "== 3. kill mid-exercise and START_STICKY restart"
adb logcat -c
adb shell am start -W -n "$PKG/futbol.spike.s4.MainActivity" > "$OUT/restart-start.txt" 2>&1 || true
i=0
while [ $i -lt 30 ] && ! log_has 'exercise started'; do sleep 1; i=$((i + 1)); done
log_has 'exercise started' || say "warning: no 'exercise started' line before the kill"
sleep 10
adb shell input keyevent KEYCODE_HOME
sleep 3
OLD_PID=$(adb shell pidof "$PKG" | tr -d '\r' || true)
say "process before kill: pid ${OLD_PID:-none}"
ROOT=no
adb root > "$OUT/adb-root.txt" 2>&1 || true
sleep 3
adb wait-for-device
i=0
while [ $i -lt 20 ] && [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != 1 ]; do sleep 1; i=$((i + 1)); done
[ "$(adb shell id -u 2>/dev/null | tr -d '\r')" = 0 ] && ROOT=yes
say "S4 RESULT adb_root=$ROOT ($(head -n 1 "$OUT/adb-root.txt" | tr -d '\r'))"
OLD_PID=$(adb shell pidof "$PKG" | tr -d '\r' || true)
if [ -z "$OLD_PID" ]; then
  say "S4 RESULT kill_method=none (process not running before the kill)"
elif [ "$ROOT" = yes ]; then
  adb shell kill -9 "$OLD_PID" > "$OUT/kill.txt" 2>&1 || true
  say "S4 RESULT kill_method=adb root + kill -9 (pid $OLD_PID)"
else
  adb shell am crash "$PKG" > "$OUT/kill.txt" 2>&1 || true
  say "S4 RESULT kill_method=am crash (pid $OLD_PID)"
fi
i=0
while [ $i -lt 120 ] && ! log_has 'restarted by system'; do sleep 1; i=$((i + 1)); done
sleep 15   # exercise status and first data after the restart
NEW_PID=$(adb shell pidof "$PKG" | tr -d '\r' || true)
adb logcat -d -v time -s S4:I AndroidRuntime:E > "$OUT/restart-logcat.txt" 2>&1 || true
adb logcat -d -v time ActivityManager:I ActivityManager:W '*:S' 2>/dev/null | grep -i 'spike.s4' > "$OUT/restart-am.txt" || true
if grep -q 'restarted by system' "$OUT/restart-logcat.txt"; then
  say "restart: after about $i s, pid ${OLD_PID:-?} -> ${NEW_PID:-none}"
else
  say "restart: no 'restarted by system' line within 120 s (pid now ${NEW_PID:-none})"
fi
say "S4 RESULT restart.pid_changed=$([ -n "$NEW_PID" ] && [ "$NEW_PID" != "$OLD_PID" ] && echo yes || echo no)"
results_from "$OUT/restart-logcat.txt" | tee -a "$SUMMARY"
grep -i -E 'restart|crash|kill' "$OUT/restart-am.txt" | head -n 6 | sed 's/^/  am: /' | tee -a "$SUMMARY" || true
[ "$ROOT" = yes ] && { adb unroot > /dev/null 2>&1 || true; sleep 3; adb wait-for-device; }
# Leave no exercise running: uninstalling ends it in Health Services.
adb uninstall "$PKG.test" > /dev/null 2>&1 || true
adb uninstall "$PKG" > /dev/null 2>&1 || true
rm -f "$OUT/.s4-logcat-now"

# --- verdict ---
DATA_LOG="$OUT/data-logcat.txt"; [ "$SYNTH" = legacy ] && DATA_LOG="$OUT/data-legacy-synth-logcat.txt"
ALL5=$(grep -q 'RESULT data.all5_within_30s=yes' "$DATA_LOG" && echo yes || echo no)
ALLSUP=$(grep -q 'RESULT data.all_supported_within_30s=yes' "$DATA_LOG" && echo yes || echo no)
UNSUP=$(grep -o 'RESULT data.required_unsupported=.*' "$DATA_LOG" | head -n 1 | sed 's/^RESULT data.required_unsupported=//' | tr -d '\r' || true)
STEM=$(grep -q 'RESULT key.stem1_reached_activity=yes' "$OUT/data-logcat.txt" && echo yes || echo no)
RESTART=$(grep -o 'RESULT restart.startForeground_health=.*' "$OUT/restart-logcat.txt" | head -n 1 | sed 's/^RESULT restart.startForeground_health=//' || true)
say ""
say "five data types within 30 s: $ALL5; every SOCCER-supported one of the five within 30 s: $ALLSUP (synthetic mode: $SYNTH)"
say "required types SOCCER does not support here: ${UNSUP:-?} (design S4 fallback: computed in the adapter from location)"
say "STEM_1 reached the activity: $STEM"
say "restart startForeground(health): ${RESTART:-not recorded}"
say "permission table (sets under which Health Services accepted the type alone):"
for t in HEART_RATE_BPM HEART_RATE_BPM_STATS LOCATION SPEED SPEED_STATS DISTANCE_TOTAL CALORIES_TOTAL gps_flag_with_HEART_RATE_BPM; do
  sets=""
  for s in none body hr activity location location-bg; do
    grep -q "RESULT probe\.$s\.$t=accepted" "$OUT/probe-$s-logcat.txt" 2>/dev/null && sets="$sets $s"
  done
  say "  $t:${sets:- none of the sets}"
done
say "Interpretation:"
say "  probe.<set>.<TYPE>=accepted under set X only -> the type needs permission X (none = no permission)"
say "  restart.startForeground_health=ok -> Requirement 4.10 keeps the foreground restart;"
say "  threw ForegroundServiceStartNotAllowedException -> design S4 fallback (notification path only)"
if [ "$ALL5" = yes ] && [ "$STEM" = yes ] && [ -n "$RESTART" ]; then
  say "RESULT: pass"
elif [ "$ALLSUP" = yes ] && [ "$STEM" = yes ] && [ -n "$RESTART" ]; then
  say "RESULT: pass with fallback (${UNSUP} not a SOCCER capability; the adapter computes it from location)"
else
  say "RESULT: FAIL (needs all five types within 30 s, STEM_1 and a recorded restart outcome)"
  exit 1
fi
