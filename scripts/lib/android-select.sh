# Selection of `scripts/android.sh emu-test` (task 5.12, phase 5 plan §6 "Mac run split").
# The Mailbox word android-emu-test takes no arguments, so the Build_Host writes one word into
# android/emu-test.select (untracked, never committed), sends the word, then deletes the file.
#   main        in-process classes without RealMatchTest, then every host-driven phase (default)
#   inproc      in-process classes only (rerun half of main)
#   phased      host-driven phases only (rerun the other half)
#   real-match  RealMatchTest only (2 x 10 min real time; pre-match work capped at 400 s)
#   long-demo   LongDemoMatchTest only (task 10.4, G3): a 2 x 45 + 2 x 15 min demo Match with a
#               30-kick Shootout on a fast demo clock; Wear emulator only
#   phone       phone instrumented tests only (task 6.6); the Wear emulator is not used
#   sync        paired-emulator sync end to end (task 6.7, scripts/lib/android-sync.sh): both
#               emulators, host-driven; emulators the run started are stopped on exit, ones running before stay
#   d3c         decision 3 C end to end (task 6.34, scripts/lib/android-d3c.sh): settings push,
#               live view and FIT import on the same paired emulators; stopping on exit as for sync
# Sourced by scripts/android.sh; macOS /bin/bash 3.2 compatible.

EMU_SELECTIONS="main inproc phased real-match long-demo phone sync d3c"

# emu_select <file>: prints the selection; absent or blank file = main. Returns 1 (and prints
# the bad word) when the file holds anything else, including more than one word.
emu_select() {
  local f="$1" w
  if [ ! -f "$f" ]; then echo main; return 0; fi
  w="$(tr -d ' \t\r' <"$f" | sed '/^$/d')"
  if [ -z "$w" ]; then echo main; return 0; fi
  case "$w" in
    main|inproc|phased|real-match|long-demo|phone|sync|d3c) echo "$w"; return 0 ;;
  esac
  echo "$w" | tr '\n' ' ' | sed 's/ $//'
  return 1
}
