# Apple Watch UI redesign: research report

Scope: research only, for the new spec in `.kiro/specs/watch-ui-redesign/`. It covers what is wrong with the current watchOS look (`apple/FutbolWatch/UI/`), the Apple guidance that applies, and how good workout and referee apps lay out a live match. No app code was changed and no Mac Mailbox request was made.

Inputs examined:

- The 38 screenshots of the latest passing `watch-ui-test` run, `~/futbol-sim/results/20261213-053152-6f3596f1/` (Apple Watch Series 12 (42mm) simulator, watchOS 27.2, 374 × 446 px = 187 × 223 pt), and `health-auth-setup-1.png` from that run. Older runs under `~/futbol-sim/results/` show the same screens.
- The UI source: `apple/FutbolWatch/UI/Screens.swift` and `RootView.swift`, `apple/FutbolCore/Sources/FutbolCore/Theme.swift` and `InputPolicy.swift`, and the UI tests in `apple/FutbolWatchUITests/`.
- The main spec `.kiro/specs/multi-platform-watch-apps/` (Presenters, Strings, Parity Matrix F9 to F27, "Input on watchOS") and the steering files.
- The Garmin layout comments in `garmin/source/ui/DataPageView.mc` and `Renderer.mc`.
- The Wear_App Roborazzi screenshots in `android/wear/src/test/screenshots/round/` and `square/` (56 each).
- Apple's Human Interface Guidelines (HIG), Apple developer documentation and WWDC session transcripts, fetched on 2026-12-13 (sources in section 8).

How the screenshot numbers map to names: `scripts/apple.sh` copies the exported attachments in glob order of their UUID file names, so `watch-ui-<n>.png` is the n-th attachment sorted by `exportedFileName` in `watch-ui-att-1.json`. Every mapping used below was checked by viewing the image.

| File | Attachment | File | Attachment |
|---|---|---|---|
| watch-ui-18 | halftime-prematch (PreMatch) | watch-ui-12 | full-time-break (FULL TIME Break) |
| watch-ui-23 | halftime-playing (Data Page 0) | watch-ui-31 | full-time-decision (Full-Time Decision) |
| watch-ui-1 | full-time-resumed (Data Page 0 in stoppage, "Full time?") | watch-ui-28 | shootout-kicks (Shootout) |
| watch-ui-11 | recovery-session-playing (Data Page 0, 45 min) | watch-ui-33 | shootout-summary (Summary with pens) |
| watch-ui-5 | halftime-half-prompt (half prompt sheet) | watch-ui-34, 13, 29 | stopped/full-time/recovery Summary page 0 |
| watch-ui-27 | playing-match-menu (Match Menu sheet) | watch-ui-20 | stopped-save-menu (Save menu) |
| watch-ui-7 | stopped-sideline (Sideline screen) | watch-ui-22 | stopped-discard-confirm (confirmation) |
| watch-ui-15 | finished-halftime (HALF TIME Break) | watch-ui-10 | finished-saved ("Saved" toast over PreMatch) |
| watch-ui-35 | halftime-match-menu (blurred sheet transition) | health-auth-setup-1 | PreMatch, release-like (HR "--") |

No screenshot exists of Data Page 1, Settings, a Settings value list, Always On, the GOAL flash, the half-time and decided banners, the locked state or the no-GPS state. Their review below is from the source code only.

## 1. Main findings

1. **The layout does not fit the screen.** `RootView` stacks the screen content and a default (`.bordered`) system button in a `VStack`. The button takes about 50 pt of the 223 pt height, the system time takes the top 30 pt or so, and the screens are fixed-size stacks with no fitting rules. They overflow under the button on four screens: Data Page 0 (the ring and the distance/HR row run under it), Sideline ("End 1st half" is cut), Shootout (the kick marks sit on the button edge) and Summary (the "Cal" row and the "1/3" page index are under it). Garmin solves this with measured fonts and a drop order (`DataPageView.mc` lines 24 to 32), but the SwiftUI port has none of that.
2. **The Action_Bar looks like a grey placeholder.** It is a 50 pt dark-grey capsule with white text that looks the same in every state. It does not use the app colour, it hides content, and it does not show the lock. The Wear_App uses an accent-green bottom segment with black text, and Apple's own workout controls use tinted, prominent buttons.
3. **The match clock is not the hero, and the score is tiny.** On Data Page 0 the clock is 34 pt inside a small ring that leaves large black margins. The score is two caption-size digits beside "1H". Distance and HR have no units or icons ("0.00 mi 67"). The word "left" sits on its own line, and the HR value is drawn in grey (muted, because there is no zone), so it reads as disabled. The ring is a circle drawn inside a rectangular screen, so most of its track is wasted and its bottom is hidden.
4. **Information without labels.** The Break screens show unlabelled pairs ("0.31 mi 02:11", "avg 77 00:00"). The Shootout shows "0-0" (the match score) with no label. On the Sideline screen the tap areas "Resume" and "Stop" are plain words with no visible area, colour or icon.
5. **Typography ignores the platform scale.** The screens mix `.caption2`, `.caption`, `.title3`, fixed 34 pt and fixed 8 pt text. The HIG minimum on watchOS is 12 pt and the default is 16 pt. The page index ("1/3") and the debug label are 8 pt. Fixed sizes also break Dynamic Type (the HIG asks for at least 140 % enlargement on watchOS).
6. **Colour and contrast problems.** Banners draw white text on the team colours. White on the Away yellow is 1.1:1 and white on the Home blue is 2.4:1, so the away GOAL flash is unreadable. White on accent green is 3.1:1. The page index uses DIM grey on black, 2.8:1. All of these are under the WCAG AA 4.5:1 that the HIG cites. `Theme.onColor` already picks black or white text for a background, but the UI does not use it.
7. **Menus and prompts look unfinished.** The prompt title ("Half time?", "Extra time?") is a `Text` inside the `List`, so it is drawn as a list row (platter) that looks like a button. The sheets show the blurred match screen behind them, including a large green blob from the ring. Destructive items (Discard, End match) are not marked.
8. **The confirmation has only a "✓".** `.confirmationDialog` on watchOS shows the title, a "✓" button and a system close (X) control, because the "✗" cancel button becomes the system Cancel. The HIG asks for a verb on the button ("Discard", "End match") and the destructive style.
9. **Toasts collide with content.** The "Saved" toast is a small green rounded rectangle drawn over the PreMatch text ("1 not synced" shows through it). It does not cover the area it sits on, and its contrast is low.
10. **Debug text is visible.** PreMatch shows "demo" and "sharingAuthorized" (the `futbol.debug.healthAuth` label at 8 pt). The other debug labels already use 1 pt and 0.01 opacity.
11. **The F27 "broadcast look" is missing.** Parity F27 asks for the palette, team colours and icons (ball, whistle, flag, heart, play, pause, chevrons, flame). The Apple UI shows only the location and heart icons on PreMatch and the lock icon.

## 2. Platform facts that constrain the layout

- **Screen sizes (points).** 42 mm Series 10 and later: 187 × 223 (confirmed by the screenshots, 374 × 446 px at 2×). From Apple's device templates (Apple Design Resources) and the simulator list, to be confirmed in the Simulator when the spec is implemented: 40 mm 162 × 197, 41 mm 176 × 215, 44 mm 184 × 224, 45 mm 198 × 242, 46 mm 208 × 248, 49 mm Ultra and Ultra 2 205 × 251, Ultra 3 about 211 × 257. The HIG layout page has a specifications table, but I could not extract it from the page data, so these sizes count as UNVERIFIED except 42 mm. The smallest supported screen (40 mm, watchOS 10 minimum per requirements.md) is about 13 % narrower than the tested one. The layout has to fit 40 mm and use the extra room on 46 and 49 mm without changing its structure.
- **System time and the top safe area.** watchOS draws the time at the top right of every app screen, in the navigation bar area. Content in the default safe area starts below it. In the current screenshots the top 15 % of the screen holds only the time. With a toolbar, the system moves the time and title to make room for top-corner buttons (HIG Buttons, watchOS).
- **Rounded display corners.** All current watches have rounded-rectangle displays. Content that ignores the safe area reaches the edges, but the corners are clipped. WWDC23 "Design and build apps for watchOS 10" introduces layout grids (dial, infographic, list), exposed through `scenePadding()` and the toolbar placements `topBarLeading`, `topBarTrailing` and `bottomBar`, which follow the same grid on every size.
- **Type.** SF Compact is the system font on watchOS; SF Compact Rounded is used in complications. Default text size is 16 pt and the minimum is 12 pt (HIG Typography). Avoid light weights. Use text styles so Dynamic Type works, and test the largest sizes. For digits that change every second, use `.monospacedDigit()` (already done) so the clock does not jitter.
- **Touch targets.** 44 × 44 pt default, 28 × 28 pt minimum (HIG Accessibility).
- **Buttons.** watchOS draws inline buttons as capsules with a material. Primary actions should span the screen width. Stacked buttons should have the same height. Put corner buttons in the toolbar (HIG Buttons). Since watchOS 26 toolbar buttons use Liquid Glass (HIG Buttons and Materials change logs). The simulator in use runs watchOS 27.2.
- **Lists and pages.** Vertical paging with the Digital Crown is the preferred navigation. Keep each page to one screen height (HIG Page controls, Digital Crown). Lists should be short (HIG Lists and tables).
- **Double Tap.** On watchOS 11 and later, Double Tap scrolls lists, scroll views and vertical `TabView`s by default. The HIG says not to set a primary action in views with lists, scroll views or vertical tabs. When a primary action exists, the system highlights the outline of that button before acting (WWDC24 "What's new in watchOS 11"). This matters for two reasons. First, the Data Pages and the Summary must keep the custom paging (drag and crown through `InputMapper`), not a `TabView(.verticalPage)`, or Double Tap would page instead of running the Primary_Action. Second, the hidden 1 × 1 pt shortcut button gives no visible highlight. The main spec settles that the hidden button stays (it must work while locked), so a visible cue for Double Tap is optional. It could be a brief highlight of the Action_Bar from the same action.
- **Always On.** With a workout session running, the app stays on screen with a dimmed display and a reduced update rate. `Text(timerInterval:)` and `Text(date, style: .timer)` keep counting without app updates. The HIG asks to keep the layout the same, dim secondary content, remove sub-second detail, show interactive elements as unavailable instead of removing them, and animate gracefully into the rest state. Health data such as HR may stay visible during a workout ("people typically appreciate getting pace and heart rate updates while they're working out"). Apple's developer article "Designing your app for the Always On state" adds that controls stay interactive, and `privacySensitive()` is available but not needed here.
- **Colour.** Use background colour to communicate something, not as decoration. Avoid a full-screen background colour on views that stay on screen for a long time, such as a workout (HIG Color, watchOS). Do not rely on colour alone, especially red against green (HIG Accessibility). Prefer system colours, which adapt to Increase Contrast.

## 3. Screen-by-screen review

Each entry gives what the screenshot shows, what is wrong, and the guidance or example that applies. The main spec's presenters already supply every value, so all fixes are in the SwiftUI views.

### PreMatch (watch-ui-18, health-auth-setup-1, watch-ui-10)

Shows: "Futbol" bold, a GPS/HR status row, "2 min × 2", a debug label, and a grey "Start" capsule.

Problems: the content block floats in the upper middle with no hierarchy beyond the bold title. The status row is small (caption2) and uses colour alone (the HR heart is grey for "--"). The debug label is visible. "Start" has no tint, which makes it look disabled. The unsynced count, when shown, is drawn in muted caption2 near the toast area.

Guidance: the start screen of a workout app should make the start action obvious and large (Apple Workout's start tiles, HIG Workouts "easy to find and tap"). Show sensor readiness with icon plus text, as Workout does with its GPS status. Use a tinted, prominent, full-width button (`.borderedProminent` with the accent tint) for "Start".

### Data Page 0, Playing (watch-ui-23, watch-ui-11, watch-ui-1)

Shows: a 4 pt grey ring with a short green arc at 12 o'clock, "0 1H 0" in caption size, the clock 34 pt, "left", "0.00 mi 67", and the grey "Sideline" or "Full time?" capsule. In stoppage the whole ring turns amber and "+00:29" appears.

Problems:
- The clock is about 15 % of the screen height. Apple Workout gives its elapsed time the largest type on the screen, in the accent colour (yellow), aligned to the layout grid. WWDC21 "Build a workout app for Apple Watch" uses the same pattern.
- The score is the second most important value in this app, and the user enters goals by tapping the left or right half. Yet the score has no visual weight, and nothing shows that the left half belongs to Home and the right half to Away. Garmin draws filled score pills on the halves (`DataPageView.mc` lines 17 to 19). RefSix puts Home on the left and Away on the right too (its user guide: swipe from the left for a Home incident, from the right for Away).
- The ring is a circle of about 110 pt inside a 187 × 223 pt rectangle. Its track wastes space, the Action_Bar hides its lower part, and the distance/HR row crosses it. On a rectangular screen a progress bar along the top or bottom, or a ring that follows the screen's rounded-rectangle edge, uses the space better. Garmin's ring runs on the round bezel because Garmin screens are round. The Wear_App does the same on round screens.
- Distance and HR have no icons or units next to the value. HR in grey (no zone) looks disabled. Garmin shows a heart icon with a zone underline, and a flag icon for distance (F27).
- The countdown marker "left" takes a full line in small type.
- The lock and no-GPS icons are drawn inline at the bottom of the stack, where the Action_Bar covers them.

### Data Page 1 (no screenshot)

From `Screens.swift`: a left-aligned list with `Text(Date.now, style: .time)` in caption2, then label and value rows (Playing Time, speed, max speed, calories) with caption2 labels and body values.

Problems: this view has a second time-of-day under the system time. `Date.now` is evaluated once per redraw, which is fine while playing, but the duplicate time is not useful on watchOS because the system shows the time anyway. F9 lists the time of day on page 1 for parity, so dropping it is a parity question for the spec. Values in body size (17 pt) are small for a running player. The page has no icons (Garmin: play icon, chevrons, flame).

Guidance: Apple Workout's metric views are left-aligned stacks of 3 to 4 large values, each with a small unit or label and an icon, all in one type scale. This is the clearest example for page 1.

### Sideline / paused (watch-ui-7)

Shows: "Resume" and "Stop" as plain words at the top, then "Sideline", the clock, "+00:09" amber, "End 1st half" cut by the "On pitch" capsule.

Problems: the three tap areas (top-left Resume, top-right Stop, bottom half End half, from `InputPolicy.onTap`) are invisible. The Wear_App shows the two top areas as green and red panels. "End 1st half" is half hidden. The screen does not look paused: it uses the same layout as playing, with no paused colour or icon.

Guidance: HIG Workouts asks for "a distinct visual appearance" for the session state and "clear feedback" when a session starts or stops. Apple Workout dims the metrics and shows "Paused" in the title when a workout is paused. The HIG Layout guidance for watchOS allows two side-by-side text buttons on a screen that does not scroll, which fits Resume and Stop. They should look like controls (platters with an icon and a colour that is not the only cue) while the taps still go through `InputPolicy` on the content area.

### Half prompt, Match Menu, Full-Time Decision (watch-ui-5, watch-ui-27, watch-ui-31)

Shows: a sheet with the system close (X) button, the title as the first list row, and rows such as "Pause", "End 1st half", "Settings", "Lock", "End match", "Extra time".

Problems: the title row looks like a tappable row. The blurred green background comes from the ring behind the sheet. There are no icons, and no row is marked destructive. Long menus need scrolling (the UI test swipes up to find rows).

Guidance: use the system navigation title or a section header for the question, not a row. Keep lists short. Mark destructive or match-ending rows in red, or use `role: .destructive`. Avoid replacing the default sheet material (HIG Materials, watchOS), but make sure nothing loud sits behind it.

### Confirmation (watch-ui-22)

Shows: "Discard match?" in the middle, a wide button with only "✓", and the X at top-left.

Problems: an unlabelled tick for an action that destroys a match. The HIG action-sheet guidance is to title buttons with verbs, use the destructive style for destructive choices, and keep the Cancel action (top-left on watchOS). On watchOS a SwiftUI confirmation dialog adds Cancel itself.

Fix within the Strings constraint: label the confirm button with the existing list (a) action text (`Discard`, `EndMatch`, `EndShootout`, or the `EndHalfFormat` text), with `role: .destructive` where it applies. The accessibility identifier `futbol.confirm.yes` stays. The test helper already looks up the identifier first and the "✓" label only as a fallback.

### HALF TIME and other Breaks (watch-ui-15)

Shows: "HALF TIME" bold, the break duration in title2, then "0.31 mi 02:11" and "avg 77 00:00" in muted caption2, and "2nd half".

Problems: the stats have no labels (which value is Playing Time and which is Sideline?). The title has no Break colour. The main spec gives STOPPAGE amber to "stoppage and half time only" (Theme), and the Wear_App draws "HALF TIME" in amber. The Break duration is the main value but is drawn smaller than the playing clock.

Guidance: the Break is a rest screen that stays up for 15 minutes, so a quiet layout with labelled stats in two columns works well. Apple Workout's summary uses label-and-value tiles. Avoid a full-screen background colour (HIG Color, watchOS).

### FULL TIME Break (watch-ui-12)

Shows: "FULL TIME", "0-0", "Options". About 70 % of the screen is empty.

Problems: the final score is small. The screen gives no hint that the match can still go to Extra Time or penalties ("Options" reopens the Full-Time Decision).

### Shootout (watch-ui-28)

Shows: "PENALTIES", "0-0" muted, "Home" and "Away" labels, big "1" (blue) and "0" (yellow), one green and one red dot touching the "End shootout" capsule.

Problems: this is the closest to good, but the four tap quadrants (scored on top, missed below, Home left, Away right) are not visible. The kick marks use green and red only. The HIG warns against red and green as the only difference, and the Wear_App draws a red cross for a miss. "0-0" needs context (match score). The marks are under the Action_Bar.

Guidance: show the quadrants faintly, for example a vertical divider for Home and Away and a horizontal divider with small "scored" and "missed" glyphs (checkmark and cross). Use shapes as well as colour for the marks: a filled dot for scored and a cross for missed, as on Wear.

### Summary (watch-ui-34, 13, 29, 33)

Shows: the score (or "0-0 (1-0 pen)") at the top left next to the system time, then eight label/value rows from "Play" to "Cal". The last row is under the "Options" capsule and the page index "1/3" is 8 pt in dim grey.

Problems: the rows overflow the screen. The header competes with the system time on the same line. The page index is unreadable. Nothing marks the screen as a finished match (no "FULL TIME" or end reason).

Guidance: HIG Workouts says a summary screen confirms the workout is finished and shows the recorded data. Apple Workout's summary is a scrolling list of grouped metrics with a "Done" button. Here the Summary pages are custom pages driven by drag and crown (Double Tap must stay the Primary_Action, see section 2), so each page must fit one screen. With 8 rows on page 0, that needs a two-column grid or a smaller set per page. A page indicator next to the Digital Crown, as the system draws for vertical pages (HIG Page controls), is the native cue. A custom indicator of that kind is needed because the pages are not a `TabView`.

### Save menu (watch-ui-20)

Shows: "Save", "Discard", "Resume" as three plain rows, no title, no X (correct: the Save menu cannot be dismissed).

Problems: no hierarchy. Save should be the prominent action, Discard should be marked destructive, and the screen needs a title (for example the score line or "Save", both from list (a)). It is otherwise acceptable.

### Settings and value lists (no screenshot)

From the code: the same `MenuList` with sublabels and checkmark toggles, presented as a sheet. The Wear_App screenshot shows a list with value sublabels. The main issues are probably the same as the other menus (title as a row, no icons). The value lists should use the Digital Crown with a `Picker` per F22, which needs a check in the implementation.

### Overlays and toasts (watch-ui-10, code)

From `OverlayBanner`: a `.headline` text with optional `.caption`, padded 8 pt, on a rounded rectangle in accent green at 90 % opacity, the team colour (GOAL flash) or red (errors).

Problems: the banner is too small to read at a glance and does not cover what is behind it. The text is white on any background (contrast in finding 6). The GOAL flash is a pill in the middle, not a full-screen event. The Wear_App draws "GOAL!" and the new score full screen with a team-colour ring, which reads much better.

Guidance: events the player must notice while running (GOAL, HALF TIME, decided) can briefly take the whole screen. Short informational toasts ("Saved", "No goals") can be a full-width capsule near the top or bottom that covers the content behind it. Use `Theme.onColor` for the text colour.

### Always On (no screenshot)

From `AlwaysOnView`: a different layout (Period in grey, score in title2, the clock 34 pt), with no ring, no Action_Bar and no other data.

Problems: the HIG asks for a consistent layout when Always On begins, with interactive parts shown as unavailable instead of removed. The current view replaces the whole screen, so the content jumps on every wrist drop. Requirement 4.3 asks only for Period, score and clock, and no per-second redraws of the app's own. The same layout as Data Page 0, dimmed, with the clock as `Text(timerInterval:)`, static or hidden secondary values and a dimmed Action_Bar, meets both. The `isLuminanceReduced` switch can stay. The design has to decide what Always On shows for the non-playing screens (Break, Sideline, Shootout, Summary). Today `alwaysOn` is only defined where the model provides it.

## 4. Examples from workout and sports apps

- **Apple Workout (watchOS 10 and later).** The metrics view puts the elapsed time at the top left in large yellow digits, then 3 or 4 metrics in a left-aligned stack, each with a value in large type and a small unit or icon. The Digital Crown scrolls through other workout views (heart-rate zones, segments, splits, elevation). A swipe right shows the controls (End, Pause or Resume, New, Water Lock) as large tinted round buttons with labels. When paused, the title shows "Paused" and the metrics stop. The summary is a scrolling list of grouped metrics with a "Done" button. Sources: HIG Workouts, WWDC21 10009 (metrics view with elapsed time in yellow and semibold, a controls tab, and sub-seconds hidden in Always On), and the Apple Watch User Guide.
- **REFSIX (referee app, iPhone and Apple Watch).** The App Store listing describes a continuous timer, an additional-time timer and a half-time timer, injury time recorded "with a tap of the screen", Home and Away incidents, and a choice of up to three timers (count up, count down, elapsed, additional). The older REFSIX Apple Watch user guide shows the main match clock in the bottom half, a tap on it to start and stop the additional-time timer, and Home and Away events from the left and right sides of the screen. The design ideas that carry over are one dominant clock, a secondary added-time value in a different colour, and Home on the left and Away on the right, which matches `InputPolicy`.
- **Garmin Futbol (this app).** A round layout: a progress ring on the bezel, score pills on the two halves, the Period label, a large number font for the clock, stoppage in amber, and a heart icon with a zone underline. The layout fits by measuring fonts and dropping rows in a fixed order (score, Period, distance, Stoppage; never the clock or HR). That fitting rule is the part to keep on watchOS, through `ViewThatFits` or layout priorities.
- **Wear_App sibling (Roborazzi, `android/wear/src/test/screenshots/`).** Wear uses black backgrounds, an accent-green bottom segment for the Action_Bar with black text, a bezel ring, the score above the Period label, distance and a heart icon with HR, green and red Sideline panels, a red cross for a missed kick, an amber HALF TIME title, a full-screen GOAL with a team-colour ring, and Material 3 list chips for Settings (lavender, the Wear default, which does not match the app palette). It is more coherent than the Apple UI but generic. It is a cross-platform reference, not a target to copy.

## 5. Constraints the redesign must keep

- **Decision 1.** Native SwiftUI only. Nothing in the Apple UI is shared with Kotlin or Monkey C. The presenters in `FutbolCore` (`PreMatchModel`, `DataPageModel`, `SidelineModel`, `BreakModel`, `ShootoutModel`, `SummaryModel`, `MenuModel`, `ActionBarModel`, `OverlayEvents`, `AlwaysOnModel`) supply the texts, flags and colour roles. A redesign that stays in the views changes no presenter vectors. Any new presenter field (for example a label for the Break stats) has to come from list (a) or (c) of the Strings table, or the main spec has to add it.
- **Strings.** Every visible text comes from the Strings table. The current UI uses some texts that may not be in it: the Break stats are unlabelled today, and labelling them needs existing ids (`SumDist`, `DpPlayingTime` or `SumPlay`, `AvgLabel`, `Sideline`). The "scored" and "missed" quadrant hints should be glyphs, not new words, unless the spec adds ids to list (c), which means editing the main spec (listed as a needed change, not done here).
- **Input model.** Taps by screen half or quadrant on the content area above the Action_Bar (Requirement 3.4), the 0.8 s hold, vertical drag over 30 pt and crown detents for pages, Double Tap through the hidden button, and the Action_Bar ignoring taps while locked. A visible control drawn for a tap area (Resume, Stop, the score halves, the Shootout quadrants) must not become a separate `Button` that takes the tap away from `MatchInput`. Otherwise the lock and the tap tables stop applying. Draw them as decoration inside the input layer.
- **Accessibility identifiers used by the UI tests.** `futbol.action` (a button), the screen containers `futbol.prematch`, `futbol.datapage.0`, `futbol.sideline`, `futbol.break`, `futbol.shootout`, `futbol.summary`, `futbol.savemenu`, the menu rows `futbol.menu.<id>` (buttons), `futbol.confirm.yes`, and the debug labels `futbol.debug.input`, `futbol.debug.lastOverlay` and `futbol.debug.healthAuth`. The tests also depend on geometry. `tap(_:x:y:)` taps normalised points of the screen container (Sideline 0.75/0.25 for Stop, Shootout 0.25/0.3 and 0.75/0.8), and `hold` presses the container. So the element with the screen identifier must keep covering exactly the input area. `overlay(_:)` finds a banner by its static text or by the debug label. Other identifiers in the code (`futbol.clock`, `futbol.score.*`, `futbol.distance`, `futbol.hr`, `futbol.locked`, `futbol.prematch.*`, `futbol.shootout.home/away`, `futbol.summary.page.<n>`, `futbol.alwayson`, `futbol.overlay`, `futbol.settings`, `futbol.choices`, `futbol.recovering`) are not read by the current tests but should be kept for later tests.
- **Haptics, timers and the 1 Hz model** are not part of the look and stay unchanged.

## 6. What this means for the spec

These are directions for the spec-writing step, not decisions:

1. **One layout system for all match screens.** Use the full screen height, with content below the system time, and a bottom control that does not cover the content. The two viable options are a custom bottom Action_Bar placed in a `safeAreaInset(edge: .bottom)`, so the content area shrinks instead of being covered, or a `NavigationStack` with a `.toolbar` `bottomBar` item, which uses the system grid and Liquid Glass but adds a navigation container that the root screens do not have today. The first keeps the current tap geometry simplest. The spec should choose one.
2. **A type scale with a few fixed roles.** Hero (the clock, using the largest style that fits, monospaced digits, rounded design), primary values (score, HR, Break duration), secondary values with a small unit, and labels at 12 pt or more. Fitting by `ViewThatFits` or `minimumScaleFactor` on the hero only, with a drop order like Garmin's. Test at the default size, the largest standard Dynamic Type size and an accessibility size.
3. **Colour roles from `Theme`, used with care.** Accent for the Action_Bar and progress, team colours for score and Shootout, amber only for stoppage and Breaks, red for Stop and destructive actions. Use `Theme.onColor` for text on any coloured fill. Keep a black background (no full-screen colour during play). Check every text and background pair at 4.5:1 or better, and use shapes as well as colour for scored and missed, lock and no-GPS.
4. **Visible tap areas as decoration.** Faint dividers or tinted halves for goals on Data Page 0, panels for Resume and Stop, and quadrant hints in the Shootout, all inside `MatchInput`.
5. **A progress indicator that fits the rectangular screen.** The ring is a Garmin and round-Wear idiom. On a rectangle, either an inset rounded-rectangle track that follows the display corners or a thin bar is better. This is the clearest case of the open question "Garmin look or native watchOS look".
6. **Menus as native lists with titles.** Navigation title or section header for prompts, destructive roles, a confirmation button labelled with the action verb from list (a), and SF Symbols on the rows where a matching symbol exists.
7. **Full-screen event overlays and covering toasts.**
8. **Always On as the dimmed form of the same layout.** No layout jump, a system-advanced clock, static secondary values, and a dimmed Action_Bar.
9. **Screenshot-based acceptance.** Add screenshots for the screens that have none today (Data Page 1, Settings, value list, Always On if the simulator can force it, GOAL flash, banners, locked state). Run on at least the smallest and largest simulator available on the Mac (for example 41 or 42 mm and 46 or 49 mm), which needs those simulators to be installed. Acceptance needs a written checklist per screen (nothing under the Action_Bar, no text under 12 pt, contrast pairs, identifiers unchanged), because pixel-diff tests are not set up for watchOS here.

## 7. Open points for the user (to go into design.md)

- **Wear OS in this phase?** The Wear_App screenshots look better than the Apple ones and fit round screens, but they share some weaknesses (unlabelled Break stats, default lavender Settings chips, small score). The user asked about Apple Watch. Recommendation: Apple Watch only in this phase, with a later optional Wear pass that reuses the same per-screen content decisions.
- **Garmin look or native watchOS look?** The differences are the bezel ring against a rectangular screen, the centred stack against Workout's left-aligned metrics, and the fixed Garmin palette against system colours. Recommendation: keep the Garmin content, order and colour roles (team colours, amber stoppage, accent green) for recognisability, and follow watchOS conventions for layout, type, controls, menus and Always On.
- **Mock-ups?** Mock-ups can be made on this Linux host. Google Chrome (headless) and ImageMagick `convert` are installed, so HTML or SVG mock-ups at 187 × 223 pt (374 × 446 px) can be rendered to PNG. SF Compact is not installed and its licence limits use to Apple platforms, so mock-ups would use a stand-in font and would show the layout, not the exact type. Recommendation: produce a small set (Data Page 0, Sideline, Shootout, Summary page 0, a Break) under `.kiro/specs/watch-ui-redesign/mockups/` (first made under `.agents/tasks/watch-ui-redesign/mockups/`, now copied here), so the user can choose between the Garmin-like and the native variants before implementation.

## 8. Sources

Apple Human Interface Guidelines (fetched 2026-12-13 through the page data at `https://developer.apple.com/tutorials/data/design/human-interface-guidelines/<page>.json`):

- Designing for watchOS: https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos
- Workouts: https://developer.apple.com/design/human-interface-guidelines/workouts
- Always On: https://developer.apple.com/design/human-interface-guidelines/always-on
- Layout (watchOS: no more than two text buttons side by side): https://developer.apple.com/design/human-interface-guidelines/layout
- Typography (watchOS default 16 pt, minimum 12 pt, SF Compact): https://developer.apple.com/design/human-interface-guidelines/typography
- Color (watchOS background colour): https://developer.apple.com/design/human-interface-guidelines/color
- Accessibility (140 % text enlargement on watchOS, 44 × 44 pt targets, contrast, not colour alone): https://developer.apple.com/design/human-interface-guidelines/accessibility
- Buttons (capsules, full-width primary actions, toolbar corners): https://developer.apple.com/design/human-interface-guidelines/buttons
- Toolbars (watchOS top corners and bottom bar): https://developer.apple.com/design/human-interface-guidelines/toolbars
- Gestures (Double Tap and primary action): https://developer.apple.com/design/human-interface-guidelines/gestures
- Digital Crown: https://developer.apple.com/design/human-interface-guidelines/digital-crown
- Page controls and Tab views (vertical pages): https://developer.apple.com/design/human-interface-guidelines/page-controls, https://developer.apple.com/design/human-interface-guidelines/tab-views
- Lists and tables: https://developer.apple.com/design/human-interface-guidelines/lists-and-tables
- Action sheets and Alerts (verbs, destructive style, Cancel): https://developer.apple.com/design/human-interface-guidelines/action-sheets, https://developer.apple.com/design/human-interface-guidelines/alerts
- Materials (watchOS modal sheets): https://developer.apple.com/design/human-interface-guidelines/materials
- Apple Design Resources (device templates and layout grids): https://developer.apple.com/design/resources/

Apple developer documentation:

- Designing your app for the Always On state: https://developer.apple.com/documentation/watchos-apps/designing-your-app-for-the-always-on-state
- `isLuminanceReduced`: https://developer.apple.com/documentation/swiftui/environmentvalues/isluminancereduced
- `Text(timerInterval:pauseTime:countsDown:showsHours:)`: https://developer.apple.com/documentation/swiftui/text/init(timerinterval:pausetime:countsdown:showshours:)
- `handGestureShortcut(_:isEnabled:)`: https://developer.apple.com/documentation/swiftui/view/handgestureshortcut(_:isenabled:)
- `scenePadding(_:edges:)`: https://developer.apple.com/documentation/swiftui/view/scenepadding(_:edges:)
- `containerBackground(_:for:)`: https://developer.apple.com/documentation/swiftui/view/containerbackground(_:for:)
- `ToolbarItemPlacement.bottomBar`: https://developer.apple.com/documentation/swiftui/toolbaritemplacement/bottombar
- `TabViewStyle.verticalPage`: https://developer.apple.com/documentation/swiftui/tabviewstyle/verticalpage
- Sample "Build a workout app for Apple Watch": https://developer.apple.com/documentation/healthkit/build-a-workout-app-for-apple-watch

WWDC sessions (transcripts on the pages):

- WWDC23 "Design and build apps for watchOS 10" (layout grids, dial and infographic views, toolbar placements, full-screen colour, vibrant materials): https://developer.apple.com/videos/play/wwdc2023/10138/
- WWDC23 "Update your app for watchOS 10": https://developer.apple.com/videos/play/wwdc2023/10031/
- WWDC21 "Build a workout app for Apple Watch" (metrics view, controls tab, Always On without sub-seconds): https://developer.apple.com/videos/play/wwdc2021/10009/
- WWDC23 "Build a multi-device workout app": https://developer.apple.com/videos/play/wwdc2023/10023/
- WWDC24 "What's new in watchOS 11" (Double Tap: scrolls lists and vertical tabs; primary action highlight): https://developer.apple.com/videos/play/wwdc2024/10205/

Third-party and other:

- REFSIX App Store listing: https://apps.apple.com/us/app/refsix-soccer-referee-app/id1235649461
- REFSIX Apple Watch user guide (PDF, 2017): https://assets.refsix.com/docs/user-guide/REFSIX-Apple-Watch.pdf
- Apple Watch User Guide (Workout app): https://support.apple.com/guide/watch/welcome/watchos. The individual Workout pages load through JavaScript and could not be read from this host, so the description of the Workout app above comes from the HIG Workouts page, the WWDC21 sample, and general knowledge of the app (UNVERIFIED in detail).

Web search engines (DuckDuckGo, Bing) blocked automated queries from this host, so other referee apps could not be surveyed. The findings rest on Apple's guidance, Apple Workout, REFSIX and the two sibling apps.

Contrast ratios in this report were computed with the WCAG 2 relative-luminance formula from the `Theme` RGB values.
