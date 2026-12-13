#!/usr/bin/env bash
# Tests of scripts/lib/apple-select.sh (sync-e2e and ios-test selection files). Run under the local
# bash and under bash 3.2 (docs/setup.md), for example:
#   scripts/lib/test-apple-select.sh
#   docker run --rm -v "$(realpath .)":/w -w /w bash:3.2 bash scripts/lib/test-apple-select.sh
set -u
cd "$(dirname "$0")/../.."
. scripts/lib/apple-select.sh
T="$(mktemp -d 2>/dev/null || mktemp -d -t sel)"
trap 'rm -rf "$T"' EXIT
fails=0
check() { # <name> <expected output with \n escapes> <expected rc> <file content or __absent__> <words...>
  local name="$1" want wrc="$3" content="$4" got rc
  want="$(printf '%b' "$2")"
  shift 4
  rm -f "$T/sel"
  [ "$content" = __absent__ ] || printf '%b' "$content" >"$T/sel"
  got="$(apple_select "$T/sel" "$@")"; rc=$?
  if [ "$got" = "$want" ] && [ "$rc" = "$wrc" ]; then echo "ok   $name"
  else echo "FAIL $name: got '$got' rc=$rc, want '$want' rc=$wrc"; fails=$((fails + 1)); fi
}
E="watch phone none"
I="unit ui"
check "absent file prints nothing"      ""                 0 __absent__ $E
check "empty file prints nothing"       ""                 0 "" $E
check "blank lines print nothing"       ""                 0 "\n  \n\t\n" $E
check "one watch step"                  "watch:A/B/c"      0 "watch:A/B/c\n" $E
check "no trailing newline"             "phone:X/y"        0 "phone:X/y" $E
check "order is kept"                   "watch:A\nphone:B\nwatch:C" 0 "watch:A\nphone:B\nwatch:C\n" $E
check "CRLF and blank lines"            "watch:A\nphone:B" 0 "watch:A\r\n\r\n  phone:B  \r\n" $E
check "duplicate dropped"               "watch:A\nphone:B" 0 "watch:A\nphone:B\nwatch:A\n" $E
check "same id other prefix kept"       "watch:A\nphone:A" 0 "watch:A\nphone:A\n" $E
check "none alone"                      "none"             0 "none\n" $E
check "none with CRLF and blanks"       "none"             0 "\r\n none \r\n" $E
check "none twice is one"               "none"             0 "none\nnone\n" $E
check "none mixed after a step"         "none mixed with other lines" 1 "watch:A\nnone\n" $E
check "none mixed before a step"        "none mixed with other lines" 1 "none\nphone:A\n" $E
check "none not allowed for ios-test"   "none"             1 "none\n" $I
check "unknown prefix"                  "ui:A"             1 "watch:A\nui:A\n" $E
check "upper case prefix"               "WATCH:A"          1 "WATCH:A\n" $E
check "empty id"                        "watch:"           1 "watch:\n" $E
check "no colon"                        "watch"            1 "watch\n" $E
check "id may hold colons"              "ui:A/b:c"         0 "ui:A/b:c\n" $I
check "ios unit and ui"                 "unit:T\nui:U/V"   0 "unit:T\nui:U/V\n" $I
check "ios absent"                      ""                 0 __absent__ $I
check "ios watch prefix rejected"       "watch:A"          1 "watch:A\n" $I
echo "bash $BASH_VERSION: $fails failure(s)"
[ "$fails" = 0 ]
