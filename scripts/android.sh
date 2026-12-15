#!/usr/bin/env bash
# Build and test helper for android/ (Wear_App :wear, Android_Companion :phone, Android_Core :core).
#
# Usage: scripts/android.sh <core-test|cross-core-test|jvm-test|shots [record]|lint|assemble|emu-test|help>
#
# Every command writes the full Gradle output to bin/android/<command>.log and prints a short summary.
# When the Mac watcher runs a command for a Mailbox word (android-emu-test), it sets FUTBOL_RESULT_DIR;
# summary.txt and the log are then also written there (and uploaded to the Build_Host).
# Commands whose modules have no tests yet succeed with "no tests yet".
#
# Exit status: 0 pass, 1 fail or error, 3 a step needs the user (summary line "needs-user: <step>").
# One device set at a time (16 GB Mac): emu-test shuts down every Booted Apple simulator and every
# emulator it does not need before it starts, and on exit (also on failure) stops the emulators it
# started; emulators running before it started stay running.
# Normal shutdowns only (adb emu kill, simctl shutdown); AVD data and the Wear-phone pairing stay.
# KEEP_DEVICES=1 turns all stopping off. On the Mac, Gradle runs with --max-workers=4, -Xmx2g and
# no daemon. See scripts/lib/mac-devices.sh and docs/testing.md.
# Must stay compatible with macOS /bin/bash 3.2 (the Mac watcher runs it with `bash`).
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/mac-devices.sh
. "$PROJECT_ROOT/scripts/lib/mac-devices.sh"
# shellcheck source=lib/android-select.sh
. "$PROJECT_ROOT/scripts/lib/android-select.sh"
# shellcheck source=lib/android-sync.sh
. "$PROJECT_ROOT/scripts/lib/android-sync.sh"
# shellcheck source=lib/android-d3c.sh
. "$PROJECT_ROOT/scripts/lib/android-d3c.sh"
ANDROID_DIR="$PROJECT_ROOT/android"
LOG_DIR="$PROJECT_ROOT/bin/android"
OS="$(uname -s)"
PKG=io.github.rrivaden.futbol
WEAR_AVD="${WEAR_AVD:-Wear_OS_XL_Round}"
PHONE_AVD="${PHONE_AVD:-Pixel_3a_API_34}"
WEAR_PORT=5580
PHONE_PORT=5590

usage() {
  cat <<EOF
Usage: scripts/android.sh <command>
Commands (Build_Host or Mac unless noted):
  core-test      Android_Core JVM tests (:core:test, kotlin.test on JUnit 5). Also writes the
                 Android records shared/fixtures/match-record/generated/generated-*.json
                 (git-ignored) that the Apple_Core cross-core test decodes (task 7.7).
  cross-core-test  Android_Core decodes the Apple_Core records (generated/apple-*.json, written
                 by scripts/apple.sh core-test-docker): :core:crossCoreTest (task 7.7). Fails
                 with "run scripts/apple.sh core-test-docker first" when there is none.
  jvm-test       Wear and phone JVM tests with Robolectric (:wear/:phone testDebugUnitTest).
  shots [record] Roborazzi screenshot tests: compare with the recorded baselines
                 (verifyRoborazziDebug), or with 'record' write new baselines
                 (recordRoborazziDebug).
  lint           Android lint of :wear and :phone (lintDebug; fails on lint errors), then the
                 merged-manifest check: fails if a :wear or :phone merged manifest is missing or
                 requests android.permission.INTERNET (Requirement 15.1).
  assemble       Build both debug APKs (signed with android/debug.keystore):
                 android/{wear,phone}/build/outputs/apk/debug/*.apk
  emu-test       Mac only (Mailbox word android-emu-test): instrumented tests on the running
                 Wear and phone emulators (connectedDebugAndroidTest). Emulators are found by
                 AVD name; one that is not running is started headless. First every Apple
                 simulator and every emulator the run does not need is shut down; afterwards the
                 emulators the run started are stopped (adb emu kill: a normal shutdown that keeps
                 the AVD data and the Wear/phone pairing; never wipe-data), ones that were running
                 before stay. KEEP_DEVICES=1 skips all stopping.
                 The Wear OS 7 (API 37) AVD runs what android/emu-test.select names (one word;
                 absent = main): main = in-process classes (connectedDebugAndroidTest without
                 futbol.wear.phased and RealMatchTest) then the host-driven phases
                 (recovery-crash, recovery-forcestop, gate-permissions, hr-denied, other-workout:
                 am crash / am force-stop / pm revoke between am instrument runs); inproc or
                 phased = one half of main; real-match = RealMatchTest only (2 x 10 min real
                 time; pre-match work capped at 400 s); long-demo = LongDemoMatchTest only
                 (2 x 45 + 2 x 15 min demo Match with a 30-kick Shootout on a fast demo
                 clock, Wear emulator only; task 10.4); phone = only the phone module's
                 instrumented tests (no Wear emulator; task 6.6); sync = paired-emulator
                 sync end to end on both emulators (task 6.7: sync-pairing, sync-save,
                 sync-duplicate, sync-phone-off; scripts/lib/android-sync.sh); d3c = decision
                 3 C end to end on both emulators (task 6.34: settings push to the closed
                 watch, push pending during a demo Match, live view, FIT import through a
                 stubbed picker; scripts/lib/android-d3c.sh). Like every selection, sync
                 and d3c stop the emulators they started and leave running the ones that
                 were running before. Per-run files go to FUTBOL_RESULT_DIR
                 (else bin/android/emu-test/): phases.txt, <step>-instrument.txt, <step>-logcat.txt.
  help           Show this help.
Environment:
  JAVA_HOME      Used if it is a JDK 21. Otherwise Build_Host: newest ~/.local/jdk/*corretto-21*;
                 Mac: /usr/libexec/java_home -v 21 (Corretto 21; never Android Studio's JBR).
  ANDROID_HOME   Android SDK (default: Build_Host ~/Android/Sdk, Mac ~/Library/Android/sdk).
  WEAR_AVD       Wear emulator AVD name (default: Wear_OS_XL_Round), emu-test only.
  PHONE_AVD      Phone emulator AVD name (default: Pixel_3a_API_34), emu-test only.
  WATCH_SERIAL, PHONE_SERIAL   Use these running devices instead (emu-test only).
  KEEP_DEVICES   1: do not stop any emulator or simulator before or after (emu-test, debugging).
Logs: bin/android/<command>.log
EOF
}

SUMMARY=""
say() { echo "$*"; [ -z "$SUMMARY" ] || echo "$*" >>"$SUMMARY"; }
die() { say "error: $*"; say "RESULT: FAIL"; exit 1; }
needs_user() { say "needs-user: $*"; exit 3; }

# --- JDK 21 and SDK ---
java_major() { "$1/bin/java" -version 2>&1 | sed -n 's/.* version "\([0-9][0-9]*\).*/\1/p' | head -n 1; }
is_jdk21() { [ -n "$1" ] && [ -x "$1/bin/javac" ] && [ "$(java_major "$1")" = 21 ]; }
pick_jdk() {
  local c
  if is_jdk21 "${JAVA_HOME:-}"; then echo "$JAVA_HOME"; return 0; fi
  if [ "$OS" = Darwin ]; then
    c="$(/usr/libexec/java_home -v 21 2>/dev/null || true)"
    if is_jdk21 "$c"; then echo "$c"; return 0; fi
  else
    for c in $(ls -d "$HOME"/.local/jdk/*corretto-21* 2>/dev/null | sort -r); do
      if is_jdk21 "$c"; then echo "$c"; return 0; fi
    done
  fi
  return 1
}
setup_env() {
  local jdk
  if ! jdk="$(pick_jdk)"; then
    if [ "$OS" = Darwin ]; then needs_user "brew install --cask corretto@21"; fi
    die "no JDK 21 found (JAVA_HOME or ~/.local/jdk/amazon-corretto-21*; install Corretto 21 there)"
  fi
  export JAVA_HOME="$jdk"
  if [ -z "${ANDROID_HOME:-}" ]; then
    if [ -n "${ANDROID_SDK_ROOT:-}" ]; then ANDROID_HOME="$ANDROID_SDK_ROOT"
    elif [ "$OS" = Darwin ]; then ANDROID_HOME="$HOME/Library/Android/sdk"
    else ANDROID_HOME="$HOME/Android/Sdk"; fi
  fi
  export ANDROID_HOME
  [ -d "$ANDROID_HOME/platforms" ] || die "Android SDK not found at $ANDROID_HOME (set ANDROID_HOME)"
  [ -d "$ANDROID_HOME/platform-tools" ] && PATH="$ANDROID_HOME/platform-tools:$PATH"
  say "JAVA_HOME=$JAVA_HOME (Java $(java_major "$JAVA_HOME")), ANDROID_HOME=$ANDROID_HOME"
}

# gradle <task>...: runs the wrapper in android/, output appended to $LOG; never downloads a JDK.
gradle() {
  local lim=""
  # Mac (16 GB): few workers, a small heap, no daemon left behind (memory is released at exit).
  [ "$OS" = Darwin ] && lim="--max-workers=4 -Dorg.gradle.jvmargs=-Xmx2g"
  echo "+ ./gradlew $lim $*" >>"$LOG"
  # shellcheck disable=SC2086
  ( cd "$ANDROID_DIR" && ./gradlew --no-daemon --console=plain $lim \
      -Porg.gradle.java.installations.auto-download=false "$@" ) >>"$LOG" 2>&1
}
gradle_or_die() { # <what> <task>...
  local what="$1"; shift
  if ! gradle "$@"; then
    grep -E '^(e: |FAILURE|\* What went wrong|  > )|FAILED|tests completed' "$LOG" | head -n 20 || true
    die "$what failed (log: $LOG)"
  fi
}
# has_src <dir>...: true if any of the source dirs holds a Kotlin or Java file.
has_src() {
  local d
  for d in "$@"; do
    [ -d "$ANDROID_DIR/$d" ] && [ -n "$(find "$ANDROID_DIR/$d" -type f \( -name '*.kt' -o -name '*.java' \) | head -n 1)" ] && return 0
  done
  return 1
}
# test_counts <module> [<task>]: sums tests/failures/skipped over the module's JUnit XML reports
# (with <task>, only build/test-results/<task>, so core-test does not count crossCoreTest).
test_counts() {
  local files r1 r2
  # JVM: build/test-results; connected (AGP 9.5): build/outputs/androidTest-results/connected/...
  r1="$ANDROID_DIR/$1/build/test-results"; r2="$ANDROID_DIR/$1/build/outputs/androidTest-results"
  if [ -n "${2:-}" ]; then r1="$r1/$2"; r2="$r1/.none"; fi  # r2: no connected reports
  files="$(find "$r1" "$r2" -name 'TEST-*.xml' 2>/dev/null || true)"
  [ -n "$files" ] || { echo "$1: no test reports"; return 0; }
  # Attribute order differs (Gradle JVM: tests skipped failures errors; AGP connected: tests
  # failures errors skipped), so each one is read by name from every <testsuite> line.
  # find -exec, not cat $files: AGP names connected reports after the AVD ("...(AVD) - 17.xml"),
  # and word splitting on those spaces left the in-process count at 0 on the Mac.
  find "$r1" "$r2" -name 'TEST-*.xml' -exec cat {} + 2>/dev/null | awk -v m="$1" '
    function at(k) { if (match($0, " " k "=\"[0-9]+\"")) return substr($0, RSTART + length(k) + 3, RLENGTH - length(k) - 4) + 0; return 0 }
    /<testsuite / { t += at("tests"); s += at("skipped"); f += at("failures") + at("errors") }
    END { printf "%s: %d tests, %d failures, %d skipped\n", m, t, f, s }'
}
no_tests_yet() { say "$1: no tests yet"; say "RESULT: PASS"; exit 0; }

cmd_core_test() {
  gradle_or_die "core-test" :core:test   # compiles :core even when it has no tests yet
  has_src core/src/test || no_tests_yet "core-test (:core has no tests in android/core/src/test)"
  say "$(test_counts core test)"
  say "RESULT: PASS"
}
# Task 7.7 reverse check: the Android_Core decodes the apple-*.json records that
# scripts/apple.sh core-test-docker (or core-test) wrote into shared/fixtures/match-record/generated/.
cmd_cross_core_test() {
  gradle_or_die "cross-core-test" :core:crossCoreTest
  say "$(test_counts core crossCoreTest)"
  say "RESULT: PASS"
}

cmd_jvm_test() {
  local tasks="" m
  for m in wear phone; do has_src "$m/src/test" && tasks="$tasks :$m:testDebugUnitTest"; done
  if [ -z "$tasks" ]; then  # still compile both apps, so an empty module that does not build fails here
    gradle_or_die "jvm-test" :wear:compileDebugKotlin :phone:compileDebugKotlin
    no_tests_yet "jvm-test (:wear and :phone have no tests in src/test)"
  fi
  # shellcheck disable=SC2086
  gradle_or_die "jvm-test" $tasks
  for m in wear phone; do has_src "$m/src/test" && say "$(test_counts "$m")"; done
  say "RESULT: PASS"
}

cmd_shots() {
  local mode="${1:-verify}" task tasks="" m
  case "$mode" in
    verify) task=verifyRoborazziDebug ;;
    record) task=recordRoborazziDebug ;;
    *) die "shots: unknown mode '$mode' (use: shots or shots record)" ;;
  esac
  for m in wear phone; do has_src "$m/src/test" && tasks="$tasks :$m:$task"; done
  [ -n "$tasks" ] || no_tests_yet "shots (no Roborazzi tests in :wear or :phone src/test)"
  # shellcheck disable=SC2086
  gradle_or_die "shots $mode" $tasks
  for m in wear phone; do
    [ -d "$ANDROID_DIR/$m/src/test/screenshots" ] && say "$m: $(find "$ANDROID_DIR/$m/src/test/screenshots" -name '*.png' | wc -l | tr -d ' ') baseline images"
  done
  say "RESULT: PASS"
}

# internet_permissions <manifest>: prints each <uses-permission> or <uses-permission-sdk-23> element
# whose android:name is android.permission.INTERNET, with XML comments removed first (so a comment
# that mentions the permission does not count). Elements may span several lines.
internet_permissions() {
  awk '
    { doc = doc $0 " " }
    END {
      out = ""
      while ((i = index(doc, "<!--")) > 0) {
        rest = substr(doc, i + 4); j = index(rest, "-->")
        if (j == 0) { doc = substr(doc, 1, i - 1); break }
        out = out substr(doc, 1, i - 1); doc = substr(rest, j + 3)
      }
      doc = out doc
      n = split(doc, el, "<")
      for (k = 2; k <= n; k++) {
        e = el[k]; sub(/>.*/, "", e)
        if (e ~ /^uses-permission(-sdk-23)?[ \t\/]/ &&
            e ~ /android:name[ \t]*=[ \t]*["\047]android\.permission\.INTERNET["\047]/) {
          gsub(/[ \t]+/, " ", e); print "<" e ">"
        }
      }
    }' "$1"
}
# check_no_internet: Requirement 15.1. Every merged manifest of :wear and :phone (debug, and release
# when it has been built) must exist and must not request android.permission.INTERNET. Checks both
# the main merged manifest (processDebugMainManifest) and the packaged one (processDebugManifest).
check_no_internet() {
  local m V v f found bad=0 checked
  for m in wear phone; do
    checked=0
    for V in Debug Release; do
      v="$(echo "$V" | tr 'A-Z' 'a-z')"
      for f in "$ANDROID_DIR/$m/build/intermediates/merged_manifest/$v/process${V}MainManifest/AndroidManifest.xml" \
               "$ANDROID_DIR/$m/build/intermediates/merged_manifests/$v/process${V}Manifest/AndroidManifest.xml"; do
        if [ ! -f "$f" ]; then
          [ "$v" = debug ] && { say "error: :$m merged manifest missing: ${f#"$PROJECT_ROOT"/}"; bad=1; }
          continue
        fi
        checked=$((checked + 1))
        found="$(internet_permissions "$f")"
        if [ -n "$found" ]; then
          say "error: :$m merged manifest requests INTERNET (Requirement 15.1): ${f#"$PROJECT_ROOT"/}"
          say "  $found"
          bad=1
        fi
      done
    done
    say "$m: $checked merged manifests checked for android.permission.INTERNET"
  done
  [ $bad = 0 ] || die "merged-manifest check failed (no Wear or phone APK may request android.permission.INTERNET)"
}

cmd_lint() {
  gradle_or_die "lint" :wear:lintDebug :phone:lintDebug :wear:processDebugManifest :phone:processDebugManifest
  local m r
  for m in wear phone; do
    r="$ANDROID_DIR/$m/build/reports/lint-results-debug.txt"
    [ -f "$r" ] && say "$m: $(tail -n 1 "$r") (report: android/$m/build/reports/lint-results-debug.html)"
  done
  check_no_internet
  say "RESULT: PASS"
}

cmd_assemble() {
  gradle_or_die "assemble" :wear:assembleDebug :phone:assembleDebug
  local a
  for a in "$ANDROID_DIR"/wear/build/outputs/apk/debug/*.apk "$ANDROID_DIR"/phone/build/outputs/apk/debug/*.apk; do
    [ -f "$a" ] && say "apk: ${a#"$PROJECT_ROOT"/} ($(wc -c <"$a" | tr -d ' ') bytes)"
  done
  say "RESULT: PASS"
}

# --- emu-test (Mac) ---
avd_of() { adb -s "$1" emu avd name 2>/dev/null | tr -d '\r' | head -n 1; }
is_watch() { adb -s "$1" shell getprop ro.build.characteristics 2>/dev/null | tr -d '\r' | grep watch >/dev/null; }
booted() { [ "$(adb -s "$1" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; }
start_avd() { # <avd> <port>: start headless and wait for boot; stopped by the EXIT trap (md_cleanup)
  local avd="$1" port="$2" s="emulator-$2" i=0 emu="$ANDROID_HOME/emulator/emulator"
  [ -x "$emu" ] || needs_user "Android Emulator not installed (Android Studio > Settings > Android SDK > SDK Tools: Android Emulator)"
  "$emu" -list-avds 2>/dev/null | grep -x "$avd" >/dev/null \
    || needs_user "AVD $avd does not exist on the Mac (Android Studio > Device Manager); create it or set WEAR_AVD / PHONE_AVD"
  say "starting AVD $avd headless on port $port (log: $LOG_DIR/emulator-$avd.log)"
  nohup "$emu" -avd "$avd" -port "$port" -no-window -no-audio -no-boot-anim -no-snapshot-save \
    </dev/null >"$LOG_DIR/emulator-$avd.log" 2>&1 &
  while [ $i -lt 160 ] && ! booted "$s"; do sleep 3; i=$((i + 1)); done
  booted "$s" || die "$avd did not boot in 8 min (log: $LOG_DIR/emulator-$avd.log)"
  say "$avd booted after about $((i * 3)) s"
}
find_devices() {
  local devs s a
  WATCH="${WATCH_SERIAL:-}"; PHONE="${PHONE_SERIAL:-}"
  devs="$(adb devices | tail -n +2 | awk '$2 == "device" {print $1}')"
  # By AVD name first (serials change when Android Studio restarts an emulator), then by device type.
  for s in $devs; do
    a="$(avd_of "$s")"
    say "running device: $s avd=${a:-?}"
    if [ "$a" = "$WEAR_AVD" ] && [ -z "$WATCH" ]; then WATCH="$s"; fi
    if [ "$a" = "$PHONE_AVD" ] && [ -z "$PHONE" ]; then PHONE="$s"; fi
  done
  for s in $devs; do
    if [ "$s" = "$WATCH" ] || [ "$s" = "$PHONE" ]; then continue; fi
    if is_watch "$s"; then [ -n "$WATCH" ] || WATCH="$s"
    else [ -n "$PHONE" ] || PHONE="$s"; fi
  done
}
cmd_emu_test() {
  local mods="" m serial keep
  [ "$OS" = Darwin ] || die "emu-test runs on the Mac only (no KVM on the Build_Host); send the Mailbox word android-emu-test"
  for m in wear phone; do has_src "$m/src/androidTest" && mods="$mods $m"; done
  # Selection phone (task 6.6): the phone module only; the Wear emulator is not needed.
  if [ "$SEL" = phone ]; then case "$mods" in *phone*) mods=" phone" ;; *) die "selection phone: :phone has no src/androidTest" ;; esac; fi
  # Selection sync (task 6.7): both paired emulators, host-driven (scripts/lib/android-sync.sh).
  if [ "$SEL" = sync ]; then [ "$mods" = " wear phone" ] || die "selection sync: needs src/androidTest in :wear and :phone"; fi
  # Selection d3c (task 6.34): the same paired emulators (scripts/lib/android-d3c.sh).
  if [ "$SEL" = d3c ]; then [ "$mods" = " wear phone" ] || die "selection d3c: needs src/androidTest in :wear and :phone"; fi
  # Selection long-demo (task 10.4, G3): LongDemoMatchTest on the Wear emulator only.
  if [ "$SEL" = long-demo ]; then case "$mods" in *wear*) mods=" wear" ;; *) die "selection long-demo: :wear has no src/androidTest" ;; esac; fi
  command -v adb >/dev/null || needs_user "adb not found in $ANDROID_HOME/platform-tools (Android Studio > Settings > Android SDK > SDK Tools: Android SDK Platform-Tools)"
  WATCH=""; PHONE=""
  find_devices
  # One device set at a time. Needed: the emulator of each module that has androidTest sources
  # (none yet: then nothing stays running, and nothing is started below).
  keep=""
  case "$mods" in *wear*) keep="$keep $WATCH" ;; esac
  case "$mods" in *phone*) keep="$keep $PHONE" ;; esac
  # Emulators running now (after this stop) are left running at the end; the ones this run
  # starts are stopped on exit, also for sync and d3c (the pairing survives an emulator restart:
  # the S5 forward check restores it).
  md_arm
  stop_apple_simulators
  # shellcheck disable=SC2086
  stop_android_emulators $keep
  md_snapshot
  say "$(md_start_line)"
  case "$mods" in *wear*) ;; *) WATCH="" ;; esac
  case "$mods" in *phone*) ;; *) PHONE="" ;; esac
  if [ -z "$mods" ]; then
    # No instrumented tests yet: still prove the Mac toolchain (JDK 21, SDK, Gradle, signing) and
    # the emulator lookup, so "ok" means the next real emu-test can run. No emulator is started.
    gradle_or_die "emu-test assemble" :wear:assembleDebug :phone:assembleDebug
    for m in wear phone; do
      for serial in "$ANDROID_DIR"/$m/build/outputs/apk/debug/*.apk; do
        [ -f "$serial" ] && say "apk: ${serial#"$PROJECT_ROOT"/} ($(wc -c <"$serial" | tr -d ' ') bytes)"
      done
    done
    say "watch emulator ($WEAR_AVD): ${WATCH:-not running}; phone emulator ($PHONE_AVD): ${PHONE:-not running}"
    no_tests_yet "emu-test (:wear and :phone have no tests in src/androidTest; both debug APKs assembled)"
  fi
  case "$mods" in *wear*) if [ -z "$WATCH" ]; then start_avd "$WEAR_AVD" "$WEAR_PORT"; WATCH="emulator-$WEAR_PORT"; fi ;; esac
  case "$mods" in *phone*) if [ -z "$PHONE" ]; then start_avd "$PHONE_AVD" "$PHONE_PORT"; PHONE="emulator-$PHONE_PORT"; fi ;; esac
  if [ -n "$WATCH" ]; then is_watch "$WATCH" || die "$WATCH is not a watch device"; fi
  if [ -n "$PHONE" ]; then is_watch "$PHONE" && die "$PHONE is a watch device, not a phone"; fi
  step "devices ready"
  if [ "$SEL" = sync ]; then mods=""; run_sync; fi
  if [ "$SEL" = d3c ]; then mods=""; run_d3c; fi
  for m in $mods; do
    if [ "$m" = wear ]; then
      wear_selection
    else
      connected "$m" "$PHONE"
    fi
  done
  say "emulators this run started are stopped on exit, ones running before stay (KEEP_DEVICES=1 keeps all)"
  if [ "$EMU_FAILED" != "" ]; then die "emu-test ($SEL): failed:$EMU_FAILED"; fi
  say "RESULT: PASS"
}

# --- emu-test steps (task 5.12; phase 5 plan section 6 "5.12" and "Mac run split") ---
TEST_PKG="$PKG.test"
RUNNER=androidx.test.runner.AndroidJUnitRunner
HR_PERMS="android.permission.BODY_SENSORS android.permission.health.READ_HEART_RATE"
OTHER_PERMS="android.permission.ACTIVITY_RECOGNITION android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION android.permission.POST_NOTIFICATIONS"
ALL_PERMS="$HR_PERMS $OTHER_PERMS"
EMU_FAILED=""
EMU_T0=0
SEL=main
step() { say "[$((SECONDS - EMU_T0)) s] $*"; }
fail_phase() { say "  FAIL: $*"; EMU_FAILED="$EMU_FAILED $PHASE"; echo "FAIL $PHASE: $*" >>"$RD/phases.txt"; }
wadb() { adb -s "$WATCH" "$@"; }
pid_of() { wadb shell pidof "$PKG" 2>/dev/null | tr -d '\r' || true; }
# set_perms <perm>...: with no app process (pm revoke of a granted permission kills it), revoke
# every runtime permission, then grant the given ones; a failed grant is logged, not fatal.
set_perms() {
  local p
  for p in $ALL_PERMS; do wadb shell pm revoke "$PKG" "$p" >>"$LOG" 2>&1 || true; done
  for p in ${1+"$@"}; do wadb shell pm grant "$PKG" "$p" >>"$LOG" 2>&1 || echo "grant failed: $p" >>"$LOG"; done
}
# instrument <name> <class> [am instrument options]: one `am instrument` run (time-limited),
# output in $RD/<name>-instrument.txt and the app's logcat in $RD/<name>-logcat.txt; true on OK.
instrument() {
  local name="$1" cls="$2" lim="${INSTR_LIMIT:-300}"
  shift 2
  wadb logcat -c >/dev/null 2>&1 || true
  md_tmo "$lim" adb -s "$WATCH" shell am instrument -w -r "$@" -e class "$cls" "$TEST_PKG/$RUNNER" \
    >"$RD/$name-instrument.raw" 2>&1 || true
  tr -d '\r' <"$RD/$name-instrument.raw" >"$RD/$name-instrument.txt"; rm -f "$RD/$name-instrument.raw"
  wadb logcat -d -v time -s FutbolEmu:I futbol:I TestRunner:I AndroidRuntime:E ActivityManager:W \
    >"$RD/$name-logcat.txt" 2>&1 || true
  grep -o 'EMU RESULT .*' "$RD/$name-logcat.txt" | sed 's/^EMU RESULT /  /' | tee -a "$RD/phases.txt" >>"$SUMMARY_OR_NULL" || true
  if grep -q '^OK (' "$RD/$name-instrument.txt" && ! grep -q 'INSTRUMENTATION_STATUS_CODE: -2' "$RD/$name-instrument.txt"; then
    step "$name: $(grep '^OK (' "$RD/$name-instrument.txt" | head -n 1)"
    return 0
  fi
  step "$name: FAILED ($(grep -m1 -E '^Tests run|INSTRUMENTATION_FAILED|shortMsg|Process crashed' "$RD/$name-instrument.txt" || echo 'no summary'))"
  grep -E '^(java|junit|org\.junit)[^ ]*(Error|Exception)|AssertionError' "$RD/$name-instrument.txt" | head -n 4 | sed 's/^/  /' | while read -r l; do say "$l"; done
  return 1
}
phase() { PHASE="$1"; step "== phase $1"; echo "== $1" >>"$RD/phases.txt"; }
phase_ok() { step "  $PHASE: PASS"; echo "PASS $PHASE" >>"$RD/phases.txt"; }
# --- recovery phases: host-driven (am instrument --no-restart fails on API 37 with an NPE in
# ProcessRecord.setActiveInstrumentation, and an instrumentation run kills the app process), so
# Arrange and Assert use the app's own `futbol` I-level logcat lines (MatchService, RecoveryHook,
# RecoveryCoordinator, the debug Half Length extra); only the cleanup is an instrumentation run.
MAIN_ACT="$PKG/futbol.wear.MainActivity"
flog() { wadb logcat -d -v time -s futbol:I >"$RD/.flog" 2>/dev/null || true; }
# wait_log <secs> <grep pattern>: polls the app's logcat once a second; true when a line matches.
wait_log() {
  local secs="$1" pat="$2" i=0
  while [ $i -lt "$secs" ]; do
    flog
    if grep -- "$pat" "$RD/.flog" >/dev/null; then return 0; fi
    sleep 1; i=$((i + 1))
  done
  return 1
}
# clocks_advance <secs>: two or more "tick PLAYING clock N s" heartbeats with a rising clock.
clocks_advance() {
  local secs="$1" i=0 first last n
  while [ $i -lt "$secs" ]; do
    flog
    sed -n 's/.*tick PLAYING clock \([0-9]*\) s.*/\1/p' "$RD/.flog" >"$RD/.clocks"
    n="$(wc -l <"$RD/.clocks" | tr -d ' ')"
    if [ "${n:-0}" -ge 2 ]; then
      first="$(head -n 1 "$RD/.clocks")"; last="$(tail -n 1 "$RD/.clocks")"
      if [ "$last" -gt "$first" ]; then say "  tick: clock $first s -> $last s"; return 0; fi
    fi
    sleep 1; i=$((i + 1))
  done
  return 1
}
keep_log() { flog; cp "$RD/.flog" "$RD/$1-logcat.txt"; }
# host_arrange <phase>: all permissions, Half Length 1 (debug extra), PreMatch, STEM_1 kickoff,
# Playing with ticks, then Home (the foreground service keeps the Match). Sets ARR_PID.
host_arrange() {
  local i=0
  wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  set_perms $ALL_PERMS
  wadb logcat -c >/dev/null 2>&1 || true
  wadb shell am start -W -n "$MAIN_ACT" --es futbol.debug.halfLength 1 >>"$LOG" 2>&1 || true
  wait_log 30 'PreMatch shown' || { keep_log "$1-arrange"; say "  no 'PreMatch shown' within 30 s"; return 1; }
  wait_log 15 'half length 1 (set 1: true)' || { keep_log "$1-arrange"; say "  debug Half Length 1 not applied"; return 1; }
  sleep 3 # PreMatch warm-up (prepareExercise) before the kickoff
  while :; do
    wadb shell input keyevent KEYCODE_STEM_1 >>"$LOG" 2>&1 || true
    if wait_log 10 'state PLAYING'; then break; fi
    i=$((i + 1))
    [ $i -lt 2 ] || { keep_log "$1-arrange"; say "  STEM_1 did not start the Match (no 'state PLAYING')"; return 1; }
  done
  clocks_advance 20 || { keep_log "$1-arrange"; say "  no tick heartbeat in Playing"; return 1; }
  grep 'foreground on' "$RD/.flog" >/dev/null || { keep_log "$1-arrange"; say "  not foreground after kickoff"; return 1; }
  wadb shell input keyevent KEYCODE_HOME >>"$LOG" 2>&1 || true
  sleep 2
  ARR_PID="$(pid_of)"
  keep_log "$1-arrange"
  [ -n "$ARR_PID" ] || { say "  no app process after Home"; return 1; }
  say "  arrange: Match playing (Half Length 1) in pid $ARR_PID, activity in the background"
}
# tick_and_alert: the recovered Match runs on: rising clock, then the end-of-half alert (Half
# Length 1: due at 60 s of clock; 90 s allowed).
tick_and_alert() {
  clocks_advance 20 || { fail_phase "no rising tick heartbeat after recovery"; return 1; }
  wait_log 90 'end-of-half alert fired' || { fail_phase "no end-of-half alert within 90 s"; return 1; }
  say "  end-of-half alert fired"
}
# crash_outcome <pid>: after the system restart, one of two outcomes passes (user decision
# 2026-12-12, design "Restart after process death (Wear OS)"):
#  (a) survived: the exercise keeps running: rising clock, then the end-of-half alert;
#  (b) lost: Health Services ends the exercise with AUTO_END_PERMISSION_LOST (API 37: a
#      background-restarted service has no location foreground type), then Summary with end
#      reason LOST and the held record written.
# Anything else (another end reason, no alert, no Summary/LOST, no held record) fails.
crash_outcome() {
  local i=0 first last n
  while [ $i -lt 100 ]; do
    flog
    if grep 'exercise ended by the platform' "$RD/.flog" >/dev/null; then
      if ! grep 'exercise ended by the platform.*AUTO_END_PERMISSION_LOST' "$RD/.flog" >/dev/null; then
        fail_phase "exercise ended with another reason ($(grep -o 'exercise ended by the platform.*' "$RD/.flog" | head -n 1))"
        return 1
      fi
      if ! wait_log 15 'state SUMMARY period [0-9]* end LOST'; then
        fail_phase "exercise ended (AUTO_END_PERMISSION_LOST) but no Summary with end reason LOST"; return 1
      fi
      if ! wait_log 15 'held record written'; then
        fail_phase "Summary LOST but no 'held record written'"; return 1
      fi
      say "  exercise ended by Health Services (AUTO_END_PERMISSION_LOST): Summary LOST, held record written"
      echo "  recovery-crash.outcome=lost end_reason=LOST reason=AUTO_END_PERMISSION_LOST held=yes" >>"$RD/phases.txt"
      phase_ok; return 0
    fi
    if grep 'end-of-half alert fired' "$RD/.flog" >/dev/null; then
      sed -n 's/.*tick PLAYING clock \([0-9]*\) s.*/\1/p' "$RD/.flog" >"$RD/.clocks"
      n="$(wc -l <"$RD/.clocks" | tr -d ' ')"
      first="$(head -n 1 "$RD/.clocks")"; last="$(tail -n 1 "$RD/.clocks")"
      if [ "${n:-0}" -ge 2 ] && [ "$last" -gt "$first" ]; then
        say "  exercise survived: clock $first s -> $last s, end-of-half alert fired"
        echo "  recovery-crash.outcome=survived clock=$first-$last alert=yes" >>"$RD/phases.txt"
        [ "$(pid_of)" = "$1" ] || say "  note: pid changed again during the Assert ($(pid_of))"
        phase_ok; return 0
      fi
      fail_phase "end-of-half alert without a rising clock after the restart"; return 1
    fi
    sleep 1; i=$((i + 1))
  done
  fail_phase "neither outcome within 100 s (no alert, no AUTO_END_PERMISSION_LOST end)"
  return 1
}
recovery_cleanup() {
  instrument "$1-cleanup" futbol.wear.phased.RecoveryCleanupTest || fail_phase "cleanup"
}
ph_recovery_crash() {
  local new="" i=0
  phase recovery-crash
  host_arrange recovery-crash || { fail_phase "arrange"; recovery_cleanup recovery-crash; return 0; }
  wadb logcat -c >/dev/null 2>&1 || true
  # S4: adb root is refused on the user image, so am crash (not am kill: it skips foreground-service processes).
  wadb shell am crash "$PKG" >>"$LOG" 2>&1 || true
  while [ $i -lt 30 ]; do
    new="$(pid_of)"
    flog
    if [ -n "$new" ] && [ "$new" != "$ARR_PID" ] && grep 'restarted by system' "$RD/.flog" >/dev/null; then break; fi
    sleep 1; i=$((i + 1))
  done
  say "  am crash: pid $ARR_PID -> ${new:-none} after ${i} s"
  if [ -z "$new" ] || [ "$new" = "$ARR_PID" ]; then
    fail_phase "no new PID within 30 s of am crash"
  elif ! grep 'restarted by system' "$RD/.flog" >/dev/null; then
    fail_phase "no 'restarted by system' line within 30 s"
  elif ! wait_log 20 'recovered [0-9]* entries with the running exercise'; then
    fail_phase "no recovery with the running exercise ($(grep -o 'recovered .*' "$RD/.flog" | head -n 1))"
  elif ! wait_log 10 'foreground on'; then
    fail_phase "not foreground after the restart"
  else
    say "  'restarted by system', recovered with the running exercise, foreground"
    echo "  recovery-crash.restart=pid $ARR_PID -> $new" >>"$RD/phases.txt"
    crash_outcome "$new"
  fi
  keep_log recovery-crash-restart
  wadb logcat -d -v time -s ActivityManager:I >"$RD/recovery-crash-am-logcat.txt" 2>&1 || true
  recovery_cleanup recovery-crash
}
ph_recovery_forcestop() {
  phase recovery-forcestop
  host_arrange recovery-forcestop || { fail_phase "arrange"; recovery_cleanup recovery-forcestop; return 0; }
  wadb shell am force-stop "$PKG" >>"$LOG" 2>&1 || true
  sleep 2
  if [ -n "$(pid_of)" ]; then fail_phase "process still running after am force-stop"; recovery_cleanup recovery-forcestop; return 0; fi
  say "  am force-stop: process gone; opening the app"
  wadb logcat -c >/dev/null 2>&1 || true
  wadb shell am start -W -n "$MAIN_ACT" >>"$LOG" 2>&1 || true
  if ! wait_log 30 'recovered [0-9]* entries'; then
    fail_phase "no recovery line within 30 s of opening the app"
  elif ! wait_log 10 'Match recovered shown'; then
    fail_phase "no 'Match recovered' shown"
  elif grep 'recovered [0-9]* entries with the running exercise' "$RD/.flog" >/dev/null; then
    echo "  recovery-forcestop.state=PLAYING" >>"$RD/phases.txt"
    say "  recovered with the running exercise; 'Match recovered' shown"
    if tick_and_alert; then phase_ok; fi
  elif grep 'entries without an exercise: LOST' "$RD/.flog" >/dev/null; then
    echo "  recovery-forcestop.state=SUMMARY end_reason=LOST" >>"$RD/phases.txt"
    say "  force-stop ended the exercise: recovered to Summary (LOST); 'Match recovered' shown"
    phase_ok
  else
    fail_phase "recovered with an unexpected end ($(grep -o 'recovered .*' "$RD/.flog" | head -n 1))"
  fi
  keep_log recovery-forcestop-open
  recovery_cleanup recovery-forcestop
}
ph_gate_permissions() {
  phase gate-permissions
  wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  set_perms
  say "  every runtime permission revoked before the process starts"
  instrument gate-permissions-assert futbol.wear.phased.GatePermissionsAssertTest || { fail_phase "assert"; return 0; }
  phase_ok
}
ph_hr_denied() {
  phase hr-denied
  wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  set_perms $OTHER_PERMS
  say "  heart-rate permission revoked, the rest granted, before the process starts"
  instrument hr-denied-assert futbol.wear.phased.HrDeniedAssertTest || { fail_phase "assert"; return 0; }
  phase_ok
}
# other-workout: needs a helper app that starts its own Health Services exercise. None is in
# the repository; OTHER_WORKOUT_APK (and OTHER_WORKOUT_PKG, its package) enable the phase.
ph_other_workout() {
  phase other-workout
  if [ -z "${OTHER_WORKOUT_APK:-}" ] || [ ! -f "${OTHER_WORKOUT_APK:-}" ] || [ -z "${OTHER_WORKOUT_PKG:-}" ]; then
    step "  SKIPPED: no helper app that owns an exercise (OTHER_WORKOUT_APK/OTHER_WORKOUT_PKG unset); the AnotherWorkout gate is covered by the JVM tests (StartGateTest) and the real-watch checklist (task 10.2)"
    echo "SKIP other-workout: no helper app" >>"$RD/phases.txt"
    return 0
  fi
  wadb install -r -g "$OTHER_WORKOUT_APK" >>"$LOG" 2>&1 || { fail_phase "helper install failed"; return 0; }
  wadb shell monkey -p "$OTHER_WORKOUT_PKG" -c android.intent.category.LAUNCHER 1 >>"$LOG" 2>&1 || true
  sleep 10
  wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  set_perms $ALL_PERMS
  instrument other-workout-assert futbol.wear.phased.OtherWorkoutAssertTest || fail_phase "assert"
  wadb uninstall "$OTHER_WORKOUT_PKG" >>"$LOG" 2>&1 || true
  case " $EMU_FAILED " in *" other-workout "*) ;; *) phase_ok ;; esac
}
# connected <module> <serial> [runner args as -P...]: connectedDebugAndroidTest on one device.
connected() {
  local m="$1" serial="$2" f
  shift 2
  step "$m: connectedDebugAndroidTest on $serial ($(avd_of "$serial"))"
  # AGP's connected tests honour ANDROID_SERIAL, so only the named device is used.
  if ! ANDROID_SERIAL="$serial" gradle ":$m:connectedDebugAndroidTest" "$@"; then
    grep -E '^(e: |FAILURE|\* What went wrong|  > )|FAILED|tests completed' "$LOG" | head -n 20 || true
    EMU_FAILED="$EMU_FAILED $m-connected"
  fi
  step "$(test_counts "$m")"
  if [ -n "${FUTBOL_RESULT_DIR:-}" ] && [ -d "$ANDROID_DIR/$m/build/reports/androidTests" ]; then
    # The watcher uploads only top-level files of FUTBOL_RESULT_DIR, so the report folder
    # goes there as one zip (plus the JUnit XML files, flattened).
    ( cd "$ANDROID_DIR/$m/build/reports" && zip -qr "$FUTBOL_RESULT_DIR/$m-androidTest-report.zip" androidTests ) \
      || say "warning: could not zip the :$m androidTest report"
    # File names come from the AVD ("Wear_OS_XL_Round(AVD) - 17"): only [A-Za-z0-9._-] are kept,
    # or the watcher does not upload them.
    find "$ANDROID_DIR/$m/build/outputs/androidTest-results" -name 'TEST-*.xml' 2>/dev/null \
      | while read -r f; do
          cp "$f" "$FUTBOL_RESULT_DIR/$(printf '%s' "$m-$(basename "$f")" | tr -c 'A-Za-z0-9._-' '_')"
        done
  fi
}
install_wear() {
  step "installing :wear debug and androidTest APKs on $WATCH"
  ANDROID_SERIAL="$WATCH" gradle_or_die "emu-test install" :wear:installDebug :wear:installDebugAndroidTest
}
run_phases() {
  install_wear
  ph_recovery_crash
  ph_recovery_forcestop
  ph_gate_permissions
  ph_hr_denied
  ph_other_workout
  wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  set_perms $ALL_PERMS
  wadb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true
  rm -f "$RD/.flog" "$RD/.clocks"
}
wear_selection() {
  local api
  api="$(wadb shell getprop ro.build.version.sdk 2>/dev/null | tr -d '\r')"
  step "wear: $WATCH avd=$(avd_of "$WATCH") api=$api selection=$SEL"
  [ "${api:-0}" -ge 37 ] 2>/dev/null || die "the Wear emulator must be Wear OS 7 / API 37 (got api ${api:-?}); set WEAR_AVD"
  : >"$RD/phases.txt"
  case "$SEL" in
    main|inproc)
      connected wear "$WATCH" -Pandroid.testInstrumentationRunnerArguments.notPackage=futbol.wear.phased \
        -Pandroid.testInstrumentationRunnerArguments.notClass=futbol.wear.RealMatchTest
      if [ "$SEL" = main ]; then
        if [ $((SECONDS - EMU_T0)) -gt 1100 ]; then
          EMU_FAILED="$EMU_FAILED phases-not-run"
          step "in-process step ended after 1100 s: phases not run; rerun with phased (android/emu-test.select)"
          return 0
        fi
        run_phases
      fi ;;
    phased) run_phases ;;
    real-match)
      install_wear
      if [ $((SECONDS - EMU_T0)) -gt 400 ]; then
        die "pre-match work took $((SECONDS - EMU_T0)) s (cap 400 s, watcher limit 1740 s): rerun warm (after a main run)"
      fi
      PHASE=real-match
      phase real-match
      wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
      # shellcheck disable=SC2086
      set_perms $ALL_PERMS
      if INSTR_LIMIT=1300 instrument real-match futbol.wear.RealMatchTest; then phase_ok; else fail_phase "RealMatchTest"; fi
      wadb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true ;;
    long-demo)
      install_wear
      PHASE=long-demo
      phase long-demo
      wadb shell am force-stop "$PKG" >/dev/null 2>&1 || true
      # shellcheck disable=SC2086
      set_perms $ALL_PERMS
      if INSTR_LIMIT=900 instrument long-demo futbol.wear.LongDemoMatchTest -e futbolLongDemo 1; then phase_ok; else fail_phase "LongDemoMatchTest"; fi
      wadb uninstall "$TEST_PKG" >>"$LOG" 2>&1 || true ;;
  esac
  cp "$RD/phases.txt" "$RD/emu-test-phases.txt" 2>/dev/null || true
}

# --- main ---
cmd="${1:-help}"
[ $# -gt 0 ] && shift
case "$cmd" in
  help|-h|--help) usage; exit 0 ;;
  core-test|cross-core-test|jvm-test|shots|lint|assemble|emu-test) ;;
  *) usage >&2; echo "android.sh: error: unknown command '$cmd'" >&2; exit 1 ;;
esac
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/$cmd.log"
: >"$LOG"
if [ -n "${FUTBOL_RESULT_DIR:-}" ]; then
  mkdir -p "$FUTBOL_RESULT_DIR"
  SUMMARY="$FUTBOL_RESULT_DIR/summary.txt"
  : >"$SUMMARY"
fi
# Exit path (pass, die, needs_user, signals): device policy cleanup first (it logs to $LOG), then the log copy.
on_exit() {
  local rc=$?
  trap - EXIT
  set +e
  sync_restore_forward
  md_cleanup
  if [ -n "${FUTBOL_RESULT_DIR:-}" ]; then cp "$LOG" "$FUTBOL_RESULT_DIR/android-$cmd.log" 2>/dev/null; fi
  exit "$rc"
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
SUMMARY_OR_NULL="${SUMMARY:-/dev/null}"
if [ "$cmd" = emu-test ]; then
  # First result line: the selection read from android/emu-test.select (absent = main).
  if ! SEL="$(emu_select "$ANDROID_DIR/emu-test.select")"; then
    die "android/emu-test.select holds '$SEL'; use one of: $EMU_SELECTIONS"
  fi
  say "selection: $SEL (android/emu-test.select$([ -f "$ANDROID_DIR/emu-test.select" ] || echo ' absent'))"
  RD="${FUTBOL_RESULT_DIR:-$LOG_DIR/emu-test}"
  mkdir -p "$RD"
  EMU_T0=$SECONDS
fi
say "android.sh $cmd (log: ${LOG#"$PROJECT_ROOT"/})"
setup_env
case "$cmd" in
  core-test) cmd_core_test ;;
  cross-core-test) cmd_cross_core_test ;;
  jvm-test)  cmd_jvm_test ;;
  shots)     cmd_shots "$@" ;;
  lint)      cmd_lint ;;
  assemble)  cmd_assemble ;;
  emu-test)  cmd_emu_test ;;
esac
