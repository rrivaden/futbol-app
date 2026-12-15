#!/usr/bin/env bash
# Tests of scripts/lib/apple-live.sh (sync-e2e live stream stop check, task 9.33). Run under the
# local bash and under bash 3.2 (docs/setup.md), for example:
#   scripts/lib/test-apple-live.sh
#   docker run --rm -v "$(realpath .)":/w -w /w bash:3.2 bash scripts/lib/test-apple-live.sh
set -u
cd "$(dirname "$0")/../.."
. scripts/lib/apple-live.sh
T="$(mktemp -d 2>/dev/null || mktemp -d -t live)"
trap 'rm -rf "$T"' EXIT
fails=0
P="0x1a2b     Default     0x0                  4321   0    FutbolPhone: [io.github.rrivaden.futbol"
rx() { echo "$1 $2.123456-0700 $P:PhoneSync] Futbol.Live rx seq=$3"; }
cl() { echo "$1 $2.500000-0700 $P:LiveClient] Futbol.Live closed"; }
check() { # <name> <expected rc> <expected output prefix> ; log lines on stdin
  local got rc
  cat >"$T/log"
  got="$(live_stop_eval "$T/log")"; rc=$?
  case "$got" in
    "$3"*) if [ "$rc" = "$2" ]; then echo "ok   $1"; return; fi ;;
  esac
  echo "FAIL $1: got '$got' rc=$rc, want '$3...' rc=$2"; fails=$((fails + 1))
}
{ echo "Timestamp                       Thread     Type        Activity             PID    TTL"
  rx 2026-12-14 16:40:00 1; rx 2026-12-14 16:40:01 2; cl 2026-12-14 16:40:05; rx 2026-12-14 16:40:20 3
  echo "--------------------------------------------------------------------------------------------------------------------"
  echo "Log      - Default:          4, Info:                0, Debug:             0, Error:          0, Fault:          0"
} | check "rx 15 s after closed passes" 0 "pass (last rx seq=3 at 16:40:20, last closed at 16:40:05, +15s"
{ rx 2026-12-14 16:40:00 1; cl 2026-12-14 16:40:05; rx 2026-12-14 16:40:35 9; } \
  | check "rx exactly 30 s after passes" 0 "pass (last rx seq=9 at 16:40:35, last closed at 16:40:05, +30s"
{ rx 2026-12-14 16:40:00 1; cl 2026-12-14 16:40:05; rx 2026-12-14 16:40:36 9; } \
  | check "rx 31 s after fails" 1 "FAIL (last rx seq=9 at 16:40:36, last closed at 16:40:05, +31s"
{ rx 2026-12-14 16:40:00 1; rx 2026-12-14 16:40:10 4; cl 2026-12-14 16:40:12; } \
  | check "rx before closed passes" 0 "pass (last rx seq=4 at 16:40:10, last closed at 16:40:12, -2s"
{ cl 2026-12-14 16:40:00; rx 2026-12-14 16:40:10 1; rx 2026-12-14 16:41:00 50; cl 2026-12-14 16:41:02; } \
  | check "last closed counts (reopen)" 0 "pass (last rx seq=50 at 16:41:00, last closed at 16:41:02, -2s"
{ cl 2026-12-31 23:59:50; rx 2027-01-01 00:00:30 7; } \
  | check "across midnight and year" 1 "FAIL (last rx seq=7 at 00:00:30, last closed at 23:59:50, +40s"
{ cl 2027-02-28 23:59:59; rx 2027-03-01 00:00:10 7; } \
  | check "across end of February" 0 "pass (last rx seq=7 at 00:00:10, last closed at 23:59:59, +11s"
{ rx 2026-12-14 16:40:00 1; } | check "no closed line fails" 1 "FAIL (no \"Futbol.Live closed\" line; 1 rx"
{ cl 2026-12-14 16:40:00; } | check "no rx line fails" 1 "FAIL (no \"Futbol.Live rx\" line; 1 closed"
: | check "empty log fails" 1 "FAIL (no \"Futbol.Live closed\" line; 0 rx"
got="$(live_stop_eval "$T/none")"; rc=$?
if [ "$rc" = 1 ] && [ "${got#FAIL (no log file}" != "$got" ]; then echo "ok   missing file fails"
else echo "FAIL missing file: got '$got' rc=$rc"; fails=$((fails + 1)); fi
if [ "$fails" -eq 0 ]; then echo "all passed"; exit 0; fi
echo "$fails failed"; exit 1
