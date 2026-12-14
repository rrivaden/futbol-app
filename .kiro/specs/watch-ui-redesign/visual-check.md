# Visual check of the redesigned watch apps (task 8.3)

Run everything on the Mac, in zsh, in the watcher's copy `~/futbol-src`. Each Mailbox build action syncs main into it; if this file is in `~/futbol-src/.kiro/specs/watch-ui-redesign/`, the copy holds both redesigns (Apple 2316769, Wear b3bd7ab). While you inspect, send no Mailbox request: the next action re-syncs `~/futbol-src` (which deletes the builds below) and stops the simulators and emulators. The watcher itself can keep running.

Paste the command blocks as they are. They contain no `#` comments, because interactive zsh does not treat `#` as a comment by default.

Mock-ups to compare against (structure, not pixels):

```zsh
open ~/futbol-src/.kiro/specs/watch-ui-redesign/mockups/contact-sheet.png
```

The single images are in the same folder (`01-prematch.png` to `20-toast-error.png`). They are drawn for the Apple Watch. The Wear OS app follows the same structure with a curved time and title at the top on round screens.

## 1. Apple Watch, 42 mm simulator

Build the watch app (about 3 to 5 minutes), boot the pinned 42 mm simulator and open its window:

```zsh
cd ~/futbol-src
scripts/apple.sh watch-build
UDID=70897C5B-1E88-44D8-A496-8FC324C0B6D5
xcrun simctl boot "$UDID"
open "$(xcode-select -p)/../Applications/DeviceHub.app"
APP="$(find apple/build/DerivedData/Build/Products -maxdepth 2 -path '*-watchsimulator/FutbolWatch.app' -type d | head -n 1)"
echo "$APP"
xcrun simctl install "$UDID" "$APP"
```

If `xcrun simctl boot` says the device is already booted, that is fine. If the UDID is unknown, find it with `xcrun simctl list devices | grep 'Series 12 (42mm)'`.

Start the app in demo mode. This uses the demo sensors, leaves your settings and HealthKit alone, and makes each Action_Bar tap in Playing jump the clock to the end of the Period, so the half prompts come quickly:

```zsh
xcrun simctl launch --terminate-running-process "$UDID" io.github.rrivaden.futbol.watchkitapp -FutbolDemoManual -FutbolDemoReset
```

Walk through a Match in the Device Hub window and compare each screen with its mock-up:

- PreMatch (`01`): ball and title in the header, "45 min × 2", GPS and HR chips, green "Start" Action_Bar. Hold (press about 1 s) to open Settings: dark rows, current values in green.
- Data Page 0 (`02`, `03`, `04`): Home and Away score pills, big clock, progress row ("left" or the amber stoppage text), distance and HR with the zone bar. Tap a pill to score: the GOAL flash (`17`). Swipe up or turn the crown for Data Page 1 (`08`): four rows, no time of day.
- Sideline (`09`), HALF TIME (`10`), FULL TIME (`11`), the half prompt (`15`), the Match Menu (hold in Playing), the Summary (`13`), the Save menu (`14`) and the red Discard confirmation (`16`), then the Saved toast (`19`).
- Always On (`05`): `scripts/apple.sh lock` (needs Accessibility permission for the terminal) or Device Hub, Controls > Lock. Rows stay in place, dimmed, Action_Bar as an outline.

The corner check (design "Screenshot checklist" item 1, only visible in the simulator window, because screenshots have no display mask): on every screen above, check that:

- the header title at the top left is not cut by the rounded top-left corner and does not run into the system time at the top right;
- the Action_Bar capsule's round ends sit inside the bottom corners, with no part of the capsule or its label cut off;
- nothing else is drawn outside the rounded display.

Optional, a real Match with HealthKit (the pinned simulator already has the grant): launch without the demo arguments, `xcrun simctl launch --terminate-running-process "$UDID" io.github.rrivaden.futbol.watchkitapp`. Discard that Match at the end.

When done, shut the watch down to free memory for the Wear emulator:

```zsh
xcrun simctl shutdown "$UDID"
```

## 2. Wear OS, Wear_OS_XL_Round emulator

The spec asks for the round emulator only (task 8.3). Square screens are covered by the Roborazzi baselines, and no square AVD is set up.

Build the debug APK (a few minutes), start the emulator with its window, wait for it to boot and install the app:

```zsh
cd ~/futbol-src
scripts/android.sh assemble
SDK=~/Library/Android/sdk
"$SDK/emulator/emulator" -avd Wear_OS_XL_Round -no-snapshot-save -no-audio >/tmp/wear-emu.log 2>&1 &
"$SDK/platform-tools/adb" -e wait-for-device
until [[ "$("$SDK/platform-tools/adb" -e shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; do sleep 2; done
"$SDK/platform-tools/adb" -e install -r android/wear/build/outputs/apk/debug/wear-debug.apk
```

`-e` picks the only running emulator. If the phone emulator also runs, use `-s emulator-5554` (see `adb devices`) instead.

Start a short real Match (Half Length 1 minute, Health Services synthetic HR and distance). Allow the permission prompts on the first start:

```zsh
ADB="$SDK/platform-tools/adb"
"$ADB" -e shell am force-stop io.github.rrivaden.futbol
"$ADB" -e shell am start -n io.github.rrivaden.futbol/futbol.wear.MainActivity --es futbol.debug.halfLength 1
```

Walk through the same Match as on the Apple Watch: PreMatch, Data Page 0 (score pills, clock inside the green ring, distance and HR; the curved time and title at the top follow the ring), a goal, Data Page 1, Sideline, half time, the Match Menu (long press), Summary, Save menu, Settings (long press on PreMatch: dark rows, no lavender). Check that nothing is drawn outside the circle or under the time text or the Action_Bar.

Ambient: the emulator's side toolbar has a palm button (cover the screen); press it, check that the rows stay in place and the Action_Bar becomes an outline, then wake the screen. If there is no palm button: `"$ADB" -e shell input keyevent KEYCODE_SLEEP`, then `"$ADB" -e shell input keyevent KEYCODE_WAKEUP`.

Largest font size (design "Risks (Wear OS)", 1.24 is assumed): on the emulator open Settings > Display > Font size, choose the largest step, then read its value:

```zsh
"$ADB" -e shell settings get system font_scale
```

Look at Data Page 0, Sideline, Shootout (if you reach it) and Summary at that size, then set it back with Settings or `"$ADB" -e shell settings put system font_scale 1.0`.

When done, discard any open Match (the Half Length can only be put back on PreMatch), put the Half Length back, and stop the emulator (a normal shutdown; the AVD and the pairing stay):

```zsh
"$ADB" -e shell am start -n io.github.rrivaden.futbol/futbol.wear.MainActivity --es futbol.debug.halfLength restore
"$ADB" -e emu kill
```

## 3. What to reply

- Apple Watch: do the header and the Action_Bar clear the 42 mm corners? Any screen that looks wrong or unlike its mock-up?
- Wear OS: any screen that looks wrong? The value `font_scale` printed for the largest step.
- Or say that you will do the check later; it is then recorded as pending.
