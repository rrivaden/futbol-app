#!/usr/bin/env bash
# Spike S8 (Health Connect). Run on the Mac with one phone emulator (API 34+) running and
# visible to `adb devices`. Builds (or takes prebuilt) APKs for the writeonly and readback
# variants, grants health permissions with `adb shell pm grant`, runs S8HealthConnectTest and
# writes everything to one results directory with a short summary.txt.
#
#   ./run-s8.sh                      build with ./gradlew (JDK 21), then test both variants
#   APK_DIR=/path ./run-s8.sh        skip the build; APK_DIR holds the four APKs
#                                    (app-<variant>-debug.apk, app-<variant>-debug-androidTest.apk)
#   ANDROID_SERIAL=emulator-5554 ... pick the emulator when several devices are attached
#
# Works from any directory: by hand from a checkout, or from ~/futbol-src when the Mac
# watcher runs it for the Mailbox word spike-s8 (mac-sim.sh --watch --allow-build-actions).
# The watcher sets FUTBOL_RESULT_DIR; results then go there (and are uploaded to the
# Build_Host) instead of results/<timestamp>/ next to this script.
#
# JDK: JAVA_HOME if it is a JDK 21, else Android Studio's bundled JBR, else
# `/usr/libexec/java_home -v 21`. Android SDK: ANDROID_HOME, else ANDROID_SDK_ROOT,
# else ~/Library/Android/sdk (Android Studio's default on the Mac).
#
# Exit status: 0 pass, 1 fail or error, 3 a step needs the user (last summary line
# "needs-user: <step>"; do it and run again).
#
# Must stay compatible with macOS /bin/bash 3.2.
set -euo pipefail
cd "$(dirname "$0")"
OUT="${FUTBOL_RESULT_DIR:-results/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"
say() { echo "$*" | tee -a "$SUMMARY"; }
die() { say "error: $*"; say "RESULT: FAIL"; exit 1; }
needs_user() { say "needs-user: $*"; exit 3; }
BASE_ID=io.github.rrivaden.futbol.spike.s8
RUNNER=androidx.test.runner.AndroidJUnitRunner
TEST_CLASS=futbol.spike.s8.S8HealthConnectTest
WRITE_PERMS="WRITE_EXERCISE WRITE_EXERCISE_ROUTE WRITE_HEART_RATE WRITE_SPEED WRITE_DISTANCE WRITE_TOTAL_CALORIES_BURNED"
READ_PERMS="READ_EXERCISE READ_EXERCISE_ROUTE READ_HEART_RATE READ_SPEED READ_DISTANCE READ_TOTAL_CALORIES_BURNED"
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
MISSING=""
missing() { MISSING="$MISSING
  - $*"; }
STUDIO="/Applications/Android Studio.app"
[ -d "$STUDIO" ] || [ -d "$HOME/Applications/Android Studio.app" ] \
  || missing "Android Studio is not in /Applications: install it from https://developer.android.com/studio (Mac with Apple chip), open it once and finish the setup wizard (Standard; it installs the SDK to ~/Library/Android/sdk)"
command -v adb >/dev/null \
  || missing "adb not found in $ANDROID_HOME/platform-tools: Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Tools tab: check 'Android SDK Platform-Tools', Apply"
if [ -z "${APK_DIR:-}" ]; then
  pick_jdk >/dev/null \
    || missing "no JDK 21: Android Studio's bundled JBR 21 is used ('$STUDIO/Contents/jbr'); install Android Studio, or Corretto 21, or set JAVA_HOME to a JDK 21"
  # Gradle downloads a missing platform or build-tools itself, but only with the SDK license accepted.
  [ -d "$ANDROID_HOME/platforms/android-37.1" ] || [ -f "$ANDROID_HOME/licenses/android-sdk-license" ] \
    || missing "SDK platform 37.1 missing ($ANDROID_HOME/platforms/android-37.1) and no accepted SDK license for Gradle to fetch it: Android Studio > Settings > Languages & Frameworks > Android SDK > SDK Platforms tab: check 'Show Package Details', under Android 37 check 'Android SDK Platform 37.1', Apply (accept the license)"
fi
# No device but an API 34+ arm64 phone AVD exists: start it headless and wait for boot.
# The emulator is detached (nohup, own log) and keeps running after this script.
avd_api() { # name -> API level from the AVD's system image path, empty if unknown
  sed -n 's#^image\.sysdir\.1 *= *system-images/android-\([0-9][0-9]*\).*#\1#p' \
    "${ANDROID_AVD_HOME:-$HOME/.android/avd}/$1.avd/config.ini" 2>/dev/null | head -n 1
}
avd_ok() { # name: API 34+, arm64, not a Wear/TV/Auto image
  local cfg="${ANDROID_AVD_HOME:-$HOME/.android/avd}/$1.avd/config.ini" api
  api=$(avd_api "$1")
  [ -n "$api" ] && [ "$api" -ge 34 ] && grep -q '^abi\.type *= *arm64-v8a' "$cfg" \
    && ! grep -q '^tag\.id *= *\(android-wear\|android-tv\|google-tv\|android-automotive\)' "$cfg"
}
EMU="$ANDROID_HOME/emulator/emulator"
if command -v adb >/dev/null && ! adb get-state >/dev/null 2>&1 && [ -x "$EMU" ]; then
  START_AVD=""
  for a in $("$EMU" -list-avds 2>/dev/null); do
    if avd_ok "$a"; then START_AVD="$a"; break; fi
  done
  if [ -n "$START_AVD" ]; then
    say "no device; starting AVD $START_AVD (API $(avd_api "$START_AVD")) headless (log: $OUT/emulator.log)"
    nohup "$EMU" -avd "$START_AVD" -no-window -no-audio -no-boot-anim -no-snapshot-save \
      </dev/null > "$OUT/emulator.log" 2>&1 &
    i=0
    while [ $i -lt 120 ]; do   # up to 6 min for a cold boot
      [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
      sleep 3; i=$((i + 1))
    done
    if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
      say "emulator booted after about $((i * 3)) s"
      sleep 10   # let package manager and Health Connect settle
    else
      say "emulator did not finish booting in 6 min (see emulator.log)"
    fi
  fi
fi
if command -v adb >/dev/null && ! adb get-state >/dev/null 2>&1; then
  AVDS=""
  [ -x "$ANDROID_HOME/emulator/emulator" ] && AVDS=$("$ANDROID_HOME/emulator/emulator" -list-avds 2>/dev/null | tr '\n' ' ' || true)
  if [ -n "$AVDS" ]; then
    missing "no emulator running (adb devices lists none). Existing AVDs: $AVDS. Android Studio > Device Manager: press Run on a phone AVD with API 34 or later and wait for the home screen (none of these was auto-started: none is an API 34+ arm64 phone image, or it did not boot, see emulator.log). To create one: Device Manager > '+' > Create Virtual Device: Phone > Pixel 8 > Next; system image API 35 (or any 34+), 'Google Play' or 'Google APIs', arm64-v8a > Next > Finish"
  else
    missing "no emulator running and no AVD exists. Android Studio > Device Manager > '+' > Create Virtual Device: Phone > Pixel 8 > Next; system image: API 35 (or any API 34+), 'Google Play' or 'Google APIs', ABI arm64-v8a (download it) > Next > Finish; then press Run and wait for the home screen"
  fi
  [ -x "$ANDROID_HOME/emulator/emulator" ] \
    || missing "Android Emulator not installed: SDK Manager > SDK Tools tab: check 'Android Emulator', Apply"
fi
if [ -n "$MISSING" ]; then
  needs_user "on the Mac, then send spike-s8 again:$MISSING"
fi
DEVICES=$(adb devices | tail -n +2 | grep -c 'device$' || true)
[ -n "${ANDROID_SERIAL:-}" ] || [ "$DEVICES" -le 1 ] \
  || needs_user "$DEVICES devices attached (adb devices); stop the extra emulators so only the API 34+ phone runs, then send spike-s8 again"
# --- environment ---
API=$(adb shell getprop ro.build.version.sdk | tr -d '\r')
{
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host: $(uname -sm)"
  echo "serial: $(adb get-serialno)"
  echo "api: $API"
  echo "fingerprint: $(adb shell getprop ro.build.fingerprint | tr -d '\r')"
  echo "abi: $(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
  echo "health packages:"; adb shell pm list packages | tr -d '\r' | grep -i health || true
  for p in com.google.android.healthconnect.controller com.android.healthconnect.controller \
           com.google.android.apps.healthdata com.google.android.healthfitness com.android.healthfitness; do
    v=$(adb shell dumpsys package "$p" 2>/dev/null | tr -d '\r' | grep -m1 versionName || true)
    [ -n "$v" ] && echo "  $p $v"
  done
} > "$OUT/environment.txt" 2>&1
say "S8 Health Connect spike -> $OUT"
say "api $API ($(grep fingerprint "$OUT/environment.txt" | cut -d' ' -f2))"
[ "$API" -ge 34 ] || needs_user "the running emulator is API $API; stop it and start a phone AVD with API 34 or later (Health Connect built in) in Android Studio's Device Manager, then send spike-s8 again"
# --- build ---
if [ -z "${APK_DIR:-}" ]; then
  [ -x ./gradlew ] || die "no ./gradlew; run 'gradle wrapper --gradle-version 9.9.3' once, or set APK_DIR"
  JAVA_HOME="$(pick_jdk)" \
    || die "no JDK 21 found (JAVA_HOME, Android Studio's JBR, /usr/libexec/java_home -v 21); install Android Studio or Corretto 21"
  export JAVA_HOME
  say "jdk: $JAVA_HOME ($("$JAVA_HOME/bin/java" -version 2>&1 | head -n 1))"
  say "building (log: $OUT/build.log)"
  if ! ./gradlew --no-daemon \
       assembleWriteonlyDebug assembleWriteonlyDebugAndroidTest \
       assembleReadbackDebug assembleReadbackDebugAndroidTest > "$OUT/build.log" 2>&1; then
    tail -n 30 "$OUT/build.log"; die "build failed (see $OUT/build.log)"
  fi
  apk() { # variant kind
    if [ "$2" = test ]; then echo "app/build/outputs/apk/androidTest/$1/debug/app-$1-debug-androidTest.apk"
    else echo "app/build/outputs/apk/$1/debug/app-$1-debug.apk"; fi
  }
else
  apk() { if [ "$2" = test ]; then echo "$APK_DIR/app-$1-debug-androidTest.apk"; else echo "$APK_DIR/app-$1-debug.apk"; fi; }
fi
# --- one variant ---
PASSED=""
run_variant() { # variant perms...
  local v=$1; shift
  local pkg="$BASE_ID.$v" log="$OUT/$v"
  say ""
  say "== $v ($pkg)"
  adb uninstall "$pkg" > /dev/null 2>&1 || true        # fresh grants each run
  adb uninstall "$pkg.test" > /dev/null 2>&1 || true
  adb install -r -t "$(apk "$v" app)" > "$log-install.txt" 2>&1 || die "install $v app failed (see $log-install.txt)"
  adb install -r -t "$(apk "$v" test)" >> "$log-install.txt" 2>&1 || die "install $v test failed (see $log-install.txt)"
  local ok=0 bad=0
  : > "$log-grant.txt"
  for p in "$@"; do
    if adb shell pm grant "$pkg" "android.permission.health.$p" >> "$log-grant.txt" 2>&1; then
      echo "granted $p" >> "$log-grant.txt"; ok=$((ok + 1))
    else
      echo "FAILED $p" >> "$log-grant.txt"; bad=$((bad + 1))
    fi
  done
  say "pm grant: $ok ok, $bad failed (see $log-grant.txt)"
  adb shell dumpsys package "$pkg" | tr -d '\r' | grep "android.permission.health" > "$log-permstate.txt" || true
  adb logcat -c
  adb shell am instrument -w -r -e class "$TEST_CLASS" "$pkg.test/$RUNNER" | tr -d '\r' > "$log-instrument.txt" 2>&1 || true
  adb logcat -d -v time -s S8:I TestRunner:* AndroidRuntime:E > "$log-logcat.txt" 2>&1 || true
  if grep -q '^OK (' "$log-instrument.txt"; then
    say "tests: $(grep '^OK (' "$log-instrument.txt")"
  else
    say "tests: FAILED ($(grep -m1 '^Tests run' "$log-instrument.txt" || echo 'no summary'))"
    grep -E '^[0-9]+\) |AssertionError|SecurityException' "$log-instrument.txt" | head -n 8 | sed 's/^/  /' | tee -a "$SUMMARY" || true
  fi
  grep -o 'RESULT .*' "$log-logcat.txt" | sed 's/^RESULT /  /' | tee -a "$SUMMARY" || true
  if grep -q 'RESULT round_trip=equal' "$log-logcat.txt" && grep -q 'RESULT upsert=no duplicate' "$log-logcat.txt"; then
    PASSED="$PASSED $v"
  fi
}
# shellcheck disable=SC2086  # the permission lists are split into words on purpose
run_variant writeonly $WRITE_PERMS
# shellcheck disable=SC2086
run_variant readback $WRITE_PERMS $READ_PERMS
say ""
say "Interpretation:"
say "  writeonly OK            -> read-back needs no READ_* declared; task 6.6 uses the release manifest"
say "  writeonly fails denied,"
say "  readback OK             -> task 6.6 needs a debug-only manifest with READ_EXERCISE, READ_EXERCISE_ROUTE, READ_HEART_RATE (+ speed, distance, calories reads)"
say "  pass condition (design S8): round_trip=equal and upsert=no duplicate in at least one variant"
say ""
if [ -z "${FUTBOL_RESULT_DIR:-}" ]; then
  say "Copy $OUT to the Build_Host (or paste summary.txt) to record the result in docs/testing.md."
fi
if [ -n "$PASSED" ]; then
  say "RESULT: pass (round_trip=equal and upsert=no duplicate in:$PASSED)"
else
  say "RESULT: FAIL (no variant has round_trip=equal and upsert=no duplicate)"
  exit 1
fi
