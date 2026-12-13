#!/usr/bin/env bash
# Fake-binary checks of the "one device set at a time" policy (scripts/lib/mac-devices.sh),
# run on Linux or macOS: scripts/lib/test-mac-devices.sh
# Copies scripts/ into a temp project root and puts fake uname (Darwin), adb, xcrun,
# xcodebuild, xcodegen, pgrep, open, codesign and gradlew first on PATH. Each fake logs its
# calls to $FAKE/calls.log; simulator and emulator state lives in files. Must stay bash 3.2 compatible.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
ROOT="$T/proj"; FAKE="$T/fake"; BIN="$FAKE/bin"
W=70897C5B-1E88-44D8-A496-8FC324C0B6D5      # pinned watch
P=D1A97816-D24B-4A8B-8A6B-1B86BF5D2B4E      # its paired phone
O=AAAAAAAA-1111-2222-3333-444444444444      # another phone
OW=BBBBBBBB-1111-2222-3333-444444444444     # another watch
mkdir -p "$ROOT/scripts" "$ROOT/apple/FutbolCore" "$ROOT/android/wear" "$ROOT/android/phone" "$BIN" \
  "$ROOT/apple/build/DerivedData/Build/Products/Debug-iphonesimulator/FutbolPhone.app" \
  "$ROOT/apple/build/DerivedData/Build/Products/Debug-watchsimulator/FutbolWatch.app" \
  "$FAKE/jdk/bin" "$FAKE/sdk/platforms" "$FAKE/sdk/platform-tools"
cp -R "$HERE/scripts/." "$ROOT/scripts/"
: >"$ROOT/apple/project.yml"; echo 'int x;' >"$FAKE/shim.m"
cat >"$FAKE/jdk/bin/java" <<'EOF'
#!/bin/sh
echo 'openjdk version "21.0.1" 2023-10-17' >&2
EOF
cp "$FAKE/jdk/bin/java" "$FAKE/jdk/bin/javac"
cat >"$ROOT/android/gradlew" <<'EOF'
#!/bin/sh
echo "gradlew $*" >>"$FAKE/calls.log"
[ -z "${GRADLE_FAIL:-}" ] || { n=$((n + 1)); echo "FAILURE: Build failed"; exit 1; }
mkdir -p wear/build/outputs/apk/debug; echo apk >wear/build/outputs/apk/debug/w.apk
EOF
cat >"$BIN/uname" <<'EOF'
#!/bin/sh
[ "$1" = -s ] && { echo Darwin; exit 0; }
exec "$REAL_UNAME" "$@"
EOF
cat >"$BIN/adb" <<'EOF'
#!/bin/sh
echo "adb $*" >>"$FAKE/calls.log"
if [ "$1" = devices ]; then echo "List of devices attached"; while read -r s a; do echo "$s	device"; done <"$FAKE/emus"; exit 0; fi
if [ "$1" = -s ]; then s="$2"; shift 2
  case "$*" in
    "emu kill") grep -vx "$s .*" "$FAKE/emus" >"$FAKE/emus.n"; mv "$FAKE/emus.n" "$FAKE/emus" ;;
    "emu avd name") grep "^$s " "$FAKE/emus" | cut -d' ' -f2 ;;
    *getprop*characteristics*) echo watch ;;
    *getprop*) echo 1 ;;
  esac
fi
exit 0
EOF
cat >"$BIN/xcrun" <<'EOF'
#!/usr/bin/env bash
echo "xcrun $*" >>"$FAKE/calls.log"
st() { grep -qx "$1" "$FAKE/booted" 2>/dev/null && echo Booted || echo Shutdown; }
case "$1 $2" in
  "simctl list")
    case "$3" in
      pairs) echo "== Device Pairs =="; echo "CCCCCCCC-1111-2222-3333-444444444444 (active, connected)"
             echo "    Watch: Apple Watch Series 12 (42mm) ($W) ($(st $W))"; echo "    Phone: iPhone 17 ($P) ($(st $P))" ;;
      *) echo "== Devices =="; echo "-- iOS 27.2 --"
         echo "    iPhone 17 ($P) ($(st $P))"; echo "    iPhone 17 Pro ($O) ($(st $O))"
         echo "-- watchOS 27.2 --"
         echo "    Apple Watch Series 12 (42mm) ($W) ($(st $W))"; echo "    Apple Watch Ultra ($OW) ($(st $OW))" ;;
    esac ;;
  "simctl boot") grep -qx "$3" "$FAKE/booted" || echo "$3" >>"$FAKE/booted" ;;
  "simctl shutdown") grep -vx "$3" "$FAKE/booted" >"$FAKE/booted.n"; mv "$FAKE/booted.n" "$FAKE/booted" ;;
  "simctl spawn")
    d="$3"; shift 3
    case "$1 $2" in
      "launchctl setenv") echo "$4" >"$FAKE/env-$d" ;;
      "launchctl getenv") cat "$FAKE/env-$d" 2>/dev/null ;;
      "launchctl unsetenv") rm -f "$FAKE/env-$d" ;;
      "launchctl list") ;;
    esac ;;
  "-sdk iphonesimulator"|"-sdk watchsimulator") for a in "$@"; do last="$a"; done; : >"$last"; for a in "$@"; do [ "$prev" = -o ] && : >"$a"; prev="$a"; done ;;
  swift*|"swift test") ;;
esac
exit 0
EOF
cat >"$BIN/xcodebuild" <<'EOF'
#!/bin/sh
echo "xcodebuild $*" >>"$FAKE/calls.log"
[ "$1" = -version ] && { echo "Xcode 27.0"; exit 0; }
case "$1" in test-without-building)
  [ -z "${XCODE_BOOTS_PHONE:-}" ] || echo "$P" >>"$FAKE/booted"   # Xcode boots the paired phone itself
  echo "Executed 1 test, with 0 failures"
  [ -z "${XB_FAIL:-}" ] || exit 65 ;; esac
exit 0
EOF
cat >"$BIN/xcodegen" <<'EOF'
#!/bin/sh
[ "$1" = --version ] && { echo "Version: 2.49.0"; exit 0; }
mkdir -p Futbol.xcodeproj
EOF
printf '#!/bin/sh\nexit 0\n' >"$BIN/pgrep"
printf '#!/bin/sh\nexit 0\n' >"$BIN/open"
printf '#!/bin/sh\nexit 0\n' >"$BIN/codesign"
printf '#!/bin/sh\nexit 0\n' >"$BIN/pkill"
chmod +x "$BIN"/* "$FAKE/jdk/bin"/* "$ROOT/android/gradlew"
cp "$BIN/adb" "$FAKE/sdk/platform-tools/adb"
REAL_UNAME="$(command -v uname)"; export FAKE P W O OW REAL_UNAME

fails=0; n=0
okp() { n=$((n + 1)); echo "ok   $*"; }
reset() { # <booted udids...>; emulators: wear + phone
  : >"$FAKE/calls.log"; : >"$FAKE/booted"; rm -f "$FAKE"/env-*
  for u in "$@"; do echo "$u" >>"$FAKE/booted"; done
  printf 'emulator-5580 Wear_OS_XL_Round\nemulator-5554 Pixel_3a_API_34\n' >"$FAKE/emus"
}
run_apple() { # <env assignments...> -- <command>
  ( PATH="$BIN:$PATH" FUTBOL_RESULT_DIR="$T/out" SHIM_UNUSED=1 WCD_SHIM_SRC="$FAKE/shim.m" env "$@" bash "$ROOT/scripts/apple.sh" "${CMD_ARG}" ) >"$T/stdout" 2>&1
}
check() { # <name> <expected-exit-ok(0/1)> and conditions via grep on calls.log: "+pat" must match, "-pat" must not
  local name="$1" pat
  shift
  n=$((n + 1))
  for pat in "$@"; do
    case "$pat" in
      +*) grep -qE -- "${pat#+}" "$FAKE/calls.log" || { echo "FAIL $name: missing call /${pat#+}/"; fails=$((fails + 1)); return; } ;;
      -*) ! grep -qE -- "${pat#-}" "$FAKE/calls.log" || { echo "FAIL $name: unexpected call /${pat#-}/"; fails=$((fails + 1)); return; } ;;
    esac
  done
  echo "ok   $name"
}
count() { grep -cE -- "$1" "$FAKE/calls.log" || true; }
exp_count() { # <name> <pattern> <n>
  n=$((n + 1))
  if [ "$(count "$2")" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: /$2/ x$(count "$2"), want $3"; fails=$((fails + 1)); fi
}
STOP="emu kill|simctl shutdown"
APPLE_LOG="$ROOT/../out/apple-watch-test.log"

export PATH="$BIN:$PATH"
# 1. watch-test, everything booted: stop emulators, the phone and the other sims; keep the watch.
reset $W $P $O $OW; CMD_ARG=watch-test run_apple HOME="$T"
check "watch-test: emulators killed" "+adb -s emulator-5580 emu kill" "+adb -s emulator-5554 emu kill"
check "watch-test: others shut down, pinned watch kept" "+simctl shutdown $P" "+simctl shutdown $O" "+simctl shutdown $OW" "-simctl shutdown $W"
grep -q 'devices: stopped 5, booted 0, shut down 0 after' "$T/out/apple-watch-test.log" && okp "watch-test: log summary" || { n=$((n + 1)); echo "FAIL watch-test summary: $(grep devices: "$T/out/apple-watch-test.log" | tail -n 2)"; fails=$((fails + 1)); }
grep -q '^devices: stopped' "$T/out/summary.txt" && [ "$(tail -n 1 "$T/out/summary.txt" | cut -c1-8)" = "Full log" ] && okp "watch-test: summary ends with Full log" || { n=$((n + 1)); echo "FAIL summary tail"; fails=$((fails + 1)); }
grep -q -- '-parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1' "$FAKE/calls.log" && okp "watch-test: xcodebuild limits" || { n=$((n + 1)); echo "FAIL limits"; fails=$((fails + 1)); }
# 2. watch-test, watch not booted, Xcode boots the phone by itself: both shut down at exit.
reset $O; CMD_ARG=watch-test run_apple HOME="$T" XCODE_BOOTS_PHONE=1
check "watch-test: shut down after (watch booted by the run, phone booted by Xcode)" "+simctl shutdown $W" "+simctl shutdown $P" "+simctl shutdown $O"
[ ! -s "$FAKE/booted" ] && okp "watch-test: nothing left booted" || { n=$((n + 1)); echo "FAIL left booted: $(cat "$FAKE/booted")"; fails=$((fails + 1)); }
# 3. failing tests: exit status 1 and the EXIT cleanup still runs.
reset; CMD_ARG=watch-test run_apple HOME="$T" XB_FAIL=1; rc=$?
[ $rc -eq 1 ] && okp "watch-test failure: exit 1" || { n=$((n + 1)); echo "FAIL exit $rc"; fails=$((fails + 1)); }
check "watch-test failure: watch shut down by EXIT trap" "+simctl shutdown $W"
# 4. watch-ui-test
reset $W $P; CMD_ARG=watch-ui-test run_apple HOME="$T"
check "watch-ui-test: phone shut down, watch kept, emulators killed" "+simctl shutdown $P" "-simctl shutdown $W" "+emu kill"
# 4b. KEEP_PHONE=1
reset $W $P; CMD_ARG=watch-test run_apple HOME="$T" KEEP_PHONE=1
check "watch-test KEEP_PHONE=1: phone and watch kept" "-simctl shutdown" "+emu kill"
# 5. ios-test: phone only.
reset $W $P $O; CMD_ARG=ios-test run_apple HOME="$T"
check "ios-test: watch and others shut down, phone kept" "+simctl shutdown $W" "+simctl shutdown $O" "-simctl shutdown $P" "+emu kill"
# 6. sync-e2e: both kept.
mkdir -p "$ROOT/apple"; echo none >"$ROOT/apple/e2e.select"   # an absent selection fails (D15)
reset $W $P $O; CMD_ARG=sync-e2e run_apple HOME="$T"
rm -f "$ROOT/apple/e2e.select"
check "sync-e2e: both kept, other shut down" "-simctl shutdown $W" "-simctl shutdown $P" "+simctl shutdown $O" "+emu kill"
# 7. KEEP_DEVICES=1
reset $W $P $O; CMD_ARG=watch-test run_apple HOME="$T" KEEP_DEVICES=1
check "KEEP_DEVICES=1 (apple): nothing stopped" "-emu kill" "-simctl shutdown"
# 8. core-test and gen: no device calls.
reset $W $P $O; CMD_ARG=core-test run_apple HOME="$T"
check "core-test: no device stops, swift -j 4" "-emu kill" "-simctl shutdown" "+xcrun swift test -j 4"
# 9. android emu-test (no androidTest sources): sims shut down, emulators killed, gradle limited.
run_android() { ( PATH="$BIN:$PATH" FUTBOL_RESULT_DIR="$T/out" JAVA_HOME="$FAKE/jdk" ANDROID_HOME="$FAKE/sdk" env "$@" bash "$ROOT/scripts/android.sh" emu-test ) >"$T/stdout" 2>&1; }
reset $W $P $O
run_android HOME="$T"; rc=$?
check "emu-test: sims shut down, emulators killed" "+simctl shutdown $W" "+simctl shutdown $P" "+simctl shutdown $O" "+adb -s emulator-5580 emu kill" "+adb -s emulator-5554 emu kill" "+gradlew --no-daemon --console=plain --max-workers=4 -Dorg.gradle.jvmargs=-Xmx2g"
[ ! -s "$FAKE/emus" ] && okp "emu-test: no emulator left" || { n=$((n + 1)); echo "FAIL emulators left: $(cat "$FAKE/emus")"; fails=$((fails + 1)); }
grep -q '^devices: stopped' "$T/out/android-emu-test.log" && okp "emu-test: log summary" || { n=$((n + 1)); echo "FAIL emu-test log: $(tail -n 3 "$T/out/android-emu-test.log")"; fails=$((fails + 1)); }
# 10. gradle failure: exit 1, emulators still stopped by the EXIT trap (a module with androidTest keeps its emulator until exit).
mkdir -p "$ROOT/android/wear/src/androidTest"; echo 'class T' >"$ROOT/android/wear/src/androidTest/T.kt"
reset $W; GRADLE_FAIL=1 run_android HOME="$T"; rc=$?
[ $rc -eq 1 ] && okp "emu-test failure: exit 1" || { n=$((n + 1)); echo "FAIL emu-test exit $rc"; fails=$((fails + 1)); }
check "emu-test failure: phone emulator stopped before, wear kept until exit, then killed" "+adb -s emulator-5554 emu kill" "+adb -s emulator-5580 emu kill" "+simctl shutdown $W"
exp_count "emu-test failure: each emulator killed once" "emu kill" 2
rm -rf "$ROOT/android/wear/src"
# 11. KEEP_DEVICES=1 (android)
reset $W; run_android HOME="$T" KEEP_DEVICES=1
check "KEEP_DEVICES=1 (android): nothing stopped" "-emu kill" "-simctl shutdown"

# 12. Linux: every helper is a no-op (fake adb/xcrun present, nothing may be called).
reset $W $P $O
( export MD_OS=Linux LOG="$T/linux.log"; . "$ROOT/scripts/lib/mac-devices.sh"
  md_claim_sims "$W"; stop_android_emulators; stop_apple_simulators; MD_CLEAN_ANDROID=1; md_cleanup )
check "Linux: helpers are no-ops" "-emu kill" "-simctl shutdown" "-adb devices" "-simctl list"
echo "$((n)) checks, $fails failed"
[ "$fails" -eq 0 ]
