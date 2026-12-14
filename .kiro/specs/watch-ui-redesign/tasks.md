# Implementation Plan: Watch UI redesign (Apple Watch and Wear OS)

## Overview

One phase that gives the Watch_App and the Wear_App the look in `design.md` in this directory. Apple Watch (groups 1 to 5): helpers and the catalogue first (so every later task can be reviewed from images), then the shared scaffold, then the screens in order of use during a match, then menus and overlays. Wear OS (group 7): the same order in Kotlin and Compose, reviewed from the Roborazzi images. Group 8 is the joint acceptance, ending with the user's inspection of both apps on the Mac. Behaviour, texts, presenters and input rules do not change.

The user answered Q1 to Q4 on 2026-12-13 (task 0, design "Answers (2026-12-13)"): Q1 B (Wear OS too, group 7), Q2 A (task 4.1 builds the native variant), Q3 mock-ups enough (acceptance ends with task 8.3), Q4 no time of day on Data Page 1. Group 7 may start once Checkpoint B (task 4.10) has settled the Apple per-screen content; it may run on the Build_Host while the Mac is busy.

Conventions for every task:

- Change only the files in design "Files (Watch_App)" and "Wear OS", "Files (Wear OS)". No presenter, Behaviour_Vector, script, Mailbox, Gradle or `shared/` change.
- No new visible text: presenter fields, or `Strings.text` with the list (a) ids named in the design.
- Keep the accessibility identifiers of design "Accessibility identifiers". Screens draw tap regions only as decoration; no gesture or `Button` inside the Content_Area.
- Keep the Wear test tags of design "Wear OS", "Test tags". Wear screens draw tap regions only as decoration inside the `content` box; `Input.kt` does not change.
- Linux checks: `scripts/apple.sh core-test-docker`; for Wear `scripts/android.sh core-test`, `jvm-test`, `shots` (or `shots record`) and `lint`. Mac checks go through the Mailbox (`scripts/sim-request.sh watch-test`, `watch-ui-test` and, for Wear, `android-emu-test`) and only at the checkpoints, because the Mac is shared. Ask the user before sending a request.
- Commands write full output to a log and print a summary, as the existing scripts do.
- Each checkpoint reviews the new catalogue PNGs and UI screenshots against design "Screenshot checklist" and records the result in `.agents/tasks/watch-ui-redesign/acceptance.md`. Do not start the next group with a failing checkpoint.

## Tasks

- [x] 0. Decisions
  - [x] 0.1 Get the user's answers to Q1 (Wear OS), Q2 (Garmin or native look), Q3 (mock-ups enough?) and Q4 (time of day on Data Page 1); record them in design.md under a new "Answers (date)" heading and adjust the tasks if an answer is not the recommended one
    - Answers (2026-12-13), recorded in design "Answers (2026-12-13)": Q1 B, Wear OS gets the same redesign in this phase (design "Wear OS", group 7 below); Q2 A, Garmin content with platform conventions (as designed); Q3 the mock-ups are enough, and the user inspects both apps on the simulators (task 8.3); Q4 drop the time of day from Data Page 1 (as designed, task 4.2)
    - _Requirements: Assumptions_

- [ ] 1. Colour helpers (Build_Host only)
  - [ ] 1.1 Add `Theme.relativeLuminance`, `Theme.contrastRatio`, `Theme.textOn` and `Theme.badText` to `FutbolCore/Theme.swift`; leave `onColor` unchanged
    - _Requirements: 4.3, 6.1_
  - [ ] 1.2 Add the contrast tests to `ThemeTests.swift`: known values, `textOn` for every role, one assertion per row of the design colour table (4.5:1 text, 3:1 glyphs); run `core-test-docker`
    - _Requirements: 4.3, AC 2_

- [ ] 2. Scaffold and catalogue
  - [ ] 2.1 `Scaffold.swift`: `MatchScaffold` (header in the top safe area, Content_Area, Action_Bar 40 pt in the bottom corners), `HeaderTitle`, `PageIndicator`, `UIMetrics`; move `ActionBar` here with the state table of design "Action_Bar"
    - _Requirements: 1.1, 1.4, 2.9_
  - [ ] 2.2 `Glyphs.swift`: `WhistleShape`, `ZoneBar`, `KickMark`, `ScorePill`, `StatTile`; `ThemeColors.swift`: colours for `textOn` and `badText`
    - _Requirements: 2.3, 4.4_
  - [ ] 2.3 `RootView`: wrap the current screens in `MatchScaffold` with the input layer and identifiers on the Content_Area exactly as today; the hidden Double Tap button and debug labels unchanged; make `futbol.debug.healthAuth` 1 pt at opacity 0.01
    - _Requirements: 1.1, 4.7, 6.3, 6.4, 6.5_
  - [ ] 2.4 `CatalogueFixtures.swift` and `ScreenCatalogueTests.swift` with the rendering harness, the size and text-size matrix and the fit test (variants measured one by one); render PreMatch and Data Page 0 only for now; `UIStringsTests.swift`
    - _Requirements: NFR 1, NFR 2, AC 3, AC 4_
  - [ ] 2.5 Checkpoint A (Mailbox: `watch-test`, then `watch-ui-test`): both pass with the current screens inside the new scaffold; the catalogue PNGs arrive as `watch-unit-<n>.png` and are not blank. If they are blank, switch to the design's fallback (`-futbolCatalogue` and `CatalogueUITests`) before going on. Check that the Content_Area is about 144 pt tall on 42 mm in the screenshots
    - _Requirements: AC 1, AC 3_

- [ ] 3. Colour and type rules applied
  - [ ] 3.1 Replace `.caption2`, fixed sizes and `onColor` uses in the UI with the type scale and `textOn`; `grep -n 'caption2\|size: [0-9]' apple/FutbolWatch/UI` lists only the debug labels
    - _Requirements: 4.1, 4.3, AC 6_

- [ ] 4. Match screens
  - [ ] 4.1 Data Page 0 with variants A to C (design "Data Page 0", option A of Q2); row heights as `minHeight`, and the `xxxLarge` cap on Hero, Hero small and Score in the last variant of every match screen (design "Fitting rule")
    - _Requirements: 1.2, 2.1, 2.2, 2.3, 4.4_
  - [ ] 4.2 Data Page 1 with variants A and B (no time of day, Q4)
    - _Requirements: 1.2, 2.3_
  - [ ] 4.3 Always On: `AlwaysOnScreen` on the Data Page 0 layout functions, outline pills and Action_Bar, timer clock; `RootView` keeps the `aoSnapshot` of `dataPage.primary` taken at wrist drop and passes it in (the catalogue passes a fixture)
    - _Requirements: 5.1, 5.2, 5.3, AC 9_
  - [ ] 4.4 Sideline with panels and the End half region
    - _Requirements: 2.4, 6.4_
  - [ ] 4.5 Breaks (HALF TIME, ET half time, FULL TIME) with labelled tiles
    - _Requirements: 2.1, 2.3_
  - [ ] 4.6 Shootout with quadrants, hint glyphs and Kick marks
    - _Requirements: 2.5, 4.4, 6.4_
  - [ ] 4.7 Summary pages with tiles, drop order and page indicator
    - _Requirements: 1.2, 1.3, 1.4_
  - [ ] 4.8 PreMatch with status chips
    - _Requirements: 2.3, 4.4, AC 7_
  - [ ] 4.9 Add every state of these screens to the catalogue (design "Screen_Catalogue")
    - _Requirements: NFR 1, AC 3_
  - [ ] 4.10 Checkpoint B (Mailbox: `watch-test`, then `watch-ui-test`): both pass; the fit test passes for the whole fit set; review the catalogue and the UI screenshots of these screens against the checklist and record it in `acceptance.md`; show the user the Data Page 0, Sideline, Shootout and Summary images before going on
    - _Requirements: AC 1, AC 4, AC 5, AC 9_

- [ ] 5. Menus, confirmations and overlays
  - [ ] 5.1 `Menus.swift`: Section header titles, row icons, destructive rows, Settings value sublabels
    - _Requirements: 2.6_
  - [ ] 5.2 Save menu: no title or header, tinted Save row with busy indicator, destructive Discard
    - _Requirements: 2.8_
  - [ ] 5.3 Confirmation labels: `WatchView.endHalfActionText`, Strings ids for Discard, End match and End shootout, destructive roles; identifiers unchanged
    - _Requirements: 2.7, 6.2, 6.3, AC 8_
  - [ ] 5.4 `Overlays.swift`: full-screen event overlays and toasts, `allowsHitTesting(false)` except the Health access toast; durations and queue unchanged; add every overlay kind to the catalogue
    - _Requirements: 3.1, 3.2, 3.3_

- [ ] 6. Apple checkpoint
  - [ ] 6.1 Mailbox `watch-test` and `watch-ui-test` pass; `core-test-docker` passes
    - _Requirements: AC 1, AC 2_
  - [ ] 6.2 Full checklist review of every catalogue PNG and `watch-ui-<n>.png` in `acceptance.md`, with no failing item
    - _Requirements: AC 5, AC 6, AC 7_

- [ ] 7. Wear OS (Build_Host; design "Wear OS")
  - [ ] 7.1 `Theme.kt` in `android/core`: `relativeLuminance`, `contrastRatio`, `textOn`, `BAD_TEXT`; `onColor` and `luma` unchanged. `ThemeContrastTest.kt` (JUnit 5) with the same rows and thresholds as the Swift `ThemeTests`; run `scripts/android.sh core-test`
    - _Requirements: 4.3, 7.7, AC 11_
  - [ ] 7.2 Spike, one Roborazzi image each, then delete what is not kept: `HeaderTime` drawn from the root `Box` (design "Layout (Wear OS)" item 1) on round (Wear Material 3 `TimeText` with a leading title segment and extra content padding inside the ring; if the text cannot sit inside the ring, use the ring gap of design "Risks (Wear OS)") and on square (the straight `BasicText` row with the fixed time source), each with the longest title (ET half time); `BasicText` with `TextAutoSize.StepBased`; one vector drawable through `Icon(painterResource(...))`; `FitFirst` on `SubcomposeLayout` with two variants. Record the outcome in `acceptance.md`
    - _Requirements: 7.1, 7.2_
  - [ ] 7.3 Fetch the Material Symbols of the icon table and convert them to `res/drawable/ic_*.xml` (licence comment in each); `WearTheme.kt`: `badText`, `surface`, `locked`, `textOn`, `FutbolWearTheme` colour scheme, `WearType`, `cappedSp`; `Glyphs.kt`: `WearIcon`, `ZoneBar`, `KickMark`, `ScorePill`, `StatTile`, `ProgressBarRow`
    - _Requirements: 2.3, 4.3, 4.4, 7.5, 7.8_
  - [ ] 7.4 `Scaffold.kt`: `WearMatchScaffold` with `ContentBox` / `LocalContentBox` (the "Region lines" splits), `HeaderTime`, `LocalTimeSource`, `PageIndicator`, `WearMetrics`, `FitFirst` (measuring copies with cleared semantics, the chosen variant placed at its measured height), `LocalFitReport`; `WearRoot`: `FutbolWearTheme` around the root, the scaffold inside the unchanged `content` box, `HeaderTime` in the root `Box` of `MatchUi` after the `Column` and before the overlays; `ActionBar` state table and `locked` parameter; `ScreenshotTest` harness (theme, fixed "10:09", `framed` with the scaffold). Checkpoint W-A: `jvm-test` and `lint` pass; `shots record` gives non-blank images with the current screens in the scaffold; `shots` failing on the old baselines is expected
    - _Requirements: 1.1, 2.9, 7.1, 7.3, 7.7_
  - [ ] 7.5 Data Page 0 (round with the ring, square with `ProgressBarRow`, variants A to C, `cappedSp` in C), Data Page 1 (variants A and B, no time of day), lock and no-GPS markers moved; ambient: `AmbientModel` score fields, `AmbientScreen` on the Data Page 0 layout with `HeaderTime` from its root `Box`, outline Action_Bar with the label; `AmbientLayoutTest`
    - _Requirements: 1.2, 2.1, 2.2, 2.3, 4.4, 7.4, 7.6_
  - [ ] 7.6 PreMatch, Sideline, Breaks (HALF TIME, ET half time, FULL TIME), Shootout and Summary with their variants and the page indicator; Sideline panels and Shootout dividers on the `ContentBox` splits, with one `FitFirst` per region row (design "Fitting rule (Wear OS)")
    - _Requirements: 1.2, 1.3, 2.1, 2.3, 2.4, 2.5, 6.4, 7.3, 7.4; design checklist item 13_
  - [ ] 7.7 `MenuScreen` as `ScalingLazyColumn` with `ListHeader`, icon rows and destructive rows; Save menu; Settings and `NumberPicker` colours; `WearView.endHalfActionText` and `ConfirmDialog` with the labelled confirm button; full-screen event overlays and opaque toasts; durations, queue and tags unchanged
    - _Requirements: 2.6, 2.7, 2.8, 3.1, 3.2, 3.3, 6.2, 7.7, 7.8_
  - [ ] 7.8 New fixtures and images (`break_etHalfTime`, `shootout_hidden`, `ambient_sideline`, `ambient_break`, `data0_promptDue` if needed); `FitTest` (three shapes, font scale 1.0 and 1.24), `WearContrastTest`, `UiStringsTest`
    - _Requirements: NFR 1, 7.2, AC 12_
  - [ ] 7.9 Checkpoint W-B: `core-test`, `jvm-test` and `lint` pass; `shots record`, then review every round and square image against the checklist with the Wear additions and record it in `acceptance.md`; fix and re-record until no item fails; then `shots` passes against the new baselines. Note the baseline count for main-spec change 8. Show the user the round and square Data Page 0, Sideline, Shootout, Summary and Settings images before going on
    - _Requirements: AC 11, AC 12, AC 13, AC 14, AC 15_

- [ ] 8. Final acceptance (both apps)
  - [ ] 8.1 Mailbox, one request at a time: `watch-test`, `watch-ui-test`, then `android-emu-test` (selection `main`, `android/emu-test.select` absent or `main`); all pass. On the Build_Host `core-test-docker`, `core-test`, `jvm-test`, `shots` and `lint` pass
    - _Requirements: AC 1, AC 2, AC 11, AC 12, AC 13, AC 15, AC 17_
  - [ ] 8.2 `git diff --stat` touches only the paths in Acceptance Criteria 10 and 16
    - _Requirements: 6.1, 7.7, AC 10, AC 16_
  - [ ] 8.3 Pause for the user's inspection (Q3): ask the user to inspect both apps on the Mac, the Watch_App on the 42 mm Apple Watch simulator (including corner clipping of the header and Action_Bar, design "Screenshot checklist" item 1) and the Wear_App on the `Wear_OS_XL_Round` emulator (debug APK installed, the emulator started by hand or kept with `KEEP_DEVICES=1`), through a Match: PreMatch, Data Pages, a goal, Sideline, half time, Summary, Save menu, Settings, ambient (palm or the emulator's ambient toggle). Also ask for the largest Wear font size step (Settings > Display > Font size) for design "Risks (Wear OS)". Record the answer in `acceptance.md`; if the user names screens to change, fix them, re-run the checks of 8.1 that they affect and ask again
    - _Requirements: AC 18_
    - Status 2026-12-14: pending. The user will do the check later, with `visual-check.md` (this folder). Open items: the 42 mm corner check of the header and the Action_Bar; any screen that looks wrong on either watch; the Wear `font_scale` value at the largest Font size step (1.24 assumed in `FitTest`)
  - [ ] 8.4 List the main-spec changes of design "Changes the main spec would need" for the user to apply, or apply them if the other workflow has finished with `.kiro/specs/multi-platform-watch-apps/` and the user agrees
    - _Requirements: 6.1, 7.7_
