# Requirements Document: Watch UI redesign (Apple Watch and Wear OS)

## Summary

The Watch_App (`apple/FutbolWatch`, SwiftUI) works and its UI tests pass on the Mac simulator, but the user says it "looks terrible". The research report (`.kiro/specs/watch-ui-redesign/research.md`) shows why: content overflows under a grey default button, the match clock and score are small, values have no labels or units, tap areas are invisible, colours fail contrast, debug text is visible, and Always On swaps in a different layout.

This phase gives the Watch_App a new look that follows Apple's watchOS Human Interface Guidelines while keeping the app's behaviour, texts and input model. It changes only how the existing presenter models are laid out and drawn. The user answered open question Q1 with "Wear OS too" (design "Answers (2026-12-13)"), so the Wear_App (`android/wear`, Compose for Wear OS) gets the same redesign in this phase, with the same per-screen content decisions and Wear OS conventions (Requirement 7). Terms follow `.kiro/specs/multi-platform-watch-apps/` (Match, Period, Match Clock, Stoppage Time, Playing Time, Sideline, Break, Shootout, Kick, Summary Screen, Match Menu, Lock, Action_Bar, Primary_Action, Presenter, Strings_Table, Wear_App, Android_Core).

New terms:

- **Content_Area**: the part of a match screen between the header at the top (the system time on watchOS, the app's time text on Wear OS) and the Action_Bar at the bottom. It is the input area of Requirement 3.4 of the main spec. On Wear OS the input area is the whole `content` box, header included; drawn region lines follow design "Wear OS", "Layout (Wear OS)", "Region lines".
- **Screen_Catalogue**: a debug-only set of rendered PNGs of every Watch_App screen state, made from fixture presenter models at several screen sizes and text sizes (design "Screen_Catalogue"). On Wear OS the Roborazzi screenshots play this role (design "Wear OS", "Testing").
- **Fit**: a screen state fits when every element it draws lies inside the Content_Area, with no clipping or overlap, at a given screen size and text size.

### Assumptions

- Both watch apps are in scope (Q1 = B). The Garmin App and both companions are not.
- The design follows the native platform conventions for layout, type, controls, menus and Always On / ambient, and keeps the Garmin content, order and colour roles (Q2 = A).
- The mock-ups in `.kiro/specs/watch-ui-redesign/mockups/` (Apple Watch only) are enough to approve the look (Q3). The user checks the result on the Mac simulator and the Wear emulator at the end of the phase.
- Data Page 1 does not show the time of day (Q4).
- Apple Watch sizes are the watchOS 10 minimum set from `apple/project.yml`: 40 mm to 49 mm. Only the 42 mm size (187 × 223 pt) is confirmed from screenshots; the others come from Apple's templates and are checked during implementation.
- Wear OS sizes are large round (227 × 227 dp, the `Wear_OS_XL_Round` AVD and the existing round screenshots), small round (192 × 192 dp) and square (192 × 192 dp, the existing square screenshots). The largest Wear font scale is assumed to be 1.24; this is unverified (design "Wear OS", "Risks").
- There is no physical watch. Acceptance is on the Mac simulator and Wear emulator, on the Screen_Catalogue and on the Roborazzi screenshots.

## Functional Requirements

### Requirement 1: Layout that fits

1. THE Watch_App SHALL lay out every match screen (PreMatch, Data Pages, Sideline, Breaks, Shootout, Summary) as a Content_Area above a fixed-height Action_Bar, with nothing drawn by the screen under the Action_Bar or under the system time.
2. EACH screen SHALL fit on every supported screen size at the default text size and at the text sizes listed in Requirement 4.2, by dropping or shrinking elements in a fixed order that never removes the Match Clock, the score, the HR value or the Stoppage Time while it runs.
3. THE Data Pages and Summary pages SHALL each fit one screen (no scrolling), and SHALL keep the existing custom paging by vertical drag and Digital Crown, so that Double Tap stays the Primary_Action.
4. THE Data Pages and Summary SHALL show a page indicator beside the Digital Crown when there is more than one page.

### Requirement 2: Information hierarchy

1. THE Match Clock SHALL be the largest element on Data Page 0 and the Sideline screen, and the Break duration the largest on Break screens.
2. WHEN score tracking is on, THE score SHALL be shown with Home on the left and Away on the right in the team colours, so that it matches the goal halves of the Content_Area.
3. EVERY value SHALL carry a label, a unit or an icon that says what it is (for example distance, HR, Playing Time, Sideline time, match score in the Shootout).
4. THE Sideline screen SHALL look different from Data Page 0 (paused cue) and SHALL show its three tap areas (Resume, Stop, End half) as visible regions.
5. THE Shootout screen SHALL show its four tap regions (Home/Away by side, scored/missed by top/bottom) and SHALL mark each Kick by shape as well as colour.
6. THE prompt and menu sheets SHALL show their question or title as a title, not as a list row, and SHALL mark the rows that end or discard something as destructive.
7. THE confirmation SHALL label its confirm button with the action from the Strings_Table (`Discard`, `EndMatch`, `EndShootout`, or the `EndHalfFormat` text), not with a symbol.
8. THE Save menu SHALL show Save as the prominent row and Discard as destructive.
9. THE Action_Bar SHALL be a full-width, colour-filled control whose label is readable in every state, and SHALL show a lock glyph and a dimmed look while the Lock is on. In Always On (watchOS) and ambient (Wear OS) it is an outline instead (Requirement 5.3).

### Requirement 3: Overlays

1. THE GOAL flash, the end-of-half banners and the decided banner SHALL cover the whole screen with an opaque background while shown.
2. Toasts SHALL be opaque, full width, at least 44 pt tall, and SHALL cover what lies behind them.
3. Overlays SHALL keep their durations, their tap behaviour and their texts (Parity F26).

### Requirement 4: Typography, colour and accessibility

1. ALL visible text SHALL be at least 12 pt at the default text size and SHALL use text styles or `@ScaledMetric` sizes so that Dynamic Type changes it.
2. THE screens SHALL be checked at the default text size, at `xxxLarge` and at `accessibility3`. At `accessibility3` the last layout variant of a screen MAY limit the Match Clock, Break duration, Shootout scores and score pills to their `xxxLarge` size; labels, values, menus and the Action_Bar SHALL keep full scaling.
3. EVERY text and background pair SHALL have a WCAG contrast ratio of at least 4.5:1, and every meaningful glyph at least 3:1, computed from the RGB values used.
4. STATE (GPS and HR status, scored or missed, lock, no GPS, HR zone) SHALL never be shown by colour alone.
5. THE screens SHALL keep a black background, with no full-screen colour fill except the full-screen overlays of Requirement 3.1.
6. TAP targets drawn as controls SHALL be at least 44 pt tall where the screen allows it and never under 28 pt.
7. Release builds SHALL show no debug text. The debug labels SHALL stay invisible (1 pt, opacity 0.01) in debug builds.

### Requirement 5: Always On

1. WHILE the screen is in Always On, THE Watch_App SHALL keep the layout positions of the awake Data Page 0 (score row, clock, metrics row, Action_Bar), so that the content does not jump when the wrist drops on Data Page 0.
2. THE Always On view SHALL keep Requirement 4.3 of the main spec: Period label, score (if on) and a Match Clock advanced by the system, with no per-second redraws of the app's own. Distance and HR shown in Always On SHALL be the values at the moment the screen dimmed.
3. THE Always On view SHALL dim secondary content and SHALL show the Action_Bar as unavailable (outline, no fill) instead of removing it.

### Requirement 6: Keep behaviour, texts and tests

1. THE redesign SHALL change only the SwiftUI views and UI-only helpers of the Watch_App, plus pure helpers in `FutbolCore/Theme.swift` and one display field in `FutbolWatch/Logic/WatchView.swift`, both named in the design. It SHALL not change presenter outputs, Behaviour_Vectors, the input rules, haptics or the 1 Hz model.
2. ALL visible text SHALL come from the Strings_Table or from presenter fields. No new text id SHALL be added without a matching change to the main spec's Strings section (none is needed by this design).
3. THE accessibility identifiers read by the UI tests SHALL keep their names and roles. The elements `futbol.prematch`, `futbol.datapage.<n>`, `futbol.sideline`, `futbol.break`, `futbol.shootout` and `futbol.summary` SHALL keep covering exactly the Content_Area, so that the normalised tap points of the tests hit the same regions.
4. Visible tap regions (goal halves, Sideline areas, Shootout quadrants) SHALL be decoration inside the existing input layer, not separate buttons, so that the Lock and the Core tap tables keep applying.
5. THE hidden Double Tap button SHALL stay as it is (main spec "Input on watchOS").

### Requirement 7: Wear OS

Requirements 1 to 6 apply to the Wear_App as well, with the substitutions in 7.1 to 7.8. Where a substitution names a Requirement, it replaces that Requirement for the Wear_App only.

1. (1.1) THE Wear_App SHALL draw the time of day at the top of every match screen with the Wear OS time text (curved on round screens, straight on square screens), with the screen title as a leading segment where the design names one; the screen content SHALL start below it. The Action_Bar SHALL stay the bottom segment of the main spec "Input on Wear OS" (bottom 20 % of the screen, following the bezel on round screens).
2. (1.2, 4.2) THE screens SHALL fit on large round, small round and square screens at font scale 1.0 and at the largest font scale (assumed 1.24). The last layout variant of a screen MAY limit the Match Clock, Break duration, Shootout scores and score pills to their size at font scale 1.0; other text SHALL keep full scaling.
3. (1.3, 1.4) Paging SHALL stay the existing vertical drag and rotary input. THE page indicator SHALL sit at the trailing edge, inside the progress ring on round screens.
4. (2.x, 3.x) THE per-screen content, order, labels, drop order, overlay kinds and colour roles SHALL be those of the Apple design. On round screens Data Page 0 SHALL keep the bezel progress ring; on square screens it SHALL use the progress row of the Apple design.
5. (4.1, 4.6, 4.7) ALL visible text SHALL be at least 12 sp at font scale 1.0 and SHALL be given in `sp`. Controls drawn as buttons (menu rows, confirmation buttons) SHALL be at least 48 dp tall; the Action_Bar keeps its 20 % height share (at least 38 dp on 192 dp screens). The Wear_App has no debug labels, so 4.7 holds as long as none is added.
6. (5.1 to 5.3) THE ambient screen SHALL keep the positions of the awake Data Page 0 rows on the same screen shape and SHALL show what the main spec "Input on Wear OS" names for ambient: Period label, score (if on) and the Match Clock in whole minutes, redrawn on each ambient update. It SHALL draw only outlines and text in TEXT and MUTED (no fills), and the Action_Bar as an outline with its label.
7. (6.1 to 6.5) THE redesign SHALL change only the Wear_App UI files, the UI-only `WearView` field and `AmbientModel` fields named in the design, the pure helpers in `android/core/.../Theme.kt`, new vector drawables, and the tests named in the design. It SHALL add no library dependency. THE test tags read by the existing tests (`content`, `actionBar`, `page:<n>`, `screen:<state>`, `summary:<n>`, `menu`, `menu:<Id>`, `confirm`, `confirmYes`, `confirmNo`, `overlay`, `loading`, the Settings and picker tags) SHALL keep their names, and `content` SHALL keep covering the whole area above the Action_Bar, as today. The `KEYCODE_STEM_1` Primary_Action path SHALL stay as it is.
8. THE Settings list, its value lists and the menus SHALL use the app colour scheme (black background, dark rows, ACCENT for the selected or on state), not the default Wear Material 3 colours.

## Non-Functional Requirements

1. **Testability.** The Screen_Catalogue SHALL render each Watch_App screen state from fixture models without HealthKit, GPS or a running Match, so that every screen, including those the UI tests cannot reach (Data Page 1, Settings, Always On, overlays, locked, no GPS), has a reviewable image. On Wear OS the Roborazzi screenshots SHALL cover the same states on round and square screens.
2. **Mac use.** The phase SHALL need no new Mailbox action words: the Screen_Catalogue runs inside the existing `watch-test` action and its PNGs are exported by `xc_test` as `watch-unit-<n>.png`; the Wear_App uses the existing `android-emu-test` action. The Wear screenshot, fit and contrast tests run on the Build_Host.
3. **Performance.** The redesign SHALL not add timers or per-second work beyond the existing 1 Hz model update (and, on Wear OS, the once-a-minute ambient update).

## Acceptance Criteria

Apple Watch:

1. `scripts/apple.sh watch-test` and `watch-ui-test` pass on the 42 mm simulator through the Mailbox, with no change to the test files other than those listed in design "Test changes".
2. `scripts/apple.sh core-test-docker` passes on the Build_Host, including the new contrast tests of design "Colour".
3. The Screen_Catalogue export contains one PNG per state in design "Screen_Catalogue" at 42 mm default text size, and the fit set at 40 mm, 49 mm, `xxxLarge` and `accessibility3`.
4. The fit test in the Screen_Catalogue passes: for each screen, size and text size listed, the chosen layout variant's height is at most the Content_Area height, with the type cap of Requirement 4.2 applied to the last variant.
5. Reviewing the catalogue and the `watch-ui-<n>.png` screenshots against the checklist in design "Screenshot checklist" gives no failing item; the result is recorded in `.agents/tasks/watch-ui-redesign/acceptance.md`.
6. No visible text in the catalogue is smaller than 12 pt at the default size (checked by the type-scale table in the design and by review).
7. The debug texts "demo" and "sharingAuthorized" are not visible on any screenshot.
8. The confirmation screenshot `stopped-discard-confirm` shows the button "Discard" in red; `WatchUI.confirm()` finds the button by its identifier `futbol.confirm.yes` or, where watchOS drops the identifier, by its action label (design "Test changes").
9. The Always On catalogue image of Data Page 0 has the score row, clock and metrics row at the same positions (within 2 pt) as the awake Data Page 0 image.
10. `git diff --stat` for the phase touches only `apple/FutbolWatch/UI/`, `apple/FutbolWatchTests/`, `apple/FutbolWatchUITests/` (only where design "Test changes" says), `apple/FutbolWatch/Logic/WatchView.swift`, `apple/FutbolCore/Sources/FutbolCore/Theme.swift`, its tests, `apple/project.yml` if the new test file needs it, the Wear paths of Acceptance Criterion 16, and docs.

Wear OS:

11. `scripts/android.sh core-test` passes on the Build_Host, including `ThemeContrastTest`.
12. `scripts/android.sh jvm-test` passes, including the new `FitTest`, `AmbientLayoutTest`, `WearContrastTest` and `UiStringsTest`, with no change to existing Wear test files other than those listed in design "Wear OS", "Test changes".
13. The Roborazzi baselines in `android/wear/src/test/screenshots/round/` and `square/` are re-recorded on purpose (`scripts/android.sh shots record`) after the review of Acceptance Criterion 14, and `scripts/android.sh shots` then passes.
14. Reviewing every round and square baseline against design "Screenshot checklist" with the Wear additions gives no failing item; the result is recorded in `.agents/tasks/watch-ui-redesign/acceptance.md`.
15. `scripts/android.sh lint` passes.
16. `git diff --stat` touches on the Android side only `android/core/src/main/kotlin/futbol/core/Theme.kt`, `android/core/src/test/kotlin/futbol/core/ThemeContrastTest.kt`, `android/wear/src/main/kotlin/futbol/wear/ui/`, `android/wear/src/main/res/drawable/`, `android/wear/src/test/` and docs.
17. The Mailbox action `android-emu-test` (selection `main`) passes on the Mac.

Both:

18. At the end of the phase the user inspects both apps on the Mac (Apple Watch simulator and Wear emulator) and confirms the look, or names the screens to change. The answer is recorded in `acceptance.md`.

## Out of Scope

- The Garmin App and both companions.
- Behaviour changes: new features, new menu items, new texts, changed timings, haptics, input rules or presenter outputs.
- Complications, Smart Stack widgets, Wear tiles, Live Activities and the Wear Ongoing Activity chip.
- Pixel-diff regression tests for watchOS (the catalogue is reviewed by eye and by the fit and contrast tests). Wear keeps its Roborazzi compare, with baselines re-recorded once on purpose.
- Double Tap visual feedback (optional per research; backlog).
- Real-watch checks; they stay on the main spec's real-watch checklist.
