#!/usr/bin/env bash
# Build and test helper for android/ (Wear_App :wear, Android_Companion :phone, Android_Core :core).
#
# Usage: scripts/android.sh <core-test|jvm-test|shots [record]|lint|assemble|emu-test|help>
#
# Every command writes the full Gradle output to bin/android/<command>.log and prints a short summary.
# When the Mac watcher runs a command for a Mailbox word (android-emu-test), it sets FUTBOL_RESULT_DIR;
# summary.txt and the log are then also written there (and uploaded to the Build_Host).
# Commands whose modules have no tests yet succeed with "no tests yet".
#
# Exit status: 0 pass, 1 fail or error, 3 a step needs the user (summary line "needs-user: <step>").
# One device set at a time (16 GB Mac): emu-test shuts down every Booted Apple simulator and every
# emulator it does not need before it starts, and stops all emulators on exit (also on failure).
# Normal shutdowns only (adb emu kill, simctl shutdown); AVD data and the Wear-phone pairing stay.
# KEEP_DEVICES=1 turns all stopping off. On the Mac, Gradle runs with --max-workers=4, -Xmx2g and
# no daemon. See scripts/lib/mac-devices.sh and docs/testing.md.
# Must stay compatible with macOS /bin/bash 3.2 (the Mac watcher runs it with `bash`).
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/mac-devices.sh
. "$PROJECT_ROOT/scripts/lib/mac-devices.sh"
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
  core-test      Android_Core JVM tests (:core:test, kotlin.test on JUnit 5).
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
                 simulator and every emulator the run does not need is shut down; afterwards all
                 emulators are stopped (adb emu kill: a normal shutdown that keeps the AVD data
                 and the Wear/phone pairing; never wipe-data). KEEP_DEVICES=1 skips all stopping.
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
# test_counts <module>: sums tests/failures/skipped over the module's JUnit XML reports.
test_counts() {
  local files
  files="$(find "$ANDROID_DIR/$1/build" -path '*test-results*' -name 'TEST-*.xml' 2>/dev/null || true)"
  [ -n "$files" ] || { echo "$1: no test reports"; return 0; }
  # shellcheck disable=SC2086
  cat $files | sed -n 's/.*<testsuite [^>]*tests="\([0-9]*\)"[^>]*skipped="\([0-9]*\)"[^>]*failures="\([0-9]*\)"[^>]*errors="\([0-9]*\)".*/\1 \2 \3 \4/p' \
    | awk -v m="$1" '{t+=$1; s+=$2; f+=$3+$4} END {printf "%s: %d tests, %d failures, %d skipped\n", m, t, f, s}'
}
no_tests_yet() { say "$1: no tests yet"; say "RESULT: PASS"; exit 0; }

cmd_core_test() {
  gradle_or_die "core-test" :core:test   # compiles :core even when it has no tests yet
  has_src core/src/test || no_tests_yet "core-test (:core has no tests in android/core/src/test)"
  say "$(test_counts core)"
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
  command -v adb >/dev/null || needs_user "adb not found in $ANDROID_HOME/platform-tools (Android Studio > Settings > Android SDK > SDK Tools: Android SDK Platform-Tools)"
  WATCH=""; PHONE=""
  find_devices
  # One device set at a time. Needed: the emulator of each module that has androidTest sources
  # (none yet: then nothing stays running, and nothing is started below).
  keep=""
  case "$mods" in *wear*) keep="$keep $WATCH" ;; esac
  case "$mods" in *phone*) keep="$keep $PHONE" ;; esac
  MD_CLEAN_ANDROID=1; md_arm
  stop_apple_simulators
  # shellcheck disable=SC2086
  stop_android_emulators $keep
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
  for m in $mods; do
    if [ "$m" = wear ]; then serial="$WATCH"; else serial="$PHONE"; fi
    say "$m: connectedDebugAndroidTest on $serial ($(avd_of "$serial"))"
    # AGP's connected tests honour ANDROID_SERIAL, so only the named device is used.
    ANDROID_SERIAL="$serial" gradle_or_die "emu-test :$m" ":$m:connectedDebugAndroidTest"
    say "$(test_counts "$m")"
    if [ -n "${FUTBOL_RESULT_DIR:-}" ] && [ -d "$ANDROID_DIR/$m/build/reports/androidTests" ]; then
      # The watcher uploads only top-level files of FUTBOL_RESULT_DIR, so the report folder
      # goes there as one zip (plus the JUnit XML files, flattened).
      ( cd "$ANDROID_DIR/$m/build/reports" && zip -qr "$FUTBOL_RESULT_DIR/$m-androidTest-report.zip" androidTests ) \
        || say "warning: could not zip the :$m androidTest report"
      find "$ANDROID_DIR/$m/build/outputs/androidTest-results" -name 'TEST-*.xml' 2>/dev/null \
        | while read -r serial; do cp "$serial" "$FUTBOL_RESULT_DIR/$m-$(basename "$serial")"; done
    fi
  done
  say "emulators are stopped on exit (KEEP_DEVICES=1 keeps them)"
  say "RESULT: PASS"
}

# --- main ---
cmd="${1:-help}"
[ $# -gt 0 ] && shift
case "$cmd" in
  help|-h|--help) usage; exit 0 ;;
  core-test|jvm-test|shots|lint|assemble|emu-test) ;;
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
  md_cleanup
  if [ -n "${FUTBOL_RESULT_DIR:-}" ]; then cp "$LOG" "$FUTBOL_RESULT_DIR/android-$cmd.log" 2>/dev/null; fi
  exit "$rc"
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
say "android.sh $cmd (log: ${LOG#"$PROJECT_ROOT"/})"
setup_env
case "$cmd" in
  core-test) cmd_core_test ;;
  jvm-test)  cmd_jvm_test ;;
  shots)     cmd_shots "$@" ;;
  lint)      cmd_lint ;;
  assemble)  cmd_assemble ;;
  emu-test)  cmd_emu_test ;;
esac
