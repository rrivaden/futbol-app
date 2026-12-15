#!/usr/bin/env bash
# Tests of scripts/lib/android-select.sh (emu-test selection). Run under the local bash and
# under bash 3.2 (docs/setup.md), for example:
#   scripts/lib/test-android-select.sh
#   docker run --rm -v "$(realpath .)":/w -w /w bash:3.2 bash scripts/lib/test-android-select.sh
set -u
cd "$(dirname "$0")/../.."
. scripts/lib/android-select.sh
T="$(mktemp -d 2>/dev/null || mktemp -d -t sel)"
trap 'rm -rf "$T"' EXIT
fails=0
check() { # <name> <expected output> <expected rc> <file content or __absent__>
  local name="$1" want="$2" wrc="$3" got rc
  rm -f "$T/sel"
  [ "$4" = __absent__ ] || printf '%b' "$4" >"$T/sel"
  got="$(emu_select "$T/sel")"; rc=$?
  if [ "$got" = "$want" ] && [ "$rc" = "$wrc" ]; then echo "ok   $name"
  else echo "FAIL $name: got '$got' rc=$rc, want '$want' rc=$wrc"; fails=$((fails + 1)); fi
}
check "absent file is main"         main 0 __absent__
check "empty file is main"          main 0 ""
check "blank lines are main"        main 0 "\n  \n"
check "main"                        main 0 "main\n"
check "inproc"                      inproc 0 "inproc"
check "phased with CRLF"            phased 0 "phased\r\n"
check "real-match with spaces"      real-match 0 "  real-match \n"
check "long-demo"                   long-demo 0 "long-demo\n"
check "phone"                       phone 0 "phone\n"
check "sync"                        sync 0 "sync\n"
check "d3c"                         d3c 0 "d3c\n"
check "unknown word"                realmatch 1 "realmatch\n"
check "two words on two lines"      "main phased" 1 "main\nphased\n"
check "upper case is not accepted"  MAIN 1 "MAIN"
echo "bash $BASH_VERSION: $fails failure(s)"
[ "$fails" = 0 ]
