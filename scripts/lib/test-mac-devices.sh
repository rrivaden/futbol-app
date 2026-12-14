#!/usr/bin/env bash
# Fake-binary checks of the "one device set at a time" policy (scripts/lib/mac-devices.sh),
# run on Linux or macOS: scripts/lib/test-mac-devices.sh
# Copies scripts/ into a temp project root and puts fake uname (Darwin), adb, emulator, xcrun,
# xcodebuild, xcodegen, pgrep, open, osascript, codesign and gradlew first on PATH. Each fake logs
# its calls to $FAKE/calls.log; simulator and emulator state lives in files. The GUI apps
# (DeviceHub, Simulator) and the emulator processes (qemu-system-aarch64 ... -avd <name>) are real
# dummy processes (sleep, in their own process group, like an app started by launchd), listed in
# $FAKE/procs as "<pid> <name> <command line>"; the fake pgrep reads that list, and the scripts
# stop them with the real kill. Must stay bash 3.2 compatible.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"
procs_kill() { # stop every dummy process started by fakeproc
  local pid rest
  [ -f "$T/fake/procs" ] || return 0
  while read -r pid rest; do kill -KILL "$pid" 2>/dev/null; done <"$T/fake/procs"
  : >"$T/fake/procs"
}
trap 'procs_kill; [ -n "${KEEP_T:-}" ] || rm -rf "$T"' EXIT
export MD_SETTLE=0 MD_GUI_WAIT=5   # no pause between a cleanup round and its check
ROOT="$T/proj"; FAKE="$T/fake"; BIN="$FAKE/bin"
W=70897C5B-1E88-44D8-A496-8FC324C0B6D5      # pinned watch
P=D1A97816-D24B-4A8B-8A6B-1B86BF5D2B4E      # its paired phone
O=AAAAAAAA-1111-2222-3333-444444444444      # another phone
OW=BBBBBBBB-1111-2222-3333-444444444444     # another watch
mkdir -p "$ROOT/scripts" "$ROOT/apple/FutbolCore" "$ROOT/android/wear" "$ROOT/android/phone" "$BIN" \
  "$ROOT/apple/build/DerivedData/Build/Products/Debug-iphonesimulator/FutbolPhone.app" \
  "$ROOT/apple/build/DerivedData/Build/Products/Debug-watchsimulator/FutbolWatch.app" \
  "$FAKE/jdk/bin" "$FAKE/sdk/platforms" "$FAKE/sdk/platform-tools" "$FAKE/sdk/emulator"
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
# fakeproc <name> <command line>: start a dummy process for an app or an emulator (own process
# group, so killing the action's group does not stop it); prints its pid.
cat >"$BIN/fakeproc" <<'EOF'
#!/usr/bin/env bash
set -m
sleep 600 </dev/null >/dev/null 2>&1 &
echo "$! $*" >>"$FAKE/procs"
echo "$!"
EOF
cat >"$BIN/pgrep" <<'EOF'
#!/bin/sh
# pgrep -x <name> | -f <regex> over $FAKE/procs (live pids only); anything else (-P): no match.
alive() {
  if [ -r "/proc/$1/status" ]; then ! grep -q '^State:[[:space:]]*Z' "/proc/$1/status"; return; fi
  kill -0 "$1" 2>/dev/null
}
mode="$1"; pat="${2:-}"; rc=1
case "$mode" in -x|-f) ;; *) exit 1 ;; esac
[ -f "$FAKE/procs" ] || exit 1
while read -r pid name cmd; do
  alive "$pid" || continue
  if [ "$mode" = -x ]; then [ "$name" = "$pat" ] || continue
  else printf '%s\n' "$name $cmd" | grep -Eq -- "$pat" || continue; fi
  echo "$pid"; rc=0
done <"$FAKE/procs"
exit $rc
EOF
cat >"$BIN/adb" <<'EOF'
#!/bin/sh
echo "adb $*" >>"$FAKE/calls.log"
if [ "$1" = devices ]; then echo "List of devices attached"; while read -r s a; do echo "$s	device"; done <"$FAKE/emus"; exit 0; fi
if [ "$1" = -s ]; then s="$2"; shift 2
  case "$*" in
    "emu kill") grep -vx "$s .*" "$FAKE/emus" >"$FAKE/emus.n"; mv "$FAKE/emus.n" "$FAKE/emus"
                for p in $(awk -v pt="-port ${s#emulator-}" 'index($0, pt) {print $1}' "$FAKE/procs" 2>/dev/null); do kill "$p" 2>/dev/null; done ;;
    "emu avd name") grep "^$s " "$FAKE/emus" | cut -d' ' -f2 ;;
    *getprop*characteristics*) grep "^$s " "$FAKE/emus" | grep -q Wear && echo watch || echo phone ;;
    *getprop*boot_completed*) grep -q "^$s " "$FAKE/emus" && echo 1 || echo 0 ;;
    *getprop*) echo 1 ;;
  esac
fi
exit 0
EOF
# emulator -list-avds | -avd <name> -port <port> ...: registers emulator-<port> and a qemu process.
cat >"$FAKE/sdk/emulator/emulator" <<'EOF'
#!/bin/sh
echo "emulator $*" >>"$FAKE/calls.log"
[ "$1" = -list-avds ] && { printf 'Wear_OS_XL_Round\nPixel_3a_API_34\n'; exit 0; }
fakeproc qemu-system-aarch64 "qemu-system-aarch64 -avd $2 -port $4" >/dev/null
echo "emulator-$4 $2" >>"$FAKE/emus"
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
  "simctl shutdown")
    # $FAKE/reboot-<udid>: something (Device Hub) boots it again right after this shutdown, once.
    if [ -f "$FAKE/reboot-$3" ]; then rm -f "$FAKE/reboot-$3"; exit 0; fi
    grep -vx "$3" "$FAKE/booted" >"$FAKE/booted.n"; mv "$FAKE/booted.n" "$FAKE/booted" ;;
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
  [ ! -f "$FAKE/xb-hang" ] || sleep 600   # a test run that hangs until the watcher kills the action
  echo "Executed 1 test, with 0 failures"
  [ -z "${XB_FAIL:-}" ] || exit 65 ;; esac
exit 0
EOF
cat >"$BIN/xcodegen" <<'EOF'
#!/bin/sh
[ "$1" = --version ] && { echo "Version: 2.49.0"; exit 0; }
mkdir -p Futbol.xcodeproj
EOF
# open: the simulator GUI starts (FAKE_GUI=DeviceHub, the default, or Simulator; none: it fails).
cat >"$BIN/open" <<'EOF'
#!/bin/sh
echo "open $*" >>"$FAKE/calls.log"
app="${FAKE_GUI:-DeviceHub}"
[ "$app" = none ] && exit 1
fakeproc "$app" "/Applications/Xcode.app/Contents/Applications/$app.app/Contents/MacOS/$app" >/dev/null
EOF
cat >"$BIN/osascript" <<'EOF'
#!/bin/sh
echo "osascript $*" >>"$FAKE/calls.log"
cat >/dev/null
exit 0
EOF
printf '#!/bin/sh\nexit 0\n' >"$BIN/codesign"
printf '#!/bin/sh\nexit 0\n' >"$BIN/pkill"
chmod +x "$BIN"/* "$FAKE/jdk/bin"/* "$ROOT/android/gradlew" "$FAKE/sdk/emulator/emulator"
cp "$BIN/adb" "$FAKE/sdk/platform-tools/adb"
REAL_UNAME="$(command -v uname)"; export FAKE P W O OW REAL_UNAME

fails=0; n=0
okp() { n=$((n + 1)); echo "ok   $*"; }
reset() { # <booted udids...>; emulators: wear + phone; no GUI app or emulator process running
  procs_kill
  : >"$FAKE/calls.log"; : >"$FAKE/booted"; rm -f "$FAKE"/env-* "$FAKE"/reboot-* "$FAKE/xb-hang"
  for u in "$@"; do echo "$u" >>"$FAKE/booted"; done
  printf 'emulator-5580 Wear_OS_XL_Round\nemulator-5554 Pixel_3a_API_34\n' >"$FAKE/emus"
}
running() { [ -n "$(PATH="$BIN:$PATH" pgrep "$@")" ]; }   # running -x DeviceHub | -f <regex>
ok_if() { # <name> <command...>: one check that passes when the command succeeds
  local name="$1"; shift
  n=$((n + 1))
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}
not() { ! "$@"; }
booted_now() { grep -qx "$1" "$FAKE/booted"; }
emu_now() { grep -q "^$1 " "$FAKE/emus"; }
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
# 10. gradle failure: exit 1; the phone emulator (not needed) is stopped before; the Wear emulator
# (needed, running before the run) is left running at the end.
mkdir -p "$ROOT/android/wear/src/androidTest"; echo 'class T' >"$ROOT/android/wear/src/androidTest/T.kt"
reset $W; GRADLE_FAIL=1 run_android HOME="$T"; rc=$?
[ $rc -eq 1 ] && okp "emu-test failure: exit 1" || { n=$((n + 1)); echo "FAIL emu-test exit $rc"; fails=$((fails + 1)); }
check "emu-test failure: phone emulator stopped before, wear (running before) kept" "+adb -s emulator-5554 emu kill" "-adb -s emulator-5580 emu kill" "+simctl shutdown $W"
exp_count "emu-test failure: one emulator killed" "emu kill" 1
# 10b. same, no emulator running: the run starts the Wear emulator and stops it on exit.
reset; : >"$FAKE/emus"; GRADLE_FAIL=1 run_android HOME="$T"
check "emu-test, emulator started by the run: started, then killed" "+emulator -avd Wear_OS_XL_Round" "+adb -s emulator-5580 emu kill"
ok_if "emu-test, emulator started by the run: gone from adb" not emu_now emulator-5580
ok_if "emu-test, emulator started by the run: no qemu process left" not running -f 'qemu-system.* -avd '
rm -rf "$ROOT/android/wear/src"
# 11. KEEP_DEVICES=1 (android)
reset $W; run_android HOME="$T" KEEP_DEVICES=1
check "KEEP_DEVICES=1 (android): nothing stopped" "-emu kill" "-simctl shutdown"

# 12. Linux: every helper is a no-op (fake adb/xcrun present, nothing may be called).
reset $W $P $O
( export MD_OS=Linux LOG="$T/linux.log"; . "$ROOT/scripts/lib/mac-devices.sh"
  md_claim_sims "$W"; stop_android_emulators; stop_apple_simulators; md_snapshot; md_cleanup )
check "Linux: helpers are no-ops" "-emu kill" "-simctl shutdown" "-adb devices" "-simctl list"
reset $W $P $O
( export MD_OS=Linux LOG="$T/linux.log"
  bash "$ROOT/scripts/lib/mac-sweep.sh" before "$T/state" && bash "$ROOT/scripts/lib/mac-sweep.sh" after "$T/state" ) >"$T/sweep.out" 2>&1
check "Linux: mac-sweep is a no-op" "-emu kill" "-simctl" "-adb"
grep -q '^devices after cleanup: not checked' "$T/sweep.out" && okp "Linux: mac-sweep says not checked" || { n=$((n + 1)); echo "FAIL Linux sweep: $(cat "$T/sweep.out")"; fails=$((fails + 1)); }

# --- Leftovers after an action (user report 2026-12-14: simulators, emulators and Device Hub
# stay running on the Mac after Mailbox actions). ---
# 13. watch-test opens Device Hub (it was not running): it is quit again at exit, and the log
# ends with the check line.
reset; CMD_ARG=watch-test run_apple HOME="$T"
ok_if "watch-test: the run opened DeviceHub" grep -q '^open ' "$FAKE/calls.log"
ok_if "watch-test: DeviceHub opened by the run is quit at exit" not running -x DeviceHub
ok_if "watch-test: watch booted by the run is shut down" not booted_now $W
ok_if "watch-test: script check line, nothing left" grep -q '^devices after cleanup (script): booted simulators: none; emulators: none; DeviceHub: not running; Simulator: not running; left over from this run: none$' "$APPLE_LOG"
ok_if "watch-test: no osascript (a quit Apple event could raise a permission prompt)" not grep -q '^osascript' "$FAKE/calls.log"
# 14. Device Hub and the watch were running before: both are left running.
reset $W; PATH="$BIN:$PATH" fakeproc DeviceHub /Applications/Xcode.app/Contents/Applications/DeviceHub.app/Contents/MacOS/DeviceHub >/dev/null
CMD_ARG=watch-test run_apple HOME="$T"
ok_if "watch-test: DeviceHub running before is left running" running -x DeviceHub
ok_if "watch-test: watch running before is left booted" booted_now $W
ok_if "watch-test: check line marks them from before" grep -q "^devices after cleanup (script): booted simulators: $W (from before); emulators: none; DeviceHub: running (from before); Simulator: not running; left over from this run: none\$" "$APPLE_LOG"
# 15. Simulator.app (Xcode 26 and older) opened by the run is quit too.
reset; CMD_ARG=watch-test run_apple HOME="$T" FAKE_GUI=Simulator
ok_if "watch-test: Simulator.app opened by the run is quit at exit" not running -x Simulator
# 16. a simulator booted again right after its shutdown (Device Hub) is caught by the next round.
reset; touch "$FAKE/reboot-$W"; CMD_ARG=watch-test run_apple HOME="$T"
ok_if "watch-test: watch booted again after the first shutdown is shut down in round 2" not booted_now $W
exp_count "watch-test: two shutdowns of the watch" "simctl shutdown $W" 2
# 17. ios-test that fails: the phone it booted and Device Hub are stopped.
reset; CMD_ARG=ios-test run_apple HOME="$T" XB_FAIL=1
ok_if "ios-test failure: phone shut down, DeviceHub quit" eval "! booted_now $P && ! running -x DeviceHub"
# 18. android emu-test, selection d3c (and sync), no emulator running before: the run starts both
# paired emulators and stops both on exit (they used to stay running).
mkdir -p "$ROOT/android/wear/src/androidTest" "$ROOT/android/phone/src/androidTest"
echo 'class T' >"$ROOT/android/wear/src/androidTest/T.kt"; echo 'class T' >"$ROOT/android/phone/src/androidTest/T.kt"
for sel in d3c sync; do
  echo "$sel" >"$ROOT/android/emu-test.select"
  reset; : >"$FAKE/emus"; GRADLE_FAIL=1 run_android HOME="$T"
  ok_if "emu-test $sel: started both emulators" eval "grep -q 'emulator -avd Wear_OS_XL_Round' '$FAKE/calls.log' && grep -q 'emulator -avd Pixel_3a_API_34' '$FAKE/calls.log'"
  ok_if "emu-test $sel: both emulators it started are stopped on exit" eval "[ ! -s '$FAKE/emus' ]"
  ok_if "emu-test $sel: no qemu process left" not running -f 'qemu-system.* -avd '
  # 19. the paired emulators were running before: left running.
  reset; GRADLE_FAIL=1 run_android HOME="$T"
  exp_count "emu-test $sel: paired emulators running before are left running" "emu kill" 0
done
rm -f "$ROOT/android/emu-test.select"; rm -rf "$ROOT/android/wear/src" "$ROOT/android/phone/src"

# 20. The watcher's sweep (scripts/lib/mac-sweep.sh, run by mac-sim.sh around every build action,
# also after a timeout): an action KILLed by the watcher (no EXIT trap) left the watch booted
# and Device Hub open; the sweep after the action stops them and prints the check line.
sweep() { ( PATH="$BIN:$PATH" LOG="$T/action.log" bash "$ROOT/scripts/lib/mac-sweep.sh" "$@" ) >"$T/sweep.out" 2>&1; }
reset; sweep before "$T/state"
touch "$FAKE/xb-hang"
( set -m; PATH="$BIN:$PATH" FUTBOL_RESULT_DIR="$T/out" WCD_SHIM_SRC="$FAKE/shim.m" HOME="$T" bash "$ROOT/scripts/apple.sh" watch-test >"$T/stdout" 2>&1 & echo $! >"$T/action.pid"; wait ) 2>/dev/null &
i=0; while [ $i -lt 60 ] && ! grep -q 'xcodebuild test-without-building' "$FAKE/calls.log"; do sleep 0.5; i=$((i + 1)); done
kill -KILL -- "-$(cat "$T/action.pid")" 2>/dev/null; wait
ok_if "killed action: left the watch booted and DeviceHub open (no EXIT trap)" eval "booted_now $W && running -x DeviceHub"
sweep after "$T/state"
ok_if "sweep after a killed action: watch shut down, DeviceHub quit" eval "! booted_now $W && ! running -x DeviceHub"
ok_if "sweep after a killed action: check line, nothing left" eval "[ \"\$(tail -n 1 '$T/sweep.out')\" = 'devices after cleanup: booted simulators: none; emulators: none; DeviceHub: not running; Simulator: not running; left over from this action: none' ]"
# 20b. what ran before the action stays; everything else the action left is stopped: simulators,
# DeviceHub, an emulator in adb and a booting emulator process not in adb yet.
reset $O; PATH="$BIN:$PATH" fakeproc Simulator /Applications/Simulator.app/Contents/MacOS/Simulator >/dev/null
printf 'emulator-5580 Wear_OS_XL_Round\n' >"$FAKE/emus"
PATH="$BIN:$PATH" fakeproc qemu-system-aarch64 "qemu-system-aarch64 -avd Wear_OS_XL_Round -port 5580" >/dev/null
sweep before "$T/state"
printf '%s\n%s\n' "$W" "$P" >>"$FAKE/booted"; echo "emulator-5554 Pixel_3a_API_34" >>"$FAKE/emus"
PATH="$BIN:$PATH" fakeproc DeviceHub /Applications/Xcode.app/Contents/Applications/DeviceHub.app/Contents/MacOS/DeviceHub >/dev/null
PATH="$BIN:$PATH" fakeproc qemu-system-aarch64 "qemu-system-aarch64 -avd Pixel_3a_API_34 -port 5554" >/dev/null
PATH="$BIN:$PATH" fakeproc qemu-system-aarch64 "qemu-system-aarch64 -avd Other_AVD -port 5600" >/dev/null
: >"$FAKE/calls.log"
sweep after "$T/state"
ok_if "sweep: watch and phone shut down, other sim (from before) kept" eval "! booted_now $W && ! booted_now $P && booted_now $O"
ok_if "sweep: DeviceHub quit, Simulator (from before) kept" eval "! running -x DeviceHub && running -x Simulator"
ok_if "sweep: phone emulator stopped, Wear (from before) kept" eval "! emu_now emulator-5554 && emu_now emulator-5580"
ok_if "sweep: booting emulator not in adb stopped" not running -f 'qemu-system.* -avd Other_AVD'
ok_if "sweep: qemu of the Wear emulator from before kept" running -f 'qemu-system.* -avd Wear_OS_XL_Round'
ok_if "sweep: last line is the check line, nothing left over" eval "[ \"\$(tail -n 1 '$T/sweep.out')\" = 'devices after cleanup: booted simulators: $O (from before); emulators: emulator-5580 (from before); DeviceHub: not running; Simulator: running (from before); left over from this action: none' ]"
ok_if "sweep: stops are in the action log" grep -q 'quitting DeviceHub' "$T/action.log"
# 21. sweep without the state file from before: nothing is stopped.
reset $W; sweep after "$T/none"
check "sweep without state: nothing stopped" "-simctl shutdown" "-emu kill"
ok_if "sweep without state: says not checked" grep -q '^devices after cleanup: not checked' "$T/sweep.out"
# 22. mac-sim.sh: device_sweep (its own functions, taken from the file) runs mac-sweep.sh from
# SRC_DIR before and after the action, and the result file gets the check line last.
fn_of() { awk -v f="$1() {" 'index($0, f) == 1 {on = 1} on {print} on && /^}/ {exit}' "$ROOT/scripts/mac-sim.sh"; }
{ for f in kill_tree kill_group _tl_run device_sweep; do fn_of "$f"; done; } >"$T/watcher-fns.sh"
reset; : >"$FAKE/emus"
# shellcheck disable=SC2034,SC1091  # globals of the functions taken from mac-sim.sh
( PATH="$BIN:$PATH"; TL_ON=1 TL_TIMED_OUT=0 TL_PID="" TL_WD_PID="" SRC_DIR="$ROOT" DEV_STATE="$T/devices-before" DEV_LINE="" SWEEP_TIMEOUT=60
  . "$T/watcher-fns.sh"
  device_sweep before "$T/watcher-action.log"
  echo "$W" >>"$FAKE/booted"; fakeproc DeviceHub /x/DeviceHub.app/Contents/MacOS/DeviceHub >/dev/null
  device_sweep after "$T/watcher-action.log" >/dev/null
  echo "$DEV_LINE" ) >"$T/watcher.out" 2>&1
ok_if "mac-sim.sh device_sweep: check line after the action" eval "[ \"\$(tail -n 1 '$T/watcher.out')\" = 'devices after cleanup: booted simulators: none; emulators: none; DeviceHub: not running; Simulator: not running; left over from this action: none' ]"
ok_if "mac-sim.sh device_sweep: watch shut down, DeviceHub quit, state file removed" eval "! booted_now $W && ! running -x DeviceHub && [ ! -e '$T/devices-before' ]"
ok_if "mac-sim.sh: sweep before and after the action, devices section last in the result" eval "grep -q 'device_sweep before' '$ROOT/scripts/mac-sim.sh' && grep -q 'device_sweep after' '$ROOT/scripts/mac-sim.sh' && grep -q -- '--- devices ---' '$ROOT/scripts/mac-sim.sh'"
echo "$((n)) checks, $fails failed"
[ "$fails" -eq 0 ]
