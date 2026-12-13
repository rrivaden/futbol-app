# Selection files of scripts/apple.sh sync-e2e and ios-test (phase 9 plan, D15).
# The Mailbox words take no arguments, so the Build_Host writes apple/e2e.select (sync-e2e) or
# apple/ios-test.select (ios-test), sends the word, then deletes the file. The files are untracked
# and NOT ignored (an ignored file would not reach the Mac). One step per line:
#   sync-e2e:  watch:<only-testing id> | phone:<only-testing id>, run in order; the single word
#              "none" is the explicit "install and launch only" pass
#   ios-test:  unit:<only-testing id> | ui:<only-testing id>; absent file = the full run
# Sourced by scripts/apple.sh; macOS /bin/bash 3.2 compatible (set -u safe, no arrays, no mapfile,
# no associative arrays).
# apple_select <file> <word>...: prints the validated "prefix:id" lines in file order, one per line,
# without exact duplicates; blank lines and CRs are dropped. An absent or blank file prints
# nothing and returns 0 (the caller decides what that means). Returns 1 and prints the bad line
# for an unknown prefix, an empty id, a line without a colon, or "none" mixed with other lines.
# "none" is accepted only when it is one of the <word>s.
apple_select() {
  local f="$1" line w out="" seen allow_none=0 nones=0 others=0 ok p
  shift
  for w in "$@"; do [ "$w" = none ] && allow_none=1; done
  [ -f "$f" ] || return 0
  seen=$'\n'
  while IFS= read -r line || [ -n "$line" ]; do
    line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    [ -n "$line" ] || continue
    if [ "$line" = none ] && [ "$allow_none" = 1 ]; then
      nones=$((nones + 1))
    else
      p="${line%%:*}"
      ok=0
      for w in "$@"; do if [ "$w" != none ] && [ "$w" = "$p" ]; then ok=1; fi; done
      if [ "$ok" = 0 ] || [ "$p" = "$line" ] || [ -z "${line#*:}" ]; then printf '%s\n' "$line"; return 1; fi
      others=$((others + 1))
    fi
    case "$seen" in *$'\n'"$line"$'\n'*) ;; *) seen="${seen}${line}"$'\n'; out="${out}${line}"$'\n' ;; esac
  done <"$f"
  if [ "$nones" -gt 0 ] && [ "$others" -gt 0 ]; then printf '%s\n' "none mixed with other lines"; return 1; fi
  printf '%s' "$out"
  return 0
}
