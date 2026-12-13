# Design: Watch UI redesign (Apple Watch and Wear OS)

## Overview

This phase replaces the look of the Watch_App (`apple/FutbolWatch/UI/`) without changing what it does. The presenters in `FutbolCore` already supply every text, flag and colour role, so the work is in the SwiftUI views: one shared screen layout (system-time header, Content_Area, Action_Bar), a small type scale, colour rules that pass contrast checks, visible tap regions drawn inside the existing input layer, full-screen event overlays, and an Always On view that keeps the Data Page 0 layout. A debug-only Screen_Catalogue renders every screen state from fixture models at several sizes and text sizes, so the result can be reviewed from screenshots without a running match. The research behind each choice, with sources, is in `.kiro/specs/watch-ui-redesign/research.md`. Mock-ups of the main screens are in `.kiro/specs/watch-ui-redesign/mockups/` (`contact-sheet.png`).

The Wear_App (`android/wear`, Compose for Wear OS) gets the same redesign in this phase (answer Q1 = B). It reuses the per-screen content decisions below (labels, order, drop order, overlays, colour roles, contrast) and applies Wear OS conventions: the time text at the top, the bezel progress ring on round screens, the existing bottom-segment Action_Bar, Wear Material 3 lists and an outline-only ambient screen. Its design is in section "Wear OS" below; the sections before it describe the Watch_App and are the reference for the content decisions.

The design implements option A of question Q2 (native platform layout, Garmin content and colours).

## Questions asked of the user

These were open until the user answered them (see "Answers (2026-12-13)").

- **Q1. Wear OS in this phase?** The user asked about Apple Watch. The Wear_App screenshots (`android/wear/src/test/screenshots/`) look better than the Apple ones but share some weaknesses: unlabelled Break stats, the default lavender Settings chips, a small score, and white text on the accent green (3.1:1, `Theme.onColor(ACCENT)` returns white on Android too). Options: **A** Apple Watch only now; a later Wear phase reuses the per-screen content decisions of this design. **B** Both in this phase; it adds a Kotlin/Compose task group mirroring tasks 2 to 8, Roborazzi screenshots as acceptance, and the `Theme.kt` helpers.
- **Q2. Garmin look or native watchOS look?** **A (designed below)** Keep the Garmin content, order and colour roles (team colours, amber stoppage, accent green, Home left and Away right, the drop order) and use the platform conventions for layout, type, controls, menus and Always On: on watchOS a thin progress bar instead of the ring, a title in the system-time row, full-width tinted Action_Bar. **B** Garmin-like: the progress track runs along the rounded display edge (`mockups/06-datapage0-garmin-variant.png`) and Data Page 0 is a centred stack with the Period label between the score pills.
- **Q3. Mock-ups.** Mock-ups were produced (20 PNGs in `mockups/`, layout only, stand-in font and icons, Apple Watch only). The question was whether they are enough to approve the look.
- **Q4. Time of day on Data Page 1 (small).** Parity F9 lists the time of day on page 1. watchOS always shows the system time at the top right, so the design drops the app's own copy and uses the row for a larger layout.

## Answers (2026-12-13)

- **Q1: B.** Wear OS gets the same redesign in this phase. Section "Wear OS" designs it, tasks.md group 7 builds it, and "Changes the main spec would need" lists the Wear items. Wear conventions apply; round screens keep the bezel ring.
- **Q2: A.** Garmin content, order and colour roles, with the platform conventions for layout, type, controls, menus and Always On / ambient. This is the design as written. The option B paragraph in "Data Page 0" is kept for the record and is not built.
- **Q3: the mock-ups are enough.** No more variants are made. The user checks the result visually on the Apple Watch simulator and the Wear emulator, so acceptance ends with a pause in which the user inspects both apps on the Mac (tasks.md task 8.3, Acceptance Criterion 18). The Wear_App has no mock-ups; its reference is the Apple mock-ups for content and its own Roborazzi images for the look.
- **Q4: drop the time of day from Data Page 1**, as designed. On Wear OS the time text at the top of every match screen shows the time (Requirement 7.1), so the same rule holds there.

## Technology stack (Watch_App, locked once approved)

SwiftUI on watchOS 10 and later (deployment target in `apple/project.yml`), Swift 6 as today, SF Symbols for icons, SwiftUI `Shape` for the whistle glyph and the zone bar. No third-party packages, no UIKit, no new build tools. Tests: XCTest in `FutbolWatchTests` (Screen_Catalogue, `ImageRenderer`), the existing XCUITest suite in `FutbolWatchUITests`, and XCTest in `FutbolCore` on Linux (`scripts/apple.sh core-test-docker`) for the contrast helpers. The mock-up generator is Python 3 with headless Chrome and ImageMagick on the Build_Host and is not part of the app.

## Files (Watch_App)

| File | Change |
|---|---|
| `apple/FutbolWatch/UI/Scaffold.swift` (new) | `MatchScaffold` (header, Content_Area, Action_Bar), `HeaderTitle`, `ActionBar` (moved from `Screens.swift`), `PageIndicator`, `UIMetrics` (fixed sizes) |
| `apple/FutbolWatch/UI/Glyphs.swift` (new) | `WhistleShape`, `ZoneBar`, `KickMark`, `ScorePill`, `StatTile`, the SF Symbol names per role |
| `apple/FutbolWatch/UI/Screens.swift` | New layouts for PreMatch, Data Pages, Sideline, Break, Shootout, Summary; `ViewThatFits` variants |
| `apple/FutbolWatch/UI/Menus.swift` (new) | `MenuList` (moved), item icons and roles, Save menu styling |
| `apple/FutbolWatch/UI/Overlays.swift` (new) | `EventOverlay` (full screen), `Toast`, `AlwaysOnScreen` (replaces `OverlayBanner`, `AlwaysOnView`) |
| `apple/FutbolWatch/UI/RootView.swift` | Uses `MatchScaffold`; confirmation button labels; overlay hit testing; Always On branch |
| `apple/FutbolWatch/UI/ThemeColors.swift` | `Color` for `Theme.textOn` and `Theme.badText` |
| `apple/FutbolWatch/Logic/WatchView.swift` | One new field `endHalfActionText` for the confirmation button |
| `apple/FutbolCore/Sources/FutbolCore/Theme.swift` | Pure helpers `relativeLuminance`, `contrastRatio`, `textOn`, constant `badText` |
| `apple/FutbolCore/Tests/FutbolCoreTests/ThemeTests.swift` | Contrast table tests |
| `apple/FutbolWatchTests/UI/ScreenCatalogueTests.swift`, `CatalogueFixtures.swift`, `UIStringsTests.swift` (new) | Screen_Catalogue, fit test, Strings ids used by the UI |

`apple/project.yml` takes the test sources by folder (`FutbolWatchTests`), so the new folder needs no project change. No presenter, Behaviour_Vector, input rule, script or Mailbox word changes.

## Layout system

**Decision.** Every match screen is a `MatchScaffold` with three parts. The alternative, a `NavigationStack` with `.toolbar` items (`topBarLeading` title, `bottomBar` button), would give the system grid and Liquid Glass for free, but it adds a navigation container to root screens that have none today. That changes how the sheets, the back gesture (Requirement 3.7 of the main spec) and the hidden Double Tap button behave, and puts the Primary_Action inside a toolbar the input layer does not own. The custom scaffold keeps the current input and identifier structure and needs no behaviour change, so it is chosen.

1. **Header** (in the top safe area, beside the system time). A single-line title at the top leading edge: leading padding 12 pt (clear of the corner), maximum width 55 % of the screen width so it never reaches the system time, `.headline`, `lineLimit(1)`, `minimumScaleFactor(0.7)`. It uses `.ignoresSafeArea(edges: .top)` and is vertically centred in the top safe-area inset, so it sits on the system time's line as watchOS navigation titles do. It is decoration only (not in the input layer, `accessibilityAddTraits(.isHeader)`). Per screen: PreMatch the app name with the ball symbol; Data Pages the Period label; Sideline a pause symbol and "Sideline"; Break the Break title; Shootout the Shootout title; Summary page 0 a checkered-flag symbol and the score header, period pages the Period title; menus none (the sheet has its own close control).
2. **Content_Area**. Everything between the top safe-area inset and the Action_Bar. It is the frame the input layer (`MatchInput`) covers and the element that carries the screen identifier (`futbol.datapage.<n>` and so on), exactly as today. Inner padding is 8 pt on both sides, 12 pt on the trailing side on paged screens (room for the page indicator).
3. **Action_Bar**. A capsule, fixed height 40 pt, 8 pt from the left and right edges and 4 pt above the bottom edge. The scaffold ignores the bottom safe area, so the bar sits in the bottom corners as watchOS 10 bottom toolbar buttons do; the capsule's round ends follow the display corners. 4 pt gap above it. The Save menu has no Action_Bar (as today).

Resulting Content_Area on 42 mm: top inset 48 pt, measured on the Series 12 (42 mm) simulator (read from the layout at run time, never hard-coded; the first estimate of 31 pt was wrong, see "Decisions after acceptance"), bottom at 223 − 4 − 40 − 4 = 175 pt, so about 187 × 127 pt (width × height). Today's Content_Area is about 112 pt tall, because the bar sits above the bottom safe area. On 40 mm (162 × 197 pt, inset scaled to 42 pt, unverified) it is about 162 × 107 pt.

The input layer stays one `MatchInput` modifier on the Content_Area in `RootView.inputLayer`. Screens draw their tap regions as plain views with `allowsHitTesting(false)` where they would otherwise take a tap; they add no gestures and no `Button`s inside the Content_Area.

## Type scale

| Role | Font | Used for |
|---|---|---|
| Hero | `.system(size: hero, weight: .semibold, design: .rounded)`, `@ScaledMetric(relativeTo: .largeTitle) hero = 50`, `.monospacedDigit()`, `lineLimit(1)`, `minimumScaleFactor(0.6)` | Event overlay sub-texts (50); Match Clock on Data Page 0 and Shootout scores at 42 |
| Hero small | same, `heroSmall = 36` | Break duration, Sideline clock (28), FULL TIME score pills (30) |
| Score | `.title2`, rounded, bold | Score pills |
| Value | `.title3`, rounded, semibold, monospaced digits | Metrics, Data Page 1 values, Summary and Break tile values (`.headline` in the tiles) |
| Body | `.headline` / `.body` | Action_Bar label (`.headline`), menu rows, toasts, Sideline area labels |
| Label | `.footnote`, MUTED | Units, tile labels, "left", "n not synced" |

Hero, Hero small and Score scale with Dynamic Type up to `xxxLarge` in the last fitting variant of each screen and without a cap in the other variants (see "Fitting rule").

No `.caption2`, no fixed `.system(size:)` without `@ScaledMetric`, nothing under 12 pt at the default size. The debug labels keep their 1 pt, 0.01-opacity form (they are invisible). Digits that change every second use `.monospacedDigit()`.

## Colour

Black background everywhere. Colour roles stay those of `Theme` (Parity F27): ACCENT for the Action_Bar, progress and positive states; STOPPAGE amber only for Stoppage Time, half-time Breaks and a due half prompt; HOME and AWAY for score and Shootout; BAD for Stop, errors and destructive rows; MUTED for labels; DIM only for dividers and tracks, never for text.

New pure helpers in `FutbolCore/Theme.swift` (UI helpers, no presenter or vector use; the Kotlin `Theme.kt` gets the same helpers for the Wear_App, see "Wear OS", "Colour (Wear OS)"):

- `relativeLuminance(_ rgb: Int) -> Double` and `contrastRatio(_ a: Int, _ b: Int) -> Double` (WCAG 2 formulas).
- `textOn(_ bg: Role) -> Role`: `.bg` (black) or `.text` (white), whichever has the higher contrast ratio with `bg`. It replaces `onColor` in the watch UI, because `onColor` uses Rec. 601 luma and picks white on ACCENT (3.1:1). `onColor` stays unchanged for its existing callers and vectors.
- `badText = 0xFF453A`: the red used for text and glyphs on black. BAD `0xAA0000` on black is 2.7:1 and fails both 4.5:1 and 3:1. BAD stays the fill colour (white text on it is 7.7:1). Zone 5 (also `0xAA0000`) uses `badText` for the heart glyph.

Pairs used by the design (ratios from the WCAG formula; `ThemeTests` asserts each one):

| Foreground on background | Ratio | Use |
|---|---|---|
| TEXT on BG | 21 | Values |
| MUTED on BG | 9.0 | Labels |
| ACCENT on BG | 6.9 | GPS OK, scored mark, Resume glyph |
| STOPPAGE on BG | 11.0 | Stoppage text, HALF TIME title |
| HOME on BG / AWAY on BG | 8.6 / 19.7 | Shootout scores, header score |
| badText on BG | 6.2 | Stop glyph, missed mark, destructive rows |
| BG on ACCENT / STOPPAGE / HOME / AWAY | 6.9 / 11.0 / 8.6 / 19.7 | Action_Bar, pills, toasts |
| TEXT on BAD | 7.7 | Error toasts |
| MUTED on `0x333333` | 5.4 | Locked or disabled Action_Bar |
| TEXT on ACCENT 25 % over BG, TEXT on BAD 35 % over BG | > 12 | Sideline panels |

Glyph pairs need 3:1, text pairs 4.5:1. The zone colours ZONE_1 to ZONE_4 on BG are 9.0, 8.2, 6.9 and 11.0.

State is never colour alone: GPS uses `location.fill` (OK), `location` (weak) and `location.slash` (none); HR uses `heart.fill` or `heart.slash` ("--"); a Kick is `checkmark` (scored) or `xmark` (missed); the HR zone is also the number of filled segments in `ZoneBar`; the lock is a `lock.fill` glyph.

## Fitting rule

Each match screen body is a `ViewThatFits(in: .vertical)` over two or three variants, so the first variant that fits the Content_Area at the current size and text size is shown. Variant A is the designed layout and must fit on 42 mm at the default text size (Summary page 0: C1, see "Summary"); the last variant must fit on 40 mm at `accessibility3`.

To make that last case possible, the last variant of each match screen limits the scaling of the Hero, Hero small and Score roles with `.dynamicTypeSize(...DynamicTypeSize.xxxLarge)`; the earlier variants scale without a cap. Labels, Body, Value and the Action_Bar keep full scaling in every variant. Row heights given in this design (for example the 30 pt score row and the 18 pt progress row of Data Page 0) are minimums (`frame(minHeight:)`), not fixed heights, so scaled text grows its row instead of being clipped. The fit test measures each variant with these caps applied. The drop order is fixed per screen (below) and never removes the Match Clock, the score, the HR value or a running Stoppage Time (Requirement 1.2). Variants are separate `@ViewBuilder` functions so the fit test can measure each one.

## Screens

Positions are for 42 mm (Content_Area 187 × 127 pt; the mock-ups were drawn for the first estimate of 187 × 144 pt, so their vertical gaps are larger than on the watch). The mock-up for each screen is named in brackets.

### PreMatch [`01-prematch`]

Header: ball symbol (ACCENT) and `title`. Content, centred column: the half text ("45 min × 2") in Hero small 30; a row of two status chips (capsule outline in the status colour, 1.5 pt): GPS symbol by quality plus `gpsText`, HR symbol plus `hrText`; then, if present, `arrow.triangle.2.circlepath` plus the unsynced text (Label); then the `ProgressView` while recovering. Action_Bar "Start". The debug label `futbol.debug.healthAuth` becomes 1 pt at opacity 0.01 like the other debug labels (it stays readable by `HealthAuthSetupTest` through its accessibility label). Variants: B drops the status chip outlines and puts the chips on two lines; C drops the unsynced row.

### Data Page 0 [`02-datapage0`, `03-datapage0-stoppage-due`, `04-datapage0-locked`, `07-datapage0-40mm`]

Header: Period label. Content, top to bottom:

1. Score row (30 pt), only when `scoreShown`: `ScorePill` for Home at the leading edge, for Away at the trailing edge (filled team colour, digits in `textOn`, minimum width 54 pt). The pills sit over the two goal halves, which is the visible cue for "tap left for Home, right for Away".
2. Match Clock, Hero at 42, centred.
3. Progress row (16 pt): the count-down marker ("left", Label) at the leading edge when present, a 4 pt capsule track (DIM) with the fill (`ringFraction`, ACCENT) in the middle, and `stoppageText` in STOPPAGE at the trailing edge. In stoppage the fill is STOPPAGE and full.
4. Metrics row: `flag.fill` (MUTED) and the distance text, or `location.slash` (MUTED) and the distance text when `noGps`; at the trailing edge `heart.fill` in the zone colour (TEXT when there is no zone, `heart.slash` when the value is "--") and the HR value in TEXT, with a 5-segment `ZoneBar` under it when a zone is known.

Score off: the score row is absent and the clock moves up. Lock: shown in the Action_Bar only (the `futbol.locked` identifier moves to that glyph). Page indicator: two dots. Gaps between the rows are at least 1 pt and the column has no vertical padding. Variants: B shrinks the clock to 36 and drops the `ZoneBar`; C shrinks the clock to 30, drops the progress row and the distance, and moves `stoppageText` between the score pills. Variant A fits the real 42 mm Content_Area (127 pt) at the default text size, so distance and the progress row are shown there.

Option B of Q2 (not chosen, Q2 = A) would instead draw the progress as a 4 pt track inset 3 pt from the display edge, starting at the top centre and running clockwise (`RoundedRectangle` with the display corner radius taken from `UIMetrics`, ignoring all safe areas), and put the Period label between the pills. The rest would be the same.

### Data Page 1 [`08-datapage1`]

Header: Period label. Four rows, left aligned, evenly spaced: `play.fill` (ACCENT) + Playing Time value + `playingTimeLabel` (Label, trailing); `chevron.right` + speed + `speedUnit`; `chevron.right.2` + max speed + `maxSpeedUnit`; `flame.fill` (STOPPAGE) + calories + `caloriesUnit`. When `noGps`, the two speed rows show `location.slash` instead of the chevrons. The time of day is not drawn (Q4). Page indicator: two dots. Variant B puts each label on its own line above the value, drops the icons and has no gaps or vertical padding.

### Sideline [`09-sideline`]

Header: `pause.fill` and the Sideline title, so the screen reads as paused. The Content_Area is split at its exact middle, as `InputPolicy.onTap` splits it:

- Top-left quadrant: a panel (rounded rect, radius 14, inset 4 pt from the quadrant edges) filled ACCENT at 25 % with a 2 pt ACCENT border, `play.fill` and `resumeLabel`. Top-right: the same with BAD at 35 %, a `badText` border, `stop.fill` and `stopLabel`. Identifiers `futbol.sideline.resume` and `futbol.sideline.stop` stay on these panels.
- Bottom half: one outlined region (1.5 pt MUTED border, radius 14, inset 4 pt) holding the clock (Hero small 28, no vertical padding) with `stoppageText` (STOPPAGE) beside it, and below them `WhistleShape` plus `endHalfLabel` (`futbol.sideline.endhalf`).

Variants: B drops the panel icons; C drops the stoppage text beside the clock only if it is not running (it is kept when it runs) and shrinks the clock to 24; D shrinks it to 20, drops the whistle, sets the End half label in `.footnote` and insets the region 1 pt.

### Breaks: HALF TIME, ET half time [`10-halftime`] and FULL TIME [`11-fulltime`]

Header: the Break title, in STOPPAGE for half-time and ET half-time Breaks, TEXT for FULL TIME.

HALF TIME and ET half time: the Break duration in Hero small 36, then a 2 × 2 grid of `StatTile`s (Label over Value): `SumDist` "Dist" with `distanceText`, `SumPlay` "Play" with `playingTimeText`, a heart glyph and `avgLabel` ("avg") with `avgHrText`, `Sideline` with `sidelineText`. Tiles whose value is nil are left out and the grid closes up. Labels come from `Strings.text(id)`; all four ids are in list (a).

FULL TIME: the final score as two `ScorePill`s (height 44, Score font at 30) when `scoreText` is present, then the duration (Value, MUTED) if present, then the stat tiles that have values. `scoreText` is shown as a single centred text when it cannot be split into exactly two integers (the UI does not parse anything else).

Action_Bar: the next Period name or "Options". Variants: B uses one row of two tiles per line with Label and Value inline; C drops the Sideline tile, then the Dist tile.

### Shootout [`12-shootout`]

Header: the Shootout title. The Content_Area shows the four quadrants of `InputPolicy` with a 1 pt DIM vertical divider at the middle and a 1 pt DIM horizontal divider at the middle (inset 10 pt). Top quadrants (scored): the team label in the team colour (Label size) and the Shootout score in Hero (42) in the team colour, with a small MUTED `checkmark` near the divider as the "scored" hint. Bottom quadrants (missed): the `KickMark` row (`checkmark` ACCENT for scored, `xmark` `badText` for missed, 11 pt, `hiddenText` before them when Kicks are hidden) and a small MUTED `xmark` as the "missed" hint. The match score (`matchScoreText`) sits at the bottom centre over a black backing, with a ball symbol so it reads as the goals score. Identifiers `futbol.shootout.home` and `futbol.shootout.away` stay on the score texts. Variants: B drops the hint glyphs; C shrinks the scores to Hero small 24 and puts the Kick-mark row 3 pt under the horizontal divider, so the match score does not cover it. Horizontal fallback of the Kick-mark row (a `ViewThatFits(in: .horizontal)` inside each bottom quadrant, independent of the vertical variant): first the row as above (11 pt marks, 2 pt spacing); if it is wider than its quadrant, 9 pt marks with 1 pt spacing; if that is still too wide, only the last 3 Kicks with a larger "+n" (the model's hidden count plus the marks left out). The row keeps 2 pt from the divider and the screen edge and never crosses the centre divider. At the default text size on 42, 46 and 49 mm the first row fits, so today's layout stays.

### Summary [`13-summary0`]

Header: page 0 a checkered-flag symbol and the score header (`.scoreboard` in team colours, `.fullTime` and `.scoreLine` as text); period pages the Period title. Page 0 content: the rows as a two-column grid of `StatTile`s in model order (label from `Row.label`, value `.headline`, no wrapping). Period pages: the duration (Value) with `stoppageText` beside it, then the rows as tiles, then `playBar` and `distanceBar` as 4 pt bars when present. Page indicator: one dot per page (replaces the 8 pt "1/3"). `futbol.summary.page.<n>` stays on the page content. Variants: B shows tiles with Label and Value inline in one column; C drops rows from the end in the fixed order Max speed, Calories, Sideline, Elapsed (never Playing Time, distance or HR). With all seven totals, variant A needs four tile rows (about 140 pt), more than the real 42 mm Content_Area; on 42 mm at the default text size the designed variant of page 0 is therefore C1 (Max speed dropped; it stays on Data Page 1 and the period pages), and A shows on 46 and 49 mm. The fit test asserts C1 for Summary page 0 and A for every other screen.

### Menus and prompts [`15-half-prompt`]

`MenuList` stays a `List` in a sheet with the system material and close control. The title (`model.title`, for example "Half time?") becomes the `Section` header in `.headline`, TEXT, so it no longer looks like a row. Rows keep `Button` and `futbol.menu.<id>`. Each row gets an SF Symbol by item id: endHalf `WhistleShape`, endMatch and endShootout `flag.checkered`, undoGoal and undoKick `arrow.uturn.backward`, settings `gearshape.fill`, lock `lock.fill`, pause `pause.fill`, extraTime `timer`, penalties `soccerball`, save `square.and.arrow.down`, discard `trash`, resume `play.fill`, Settings items none. endMatch, endShootout and discard use `Button(role: .destructive)` with `badText` label and icon. Sublabels are Label size; in Settings the current value sublabel is ACCENT. Toggles keep `checkmark.circle.fill` (ACCENT) and `circle` (MUTED). Value lists keep the current `MenuList` (the F22 crown `Picker` is a behaviour question outside this phase). Disabled rows keep `.disabled`.

### Save menu [`14-savemenu`]

The same `MenuList`, with no title and no header: `MenuModel.saveMenu` has `title: nil`, and in SAVE_MENU `WatchView.build` sets no field that carries the score, so the design adds none. The Save row uses `.listItemTint(ACCENT)` with its label and icon in `textOn(ACCENT)` (black); a `ProgressView` replaces its icon while `busy`. Discard is destructive as above. Resume uses `play.fill`. `interactiveDismissDisabled` and `futbol.savemenu` stay.

### Confirmation [`16-confirm-discard`]

`.confirmationDialog` stays. The confirm button is labelled with the action, not "✓": `Strings.text("Discard")`, `Strings.text("EndMatch")`, `Strings.text("EndShootout")`, or `WatchView.endHalfActionText` for End half. `WatchView.build` sets `endHalfActionText = Labels.endHalfLabel(c.getPeriod(), settings.numPeriods(), confirm: false)` in PLAYING and PAUSED, next to `endHalfConfirmText`. Discard, End match and End shootout use `role: .destructive`; End half does not. The identifiers `futbol.confirm.yes` and `futbol.confirm.no` stay; the cancel button stays the system close control.

### Overlays and toasts [`17-goal-flash`, `18-halftime-banner`, `19-toast-saved`, `20-toast-error`]

Two kinds, chosen by event:

- **Event overlays**: GOAL flash, end-of-half banners, decided banner. Full screen (`ignoresSafeArea()`), opaque black. Centred column: a 40 pt symbol in the event colour (GOAL: `soccerball` in the team colour; HALF TIME and ET half time: `WhistleShape` in STOPPAGE; FULL TIME and END OF ET: `WhistleShape` in TEXT; decided: `trophy.fill` in the winning team colour), the text (`OverlayEvents.text`) in `.title2` bold in the same colour, and the sub-text (`OverlayEvents.subText`, the new score or the Period length) in Hero.
- **Toasts**: every `.toast` and `recorderLostToast`. A full-width capsule (8 pt side insets, minimum height 44 pt), placed 2 pt below the top of the Content_Area, opaque fill ACCENT for `.ok` and `.info`, BAD for `.error` and `recorderLostToast`, text `.headline` in `textOn(fill)`, `checkmark` before the text for `.ok`. Two lines at most, `minimumScaleFactor(0.8)`.

Durations, the event queue in `RootView.showNext` and the texts are unchanged (Parity F26). Hit testing: all overlays use `allowsHitTesting(false)`, so taps reach the input layer as they do around today's small banner, except the toast with `HealthAccessNeeded`, which keeps `onTapGesture { host.toastTapped(e) }` (the only toast with a tap action). The identifier `futbol.overlay` and the accessibility label stay on both kinds, so `WatchUI.overlay(_:)` finds them.

### Action_Bar [all screens]

`Button` with a custom `ButtonStyle`: capsule fill, `.headline` label, `lineLimit(1)`, `minimumScaleFactor(0.7)`, pressed scale 0.97.

| State | Fill | Label |
|---|---|---|
| Default | ACCENT | `textOn(ACCENT)` |
| Half prompt due (`labelId` is `HalfPrompt`, `FullPrompt`, `EtHalfPrompt` or `EndOfEtPrompt`) | STOPPAGE | `textOn(STOPPAGE)` |
| Locked | `0x333333` | `lock.fill` + label, MUTED |
| Not enabled | `0x333333` | MUTED |
| Always On | none, 2 pt MUTED outline | MUTED |

Locked keeps today's rule: the tap does nothing, the hidden Double Tap button still works. `futbol.action` stays on the `Button`. Double Tap gets no visual highlight in this phase (backlog).

### Page indicator

`PageIndicator(count:current:)` at the trailing edge of the Content_Area, vertically centred, 3 pt from the edge: the current page a 7 pt TEXT dot, others 5 pt MUTED dots, 5 pt apart. Drawn only when `count > 1`. Decoration: `accessibilityHidden(true)`, no hit testing. Paging stays the custom drag and crown input (a vertical `TabView` would let Double Tap scroll instead of running the Primary_Action).

### Always On [`05-alwayson-datapage0`]

`RootView` keeps the `isLuminanceReduced` switch and `AlwaysOnModel`. `AlwaysOnScreen` uses the same `MatchScaffold` and the same Data Page 0 layout functions as the awake screen, so the score row, clock row, progress row, metrics row and Action_Bar are at the same positions:

- Header: `AlwaysOnModel.periodLabel` in MUTED.
The values below that do not come from `AlwaysOnModel` come from a snapshot. When `isLuminanceReduced` becomes true (`onChange(of:)`), `RootView` stores `v.dataPage?.primary` in `@State aoSnapshot` (nil outside PLAYING). `AlwaysOnScreen` draws the pills, the fill, the distance and the HR from `aoSnapshot`, so the 1 Hz model update, which keeps running, does not redraw them. Only the `Text(timerInterval:)` clock advances. `RootView` clears the snapshot when `isLuminanceReduced` becomes false. A state change while dimmed (for example the Period ends) still rebuilds the view from `AlwaysOnModel`; the snapshot is then cleared if the new state is not PLAYING. Live HR in Always On is not chosen: it would need an amendment to main-spec Requirement 4.3.

- Score row: in PLAYING, the snapshot pill texts as outline pills (2 pt team-colour stroke, digits in the team colour, no fill). In other states `AlwaysOnModel.scoreText` as one centred Score text. Absent when score is off.
- Clock: `Text(timerInterval:countsDown:)` from `AlwaysOnModel` when `running`, else `fixedText`; same font, TEXT at 85 %.
- Progress row: the track and the snapshot fill in MUTED; "left" and the stoppage text are hidden (they change by the second).
- Metrics row: in PLAYING only, the snapshot distance and HR at 50 % opacity; empty otherwise.
- Action_Bar: outline form, no action (the system wakes the screen on the first tap).

Other states (Sideline, Breaks, Shootout, Summary) show this same face in Always On, which meets Requirement 4.3 of the main spec. Their content changes on wrist drop, but the frame, header and Action_Bar do not move. The `futbol.alwayson` identifier stays.

## Accessibility identifiers

| Identifier | Status |
|---|---|
| `futbol.action`, `futbol.prematch`, `futbol.datapage.<n>`, `futbol.sideline`, `futbol.break`, `futbol.shootout`, `futbol.summary`, `futbol.savemenu`, `futbol.menu.<id>`, `futbol.menu.choice.<v>`, `futbol.confirm.yes`, `futbol.confirm.no`, `futbol.debug.input`, `futbol.debug.lastOverlay`, `futbol.debug.healthAuth`, `futbol.overlay`, `futbol.settings`, `futbol.choices` | Unchanged name and role. The six screen containers keep covering exactly the Content_Area, which is now taller (127 instead of about 112 pt on 42 mm); the tests tap normalised points, so they hit the same quadrants. |
| `futbol.clock`, `futbol.score.home/away`, `futbol.distance`, `futbol.hr`, `futbol.prematch.*`, `futbol.sideline.*`, `futbol.shootout.home/away`, `futbol.summary.page.<n>`, `futbol.alwayson`, `futbol.recovering` | Unchanged, on the new views. Not read by the current tests. |
| `futbol.locked` | Moves from the inline lock icon to the lock glyph in the Action_Bar. Not read by the current tests. |

## Validation and edge cases

The only inputs are the presenter models and `Strings`. There is no user or network input.

- **Nil values**: presenters already give `Format.noValue` ("--") for missing metrics. Optional fields (`stoppageText`, `countDownText`, Break stats, `matchScoreText`) are drawn only when non-nil; their space closes up.
- **Long texts**: every text has `lineLimit` (1, or 2 for toasts and menu rows) and `minimumScaleFactor` (0.7 for headers and the Action_Bar, 0.6 for the hero); beyond that it truncates at the tail. A truncated text at the default size on 42 mm fails the checklist.
- **Score splitting**: only FULL TIME pills read two numbers from `scoreText`, and only when it matches `^\d+-\d+$`; otherwise it is drawn as one text.
- **Many Kicks**: the model caps the visible marks and gives `hiddenText`; the row also has `lineLimit(1)` and `minimumScaleFactor(0.6)`.
- **Page index out of range**: `SummaryScreen` keeps today's clamp; `PageIndicator` clamps `current` to `0..<count`.
- **Missing screen model** for a state (not reachable, `WatchView.build` always sets it): the scaffold shows an empty Content_Area with the screen identifier, so the input layer and Action_Bar still work. No log.
- **Unknown Strings id**: `Strings.text` returns the id itself. `UIStringsTests` asserts that every id the UI looks up directly (`SumDist`, `SumPlay`, `AvgLabel`, `Sideline`, `Discard`, `EndMatch`, `EndShootout`) is in `Strings.ids()`, so a typo fails the test rather than showing an id.

## Error handling

The views have no operation that can fail at run time beyond the cases above; they log nothing. Failures are in tests:

| Operation | Failure | Kind | Result |
|---|---|---|---|
| `ImageRenderer` of a catalogue state | `cgImage` nil or zero-sized | Test failure | `XCTFail("catalogue <name>: no image")`, the other states still render |
| Fit test | chosen variant taller than the Content_Area | Test failure | Message with screen, size, text size and both heights |
| Contrast test | a pair under its threshold | Test failure (Linux and Mac) | Message with both RGB values and the ratio |
| `UIStringsTests` | id missing | Test failure | Message with the id |
| `ImageRenderer` cannot draw a view type on watchOS (for example `List`) | Blank region in the PNG | Known limit | Menus are reviewed from the XCUITest screenshots instead (see Screen_Catalogue) |

## Invariants and owners

- **Tap regions equal the Core's quadrants.** Owned by `RootView.inputLayer` (one `MatchInput` on the Content_Area) and `InputPolicy`. Screens only draw; they add no gestures or buttons in the Content_Area. Checked by the unchanged UI tests (they tap normalised points and check the resulting state).
- **Lock applies to every tap.** Owned by `InputPolicy` and `ActionBar` as today; unchanged because no new tap target exists.
- **Texts come from the Strings_Table.** Owned by the presenters and `Strings`; the UI uses only presenter fields and `Strings.text` with ids from list (a). Checked by `UIStringsTests` and review.
- **Contrast.** Owned by `Theme` helpers and the colour table above; checked by `ThemeTests`.
- **Fit.** Owned by each screen's `ViewThatFits` variants; checked by the fit test in the Screen_Catalogue.
- **Primary_Action through Double Tap.** Owned by the hidden button in `RootView`; unchanged, and no vertical `TabView`, `ScrollView` or `List` is added to a match screen.

## Testing

### Unit tests on the Build_Host

`ThemeTests` (FutbolCore, `core-test-docker`): `contrastRatio` against known values (black/white 21, `0x777777` on white about 4.48), `textOn` for every role (BG on ACCENT, STOPPAGE, HOME, AWAY; TEXT on BAD and BG), and one assertion per row of the colour table.

### Screen_Catalogue (watch simulator, inside `watch-test`)

`ScreenCatalogueTests` (`@MainActor`) builds fixture models with the public initialisers of the presenter models (`CatalogueFixtures`, fixed values such as "17:03", "3.42 mi", "152", no `MatchController`), wraps each screen in `MatchScaffold` inside a black frame of the screen size with a simulated top inset and a placeholder system time ("10:09", catalogue only), renders it with `ImageRenderer` at scale 2 (`cgImage`), and attaches it as PNG data (`CGImageDestination` from ImageIO, `XCTAttachment(data:uniformTypeIdentifier: "public.png")`, lifetime `.keepAlways`, name `cat-<state>-<size>-<type>`). `xc_test` already exports attachments of `watch-unit`, so the PNGs arrive as `watch-unit-<n>.png` with names in `watch-unit-att-<n>.json`. No script or Mailbox change.

States at 42 mm, default text size: PreMatch (GPS OK and HR, GPS weak with unsynced, both "--", recovering); Data Page 0 (playing, count-down, stoppage with prompt due, locked, no GPS, score off); Data Page 1 (playing, no GPS); Sideline (with and without stoppage); HALF TIME, ET half time, FULL TIME (with and without score); Shootout (start, marks with hidden Kicks, decided); Summary (page 0 scoreboard, page 0 score line, a Period page); every event overlay kind; toast ok, info and error; Always On (playing, Sideline, Break). Fit set (Data Page 0 playing and stoppage, Data Page 1, Sideline, HALF TIME, FULL TIME, Shootout, Summary page 0) also at 40 mm, 46 mm and 49 mm default, and at 42 mm and 40 mm `xxxLarge` and `accessibility3` (at `accessibility3` the last variant has the Hero, Hero small and Score cap of "Fitting rule"). Sizes and top insets: 40 mm 162 × 197 (42), 42 mm 187 × 223 (48), 46 mm 208 × 248 (53), 49 mm 205 × 251 (54). Only 42 mm is measured (Series 12 simulator, watch-ui-test 20261213-215021-69ff5259); the other insets are the 42 mm inset scaled by screen height, so the catalogue checks fit, not exact pixels. The fit test prints every measured height as a `fit-height` line.

**Fit test.** For each screen in the fit set, size and text size: render each variant on its own with the proposed size (Content_Area width, unlimited height) and read its height; assert variant A fits at 42 mm default, and that at least one variant fits in every other case.

The menus, Save menu and confirmation are `List` and system dialogs, which `ImageRenderer` may not draw on watchOS. They are reviewed from the XCUITest screenshots (`watch-ui-<n>.png`).

**Fallback if `ImageRenderer` produces blank images on watchOS** (checked first in task 2.4): a debug-only launch argument `-futbolCatalogue` makes the app show one catalogue state per launch argument value, and a new `CatalogueUITests` class in `FutbolWatchUITests` launches each and takes `XCUIScreen` screenshots at 42 mm only. The fit test then runs in the same UI test by reading the frame of the Content_Area and its children. This fallback is used only if the spike fails.

### UI tests (watch simulator, `watch-ui-test`)

The existing suites run unchanged. They already take the screenshots used by the checklist: PreMatch, Data Page 0, half prompt, Match Menu, Sideline, Summary, Save menu, discard confirmation, HALF TIME, FULL TIME, Full-Time Decision, Shootout, Summary with pens, Saved toast.

### Test changes

One existing test file changes: `FutbolWatchUITests/WatchUI.swift`, in `WatchUI.confirm()` only. watchOS drops the identifier `futbol.confirm.yes` on `confirmationDialog` buttons (seen in the Mac hierarchy dumps of watch-ui-test 20261213-204100-81631899), so the helper looks for `futbol.confirm.yes` first and then falls back to the unidentified button labelled "Discard", "End …" or "✓" (predicate `identifier == '' AND (label == 'Discard' OR label BEGINSWITH 'End ' OR label == '✓')`), which leaves out the identified rows and the Action_Bar still in the hierarchy behind the dialog. New files only otherwise: `FutbolWatchTests/UI/*` and the new cases in `ThemeTests.swift`.

### Screenshot checklist

Applied to every catalogue PNG and `watch-ui-<n>.png`; results go to `.agents/tasks/watch-ui-redesign/acceptance.md` (one line per image, pass or the failing item). The Wear additions to this checklist are in "Wear OS", "Testing".

1. Nothing is drawn under the Action_Bar, under the system time, or outside the display corners (header and Action_Bar ends included).
2. No clipped or tail-truncated text at the default size on 42 mm.
3. The hero element of the screen is the largest text.
4. Every value has a label, unit or icon.
5. Tap regions are visible on Data Page 0 (pills), Sideline (panels and region) and Shootout (quadrants).
6. No state shown by colour alone.
7. Only colour pairs from the colour table.
8. No debug text visible.
9. Always On images: rows at the same positions (±2 pt) as the awake Data Page 0.
10. Screen matches its mock-up in structure (not pixels), or the difference is noted with a reason.

The display mask is not in simulator screenshots, so item 1 for the corners is checked once by the user in the Simulator window on 42 mm at the final checkpoint.

## Wear OS

This section designs the Wear_App redesign (Q1 = B). The per-screen content decisions of the sections above apply unchanged: which values each screen shows, their labels and icons by role, the drop order of the variants, the overlay kinds, the colour roles, the contrast table and the "state never by colour alone" rule. This section states only what differs on Wear OS and how it is built in Compose. Where it is silent, the Apple section above holds, with points read as dp and text sizes as sp.

### Technology stack (locked once approved)

Kotlin and Compose for Wear OS as today: Wear Compose Material 3 and Foundation 1.7.2, the Compose BOM 2026.11.01 and `androidx.wear:wear` 1.4.0 from `android/gradle/libs.versions.toml`. Icons are Android vector drawables in `android/wear/src/main/res/drawable/`, drawn with the Wear Material 3 `Icon(painterResource(...))`. Tests: JUnit 4 with Robolectric 4.18.1, Compose UI test and Roborazzi 1.79.0 in `android/wear/src/test` (`scripts/android.sh jvm-test` and `shots`), JUnit 5 in `android/core/src/test` (`scripts/android.sh core-test`), Android lint (`scripts/android.sh lint`), and the instrumented tests through the Mailbox word `android-emu-test`. No new library, no version change, no new Gradle plugin, no script change.

**Icons.** Two options were viable: the `androidx.compose.material:material-icons-extended` artifact, or vector drawables copied from Material Symbols. The artifact would be a new dependency (its development stopped at 1.7.x, so it would need a pinned version outside the BOM) and adds several thousand classes to the debug APK and the Robolectric class path. About 25 icons are needed, so they are copied as vector drawables instead. Source: Google Material Symbols, Rounded, weight 400, fill 1 (filled) unless named outline, from `https://github.com/google/material-design-icons` (Apache License 2.0), `symbols/web/<name>/materialsymbolsrounded/<name>[_fill1]_24px.svg`. Each SVG has one path in a `0 -960 960 960` view box; it becomes `<vector android:width="24dp" android:height="24dp" android:viewportWidth="960" android:viewportHeight="960">` with `<group android:translateY="960">` around one `<path android:fillColor="#FFFFFFFF" android:pathData="..."/>`. The first line of each file is a comment with the symbol name and the licence. Files are named `ic_<symbol>.xml`. Tint comes from the `Icon` call. The Material Symbol `sports` is a whistle, so no custom whistle shape is needed on Wear.

| Role (Apple SF Symbol) | Material Symbol | File |
|---|---|---|
| Ball, penalties, GOAL (`soccerball`) | `sports_soccer` | `ic_sports_soccer.xml` |
| Whistle, End half (`WhistleShape`) | `sports` | `ic_sports.xml` |
| End match, end shootout, Summary (`flag.checkered`) | `sports_score` | `ic_sports_score.xml` |
| Decided (`trophy.fill`) | `emoji_events` | `ic_emoji_events.xml` |
| Distance (`flag.fill`) | `distance` | `ic_distance.xml` |
| GPS OK / weak / none (`location.fill`, `location`, `location.slash`) | `location_on`, `location_searching`, `location_off` | `ic_location_on.xml`, `ic_location_searching.xml`, `ic_location_off.xml` |
| HR / no HR (`heart.fill`, `heart.slash`) | `favorite`, `heart_broken` | `ic_favorite.xml`, `ic_heart_broken.xml` |
| Lock (`lock.fill`) | `lock` | `ic_lock.xml` |
| Resume, Playing Time (`play.fill`) | `play_arrow` | `ic_play_arrow.xml` |
| Stop (`stop.fill`) | `stop` | `ic_stop.xml` |
| Pause, Sideline (`pause.fill`) | `pause` | `ic_pause.xml` |
| Undo (`arrow.uturn.backward`) | `undo` | `ic_undo.xml` |
| Settings (`gearshape.fill`) | `settings` | `ic_settings.xml` |
| Extra time (`timer`) | `timer` | `ic_timer.xml` |
| Save (`square.and.arrow.down`) | `download` | `ic_download.xml` |
| Discard (`trash`) | `delete` | `ic_delete.xml` |
| Scored, confirm (`checkmark`) | `check` | `ic_check.xml` |
| Missed, dismiss (`xmark`) | `close` | `ic_close.xml` |
| Unsynced (`arrow.triangle.2.circlepath`) | `sync` | `ic_sync.xml` |
| Speed, max speed (`chevron.right`, `chevron.right.2`) | `chevron_right`, `keyboard_double_arrow_right` | `ic_chevron_right.xml`, `ic_keyboard_double_arrow_right.xml` |
| Calories (`flame.fill`) | `local_fire_department` | `ic_local_fire_department.xml` |

### Files (Wear OS)

| File | Change |
|---|---|
| `android/core/src/main/kotlin/futbol/core/Theme.kt` | Pure helpers `relativeLuminance`, `contrastRatio`, `textOn`, constant `BAD_TEXT = 0xFF453A`, mirroring the Swift helpers of "Colour". `onColor` and `luma` unchanged. |
| `android/core/src/test/kotlin/futbol/core/ThemeContrastTest.kt` (new) | JUnit 5: known values, `textOn` per role, one assertion per row of the "Colour" table |
| `android/wear/src/main/kotlin/futbol/wear/ui/WearTheme.kt` | `WearColors.badText`, `surface` (`0x1F1F1F`), `locked` (`0x333333`), `textOn(role)`; `FutbolWearTheme` (Wear Material 3 `ColorScheme`); `WearType` (text styles); `cappedSp` |
| `android/wear/src/main/kotlin/futbol/wear/ui/Scaffold.kt` (new) | `WearMatchScaffold`, `ContentBox` and `LocalContentBox`, `HeaderTime`, `LocalTimeSource`, `PageIndicator`, `WearMetrics`, `FitFirst`, `LocalFitReport` |
| `android/wear/src/main/kotlin/futbol/wear/ui/Glyphs.kt` (new) | `WearIcon` (role to drawable), `ZoneBar`, `KickMark`, `ScorePill`, `StatTile`, `ProgressBarRow` |
| `android/wear/src/main/res/drawable/ic_*.xml` (new) | The vector drawables of the icon table |
| `ActionBar.kt` | State table of "Action_Bar (Wear OS)", lock icon, ambient outline; geometry unchanged |
| `WearRoot.kt` | `FutbolWearTheme` around the root; `WearMatchScaffold` around the state screens inside the `content` box; `HeaderTime` in the root `Box` of `MatchUi` (see "Layout (Wear OS)"); passes the ambient Action_Bar label; confirmation labels |
| `DataPageScreen.kt`, `PreMatchScreen.kt`, `SidelineScreen.kt`, `BreakScreen.kt`, `ShootoutScreen.kt`, `SummaryScreen.kt` | New layouts with `FitFirst` variants; `ProgressRing` stays in `DataPageScreen.kt` |
| `Menus.kt` | `MenuScreen` as a `ScalingLazyColumn` with a `ListHeader` title, icon rows, destructive rows, Save row |
| `Overlays.kt` | Full-screen event overlays, opaque toasts, `ConfirmDialog` with labelled confirm button |
| `AmbientScreen.kt` | `AmbientModel.homeScoreText` and `awayScoreText` (new fields); `AmbientScreen` on the Data Page 0 layout |
| `SettingsScreen.kt`, `NumberPicker.kt` | Row colours from the app scheme; current value sublabel in ACCENT; current value in the picker filled |
| `ScreenPresenter.kt` | One new `WearView` field `endHalfActionText` |
| `android/wear/src/test/kotlin/futbol/wear/shots/ScreenshotTest.kt`, `PresenterFixtures.kt` | Theme and fixed time in the harness; new states (see "Testing (Wear OS)") |
| `android/wear/src/test/kotlin/futbol/wear/ui/FitTest.kt`, `AmbientLayoutTest.kt`, `WearContrastTest.kt`, `UiStringsTest.kt` (new) | Fit, ambient positions, Wear-only colour pairs, Strings ids |
| `android/wear/src/test/screenshots/round/*.png`, `square/*.png` | Re-recorded on purpose |

No presenter, Behaviour_Vector, input rule (`Input.kt` is unchanged), service, script, Mailbox word, Gradle file or `shared/` file changes.

### Layout (Wear OS)

**Decision.** Two options were viable. Wear Material 3 offers `AppScaffold`, `ScreenScaffold` and `EdgeButton`, which bring the time text, scroll indicators and a bottom button that hugs the bezel. `EdgeButton` sizes, however, would change the Action_Bar height share that the main spec fixes ("Input on Wear OS": bottom 20 %), its behaviour on square screens is not proven in this project, and `ScreenScaffold` expects a scrollable list for its indicator, which the match screens do not have. The existing `ActionBar` already draws the bezel-following bottom segment. So the Wear_App keeps its own frame, `WearMatchScaffold`, and uses only the Wear Material 3 `TimeText` for the header.

`WearMatchScaffold(content)` is placed inside the existing `content` box in `MatchUi`, which stays as it is: `Modifier.fillMaxWidth().weight(1f).testTag("content").matchInput(...)` above `ActionBar`. The input layer, its size and the `InputPolicy` regions therefore do not change. The header is drawn outside that box, from the full-screen root `Box`, so that its arc is concentric with the screen. The three parts:

1. **Header.** `HeaderTime(title, titleColor, ringInset)` is drawn in the root `Box` of `MatchUi` (`WearRoot.kt`), as a sibling after the `Column` that holds the `content` box and `ActionBar`, in the same way `ProgressRing` is drawn before it, and before the `overlay` and event-overlay branches, so menus, Settings, the confirmation and event overlays (all opaque and full screen) cover it. It is drawn only when the state screen is shown and the state is not SAVE_MENU (the Save menu is a list, design "Menus, Save menu and Settings (Wear OS)"). `MatchUi` takes the title and colour per state from the table in "Screens (Wear OS)". `AmbientScreen` draws it the same way in its own full-screen root `Box`. The header has no pointer input and no semantics role, so taps on it reach the `content` box below it as today.
   - **Round screens** (`LocalConfiguration.current.isScreenRound`): the Wear Material 3 `TimeText(modifier, curvedModifier, maxSweepAngle, backgroundColor, timeSource, contentPadding) { time -> ... }` of 1.7.2. Because it fills the root `Box`, `CurvedLayout` takes the radius `min(width, height) / 2` about the screen centre, so the arc follows the bezel and the ring. The content lambda draws, when a title is given, `timeTextCurvedText(title, CurvedTextStyle(WearType.label.copy(color = titleColor)))`, then `timeTextSeparator()`, then `timeTextCurvedText(time)`. `ringInset` (12 dp on round Data Page 0, else 0) is added to the top of `contentPadding` so the curved text sits inside the progress ring. `maxSweepAngle` is `WearMetrics.headerSweep`, which starts at the 1.7.2 default; if checklist item 14 (the longest title, ET half time, beside the time) fails, it is raised in that one constant, up to 120°.
   - **Square screens**: no `TimeText` (it is always curved in 1.7.2). One straight `BasicText` row at the top centre, height `WearMetrics.headerHeight`: the title in `WearType.label` and `titleColor`, then " · ", then the time, with `TextAutoSize.StepBased` down to 0.7 × and one line. The time is `(LocalTimeSource.current ?: TimeTextDefaults.rememberTimeSource(TimeTextDefaults.timeFormat())).currentTime()`. Without a title the row shows only the time.
   - The time comes from `LocalTimeSource`, a `staticCompositionLocalOf<TimeSource?>` that is null in production (the round `TimeText` then uses its default system source) and set to a fixed "10:09" source by the screenshot tests, on both shapes.
2. **Body.** The rest of the content box, below a header reserve of `WearMetrics.headerHeight` (24 dp on 227 dp screens, 20 dp on 192 dp screens). Horizontal padding is `WearMetrics.sidePadding`: 11 % of the screen width on round screens (so rows stay inside the circle above and below the centre), 8 dp on square screens; plus 6 dp at the trailing edge on paged screens for the page indicator. The scaffold measures the `content` box with `BoxWithConstraints` and provides `LocalContentBox` (a `compositionLocalOf<ContentBox>`) to the body: `ContentBox(widthPx: Int, heightPx: Int, bodyTopPx: Int, bodyStartPx: Int, bodyHeightPx: Int)`, with helpers `splitXInBody = widthPx / 2 - bodyStartPx` and `splitYInBody = heightPx / 2 - bodyTopPx` (integer division, as `InputPolicy`).
3. **Action_Bar.** Unchanged geometry: `ActionBar` below the content box, bottom 20 % of the screen, clipped to the circle on round screens.

**Region lines.** Every drawn region boundary is placed in `content`-box coordinates, not body coordinates, because `MatchUi.tap` passes the `content` box size to `InputPolicy.onTap` and the header lies over the top of that box. The horizontal split is at `heightPx / 2` and the vertical split at `widthPx / 2` of the `content` box, exactly as `InputPolicy.onTap` computes them (integer `h / 2`, `w / 2`): 91 dp on the 182 dp large round box and 77 dp on the 154 dp small round and square boxes. Screens read these lines from `LocalContentBox` (`splitXInBody`, `splitYInBody`) and place region frames with explicit offsets and sizes in pixels. The Sideline top panels run from the top of the body (the bottom of the header reserve) to the horizontal split, the bottom region from the split to the bottom of the body; the Resume and Stop panels meet at the vertical split. The Shootout dividers sit on both splits. The Data Page 0 goal-half pill centres are at 30 % and 70 % of the `content` width. The trailing page-indicator padding moves none of these lines. Region frames have exact sizes from `ContentBox`; `FitFirst` applies to the content inside each region (see "Fitting rule (Wear OS)").

Resulting body sizes (width × height, before variants): large round 227 dp: Content_Area 227 × 182, body about 177 × 158; small round 192 dp: 192 × 154, body about 150 × 134; square 192 dp: 192 × 154, body 176 × 134. On round screens the usable width shrinks towards the top and bottom of the body; each screen layout puts its widest row near the vertical centre, and the checklist item 1 catches any row that touches the circle.

The `TimeText` API names (`TimeText` with the parameters above, `TimeSource.currentTime()`, `TimeTextDefaults.rememberTimeSource`, `TimeTextDefaults.timeFormat`, `timeTextCurvedText`, `timeTextSeparator`) were checked against the Wear Compose Material 3 1.7.2 class files in the design review. Task 7.2 renders the header on both shapes before the screens are built.

### Type scale (Wear OS)

Styles in `WearType`, built on the Wear Material 3 default font family, all sizes in `sp` so they follow the font scale. Digits that change every second use `fontFeatureSettings = "tnum"`.

| Role | Style | Used for |
|---|---|---|
| Hero | 50 sp, SemiBold, `tnum`, one line, auto-size down to 30 sp | Match Clock on Data Page 0, Shootout scores |
| Hero small | 38 sp (Sideline clock 32 sp, FULL TIME pills 28 sp), same rules | Break duration, Sideline clock, FULL TIME pills |
| Score | 24 sp, Bold, `tnum` | Score pills |
| Value | 18 sp, SemiBold, `tnum` | Metrics, Data Page 1 values, tile values (16 sp in tiles) |
| Body | 15 sp; Action_Bar label 16 sp SemiBold | Menu rows, toasts, Sideline labels |
| Label | 13 sp, MUTED | Units, tile labels, "left", "n not synced", header title |

One-line texts that must not wrap (Hero, Hero small, the Action_Bar label and the straight header row on square screens) use Compose Foundation `BasicText` with `autoSize = TextAutoSize.StepBased(minFontSize, maxFontSize)`, the Compose equivalent of `minimumScaleFactor`: minimum 0.6 × for Hero roles, 0.7 × for the Action_Bar label and the square header row. On round screens the header title is a curved `timeTextCurvedText` segment, to which `TextAutoSize` does not apply: it uses `CurvedTextStyle` built from `WearType.label` and is limited by `TimeText`'s `maxSweepAngle` (`WearMetrics.headerSweep`, "Layout (Wear OS)"); checklist item 14 checks that the longest title fits. Other texts use the Wear Material 3 `Text` with `maxLines` (1, or 2 for toasts and menu rows) and `TextOverflow.Ellipsis`. Nothing is under 12 sp at font scale 1.0. No `fontSize` literal appears outside `WearType`.

`cappedSp(base: TextUnit, cap: Float = 1f)`: returns `base` scaled so that its rendered size is at most `base` at font scale `cap` (`base * min(fontScale, cap) / fontScale`, with `fontScale` from `LocalDensity`). The last variant of each match screen uses it for Hero, Hero small and Score; earlier variants and all other roles scale fully (Requirement 7.2).

### Colour (Wear OS)

`android/core/.../Theme.kt` gets the same pure helpers as the Swift `Theme` of "Colour": `relativeLuminance(rgb: Int): Double`, `contrastRatio(a: Int, b: Int): Double` (WCAG 2), `textOn(bg: Role): Role` (BG or TEXT, whichever has the higher contrast ratio) and `const val BAD_TEXT = 0xFF453A`. They are UI helpers, not presenter outputs, so no Behaviour_Vector covers them; `ThemeContrastTest` asserts the same table values as the Swift `ThemeTests` (same rows, same thresholds), which keeps the two Cores in step. The Wear UI uses `textOn` everywhere it used `Color.White` or `WearColors.bg` on a fill.

Wear-only colours in `WearColors`: `surface = 0x1F1F1F` (menu, Settings and dismiss rows), `locked = 0x333333` (locked or disabled Action_Bar, as on Apple), `badText`. Pairs added by Wear (computed with the WCAG formula; `WearContrastTest` in `:wear` asserts each one with the Core helpers):

| Foreground on background | Ratio | Use |
|---|---|---|
| TEXT on `surface` | 16.5 | Menu and Settings labels |
| MUTED on `surface` | 7.1 | Sublabels |
| ACCENT on `surface` | 5.4 | Current value sublabel, on toggles, icons |
| badText on `surface` | 4.8 | Destructive row label and icon |
| MUTED on `locked` | 5.4 | Locked Action_Bar |
| TEXT on ACCENT 25 % over BG | 15.6 | Sideline Resume panel |
| TEXT on BAD 35 % over BG | 17.7 | Sideline Stop panel |
| BG on badText | 6.2 | Not used for text (destructive rows are tonal); listed so `textOn` is tested |

The Wear Material 3 `ColorScheme` in `FutbolWearTheme`: `primary` and `primaryContainer` ACCENT, `onPrimary` and `onPrimaryContainer` BG; `surfaceContainerLow` and `surfaceContainer` `surface`, `surfaceContainerHigh` `locked`; `onSurface` TEXT, `onSurfaceVariant` MUTED; `outline` MUTED, `outlineVariant` DIM; `error` badText, `onError` BG, `errorContainer` BAD, `onErrorContainer` TEXT; `background` BG, `onBackground` TEXT. Any other role keeps the default dark scheme value and is not used by the app. `FutbolWearTheme` wraps the whole `WearRoot` (awake and ambient), so the Settings list and pickers lose the default lavender.

### Fitting rule (Wear OS)

Compose has no `ViewThatFits`, so `FitFirst(tag: String, vararg variants: @Composable () -> Unit)` is built on `SubcomposeLayout`. It works in two steps in the same measure pass:

1. **Choose.** It subcomposes the variants in order under the slot ids `("measure", i)`, each wrapped in `Box(Modifier.clearAndSetSemantics {})`, measures each with the incoming width and unbounded height, and stops at the first whose height is at most the incoming maximum height; later variants are not composed. If none fits, the last one is chosen and the report says `-1`. The measuring copies are never placed, and because their semantics are cleared, no test tag inside a variant can match an unplaced node.
2. **Place.** It subcomposes the chosen variant once more under the slot id `"placed"` without the semantics wrapper, measures it with the incoming width and unbounded height, and places it at that measured height, centred vertically and horizontally in the incoming bounds (clipped to the bounds when it is the over-tall last variant). Only this copy carries semantics and test tags.

Because a placeable measured with unbounded height cannot be re-measured in the same pass and has no space to fill, variants do not use `weight` or `fillMaxHeight` for vertical spacing; they use `Arrangement.spacedBy` and `heightIn(min = ...)`. Row heights given in this design are minimums.

On every layout `FitFirst` reports `(tag, chosenIndex, heights)` to `LocalFitReport`, a `staticCompositionLocalOf<((String, Int, List<Int>) -> Unit)?>` that is null in production and set by `FitTest`. In the normal case variant A fits, so it is composed twice (measure and placed) and no other variant is composed. That is the work of one screen body more per model update, inside the existing 1 Hz update, with no new timer (NFR 3).

Each match screen body is `FitFirst("<screen>", variantA, variantB[, variantC])` with the variants and drop order of the Apple screen. On Sideline and Shootout, whose region frames have exact sizes from `ContentBox` ("Region lines"), `FitFirst` applies inside the regions instead: Sideline has one `FitFirst("sideline.top", ...)` over the row of both panels' contents (sized to the top region) and one `FitFirst("sideline.bottom", ...)` in the bottom region; Shootout has one over the top row of quadrants and one over the bottom row. Using one `FitFirst` per row keeps the Home and Away sides on the same variant. Variant A must fit on large round at font scale 1.0; the last variant must fit on every shape at the largest font scale with the `cappedSp` cap.

### Screens (Wear OS)

The content of each screen is that of the Apple section of the same name. Differences:

- **Header titles.** PreMatch: the `title` (app name); Data Pages: Period label; Sideline: Sideline title; Breaks: Break title (STOPPAGE for half-time and ET half-time, TEXT for FULL TIME); Shootout: Shootout title; Summary period pages: the Period title. `MatchUi` passes the title and its colour to `HeaderTime` by state. Summary page 0 has no title segment: its score header is drawn at the top of the body (pills for `Scoreboard`, a Value text for `FullTime` and `ScoreLine`). Symbols in the header (ball, pause, checkered flag) are not drawn on Wear, because the curved time text takes only text.
- **Data Page 0, round.** The bezel ring stays (`ProgressRing`, unchanged: DIM track, ACCENT fill, STOPPAGE in stoppage, from 12 o'clock clockwise, 6 dp at 4 dp from the edge). There is no progress row; the count-down marker ("left", Label) and `stoppageText` (STOPPAGE) sit in one row under the clock. Order: score row (Home pill left of centre, Away pill right of centre, each centred over its goal half at 30 % and 70 % of the `content` width, "Region lines", minimum width 48 dp), clock (Hero), "left" / stoppage row, metrics row (`distance` icon MUTED and distance; `favorite` in the zone colour and HR, `heart_broken` MUTED when "--"; `location_off` instead of `distance` when `noGps`), `ZoneBar` under the HR when a zone is known. Variant B: Hero at 42 sp, no `ZoneBar`. Variant C: no distance, `stoppageText` between the pills, capped Hero.
- **Data Page 0, square.** As the Apple layout: score row, clock, progress row (`ProgressBarRow`: "left", 4 dp capsule track with fill, `stoppageText`), metrics row. No ring (a circle on a square screen wastes the corners, as the research notes for Apple). Same variants.
- **Data Page 1.** Four rows as Apple, icons `play_arrow` (ACCENT), `chevron_right`, `keyboard_double_arrow_right`, `local_fire_department` (STOPPAGE); `location_off` for the speed rows when `noGps`. No time of day (Q4). On round screens the rows are centred as a block, not left aligned, so the first and last rows stay inside the circle.
- **Lock and no-GPS markers.** The `Markers` row is removed. The lock is shown in the Action_Bar only; the tag `locked` moves to its lock icon. `noGps` moves to the `location_off` icon of the metrics row.
- **PreMatch.** As Apple: half text (Hero small 28 sp), status chips (outline capsule 1.5 dp in the status colour, icon by GPS quality, `favorite` or `heart_broken`), the unsynced row with `sync` (tag `unsynced` stays on it), then the recovering indicator. The `loading` text of `WearRoot` is unchanged.
- **Sideline.** As Apple: top-left and top-right panels (rounded rect 14 dp, inset 4 dp, ACCENT 25 % fill with 2 dp ACCENT border and `play_arrow` + `resumeLabel` in TEXT; BAD 35 % with a badText border and `stop` + `stopLabel` in TEXT), bottom half one outlined region with the clock (Hero small 32 sp), `stoppageText` beside it, then `sports` + `endHalfLabel`. The panels and the region meet at the `content`-box splits of "Region lines", not at the middle of the body. On round screens the panels' outer top corners are cut by the circle; the panels start below the header and their labels are placed in the lower-inner part of each panel, so they stay inside the circle. The Playing Time line of today's screen is dropped, as on Apple (the Apple Sideline design has no Playing Time row; it is on Data Page 1 and in the Break stats).
- **Breaks.** As Apple: duration (Hero small 38 sp), 2 × 2 `StatTile` grid with `SumDist`, `SumPlay`, heart + `avgLabel`, `Sideline`; FULL TIME with two pills (`scoreText` matching `^\d+-\d+$`) or one text. The next Period name is no longer drawn in the body: it is the Action_Bar label already (`ActionBarModel`), as on Apple.
- **Shootout.** As Apple: four quadrants with 1 dp DIM dividers on the `content`-box splits of "Region lines", scores in Hero in team colours with team labels, MUTED `check` and `close` hints, `KickMark` rows (`check` ACCENT, `close` badText, 11 dp), `hiddenText`, the match score with `sports_soccer` at the bottom centre. Tag `decided` moves to an `emoji_events` icon in the winner's colour beside the winner's score.
- **Summary.** As Apple: two-column `StatTile` grid on page 0 and the period pages with `playBar` and `distanceBar`, `PageIndicator` instead of nothing (today Wear shows no page count). Tag `summary:<n>` stays on the body.
- **Page indicator.** `PageIndicator(count, current)`: a vertical column of dots at the trailing edge, vertically centred, 7 dp current (TEXT) and 5 dp others (MUTED), 5 dp apart; 4 dp from the edge on square screens and 14 dp on round screens (inside the ring on Data Page 0). Decoration only, drawn when `count > 1`, `current` clamped.

### Menus, Save menu and Settings (Wear OS)

`MenuScreen` becomes a `ScalingLazyColumn` (the Wear convention; rotary scrolling and focus as in `NumberPicker`), tag `menu` on the column. The title (`model.title`) is a `ListHeader` item in Body bold TEXT, so it no longer looks like a row. Each item is a Wear Material 3 `Button` (minimum height 52 dp), full width, `ButtonDefaults.filledTonalButtonColors()` (container `surface`, content TEXT), with the icon of the Apple "Menus and prompts" mapping through `WearIcon` (the Material Symbols of the icon table) as `icon`, `label` and optional `secondaryLabel` (sublabel, MUTED), tag `menu:<Id>`. Destructive items (endMatch, endShootout, discard): tonal container with label and icon in badText. Toggles keep their meaning with a trailing `check` (ACCENT) or nothing, plus the existing sublabel. Disabled items use `enabled = false` (the scheme dims them).

Save menu: the same `MenuScreen` with no title. The Save item uses `ButtonDefaults.buttonColors()` (filled ACCENT, content `textOn(ACCENT)` = BG) and keeps the `download` icon; Discard is destructive; Resume uses `play_arrow`. The Save menu stays where it is today, in the content box, with no Action_Bar. There is no busy state on Wear (`onSaveChosen` is synchronous), so no progress indicator is added.

Settings and value pickers keep their structure and tags. `SettingsScreen` rows and `SwitchButton`s take the app scheme from `FutbolWearTheme`; non-toggle rows use `filledTonalButtonColors()`, and their `secondaryLabel` (the current value) is ACCENT. In `NumberPicker` the item equal to the current value (`model.focus`) uses the filled ACCENT colours and the others the tonal colours.

### Confirmation (Wear OS)

`ConfirmDialog(text, confirmLabel, destructive, onYes, onNo)` stays a full-screen composable in the root `Box` (not a Wear `AlertDialog`: that opens a dialog window, which the Roborazzi `onRoot()` capture and the `BackHandler` order of `MatchUi` do not include). Tag `confirm` on the container. Layout, centred: the question `text` in Body bold TEXT (two lines at most), then a row of two buttons: on the left a 52 dp round dismiss button (`surface`, `close` icon in TEXT, tag `confirmNo`, no content description: there is no Strings id for "Cancel", see "Backlog"), on the right a pill button with `check` and `confirmLabel` (tag `confirmYes`). The confirm button is filled BAD with TEXT (7.7:1) when `destructive`, else filled ACCENT with BG. Labels: `Strings.text("Discard")`, `Strings.text("EndMatch")`, `Strings.text("EndShootout")`, or `WearView.endHalfActionText`. Discard, End match and End shootout are destructive; End half is not. Back still closes the dialog (`BackHandler` of `MatchUi`, unchanged).

`WearView.endHalfActionText` is set by `present()` in PLAYING and PAUSED to `Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), false)`, next to `endHalfConfirmText`; default `""`. `confirmText` in `WearRoot` gets a sibling `confirmLabel(ask, view)` with the same `when`.

### Overlays and toasts (Wear OS)

Event overlays (GOAL flash, end-of-half banners, decided banner): full screen, opaque BG, centred column with a 40 dp icon (`sports_soccer` in the team colour, `sports` in STOPPAGE for HALF TIME and ET half time, `sports` in TEXT for FULL TIME and END OF ET, `emoji_events` in the winning team colour), the text in 22 sp bold in the same colour, and the sub-text in Hero. On round screens the GOAL flash keeps today's 6 dp team-colour ring at the bezel, and the end-of-half banners get the same ring in their colour. Toasts: one opaque capsule centred vertically, 80 % of the screen width (inside the circle at the centre), minimum height 48 dp, fill ACCENT for OK and INFO, BAD for ERROR and the recorder-lost toast, text Body bold in `textOn(fill)` (two lines at most), `check` before the text for OK.

Durations (`overlayDurationMs`), the `shown` queue, back closing the first overlay, and the texts are unchanged. Taps: today the overlay `Box` has no click handler, so taps fall through to the content box; this stays. The tag `overlay` stays on the outer box of each kind.

### Action_Bar (Wear OS)

Geometry, `testTag("actionBar")`, `clickable` and `RoundBarShape` are unchanged. The label is `BasicText` with auto-size (16 sp SemiBold, down to 0.7 ×), kept to the middle 60 % of the width on round screens as today.

| State | Fill | Label |
|---|---|---|
| Default | ACCENT | `textOn(ACCENT)` (BG) |
| Half prompt due (`labelId` in `HalfPrompt`, `FullPrompt`, `EtHalfPrompt`, `EndOfEtPrompt`) | STOPPAGE | `textOn(STOPPAGE)` |
| Locked (`WearView.locked`, passed in as a new `locked` parameter) | `locked` | `lock` icon (tag `locked`) + label, MUTED |
| Not enabled | `locked` | MUTED |
| Ambient | none, 2 dp MUTED outline along the same shape | MUTED |

Locked keeps today's behaviour: the bar is `clickable` (the model's `enabled` is true), and `primary()` runs the Core, which ignores it while locked; the hold unlocks.

### Ambient (Wear OS)

The main spec ambient content stays (Requirement 7.6): `AmbientModel` with Period label, score and minute clock, rebuilt by `MatchService` and redrawn on each ambient update. Changes:

- `AmbientModel` gets `homeScoreText: String?` and `awayScoreText: String?` (`Format.metric(c.homeScore(), 0)` and the away equivalent when score tracking is on, else null). `scoreText` stays for existing callers.
- `AmbientScreen(model, actionLabel)` uses `WearMatchScaffold` and the same Data Page 0 layout functions as the awake screen on the same shape, so the score row, clock row and metrics row are at the same positions. `AmbientScreen` has the same structure as `MatchUi`: a full-screen root `Box` holding a `Column` of a box of the `content` box's size (`weight(1f)`, no input) with `WearMatchScaffold` inside, and the ambient `ActionBar`; `HeaderTime` with `periodLabel` in MUTED is drawn from the root `Box` after the `Column`. Score row: outline pills (2 dp stroke, digits in TEXT, Home left and Away right as awake). Clock: `clockText` in Hero, TEXT. The "left" / stoppage row (round) or progress row (square) and the metrics row keep their space but draw nothing; the ring is not drawn. Action_Bar: the ambient state of the table above with `actionLabel` (`WearRoot` passes `view?.actionBar?.label`).
- Only TEXT and MUTED, no fills (low-bit and burn-in safe, as today). The model is null on PreMatch: the screen is then black, as today.

`AmbientLayoutTest` composes `data0_playing` and its ambient screen on each shape and asserts that the bounds of the score row and the clock (by test tags `score` and `clock`, new `score` tag on the score row in both) differ by at most 2 dp.

### Test tags (Wear OS)

| Tag | Status |
|---|---|
| `content`, `actionBar`, `page:0`, `page:1`, `screen:PRE_MATCH`, `screen:PAUSED`, `screen:BREAK`, `screen:SHOOTOUT`, `summary:<n>`, `menu`, `menu:<Id>`, `confirm`, `confirmYes`, `confirmNo`, `overlay`, `loading`, `settings:list`, `settings:notSaved`, `setting:<Id>`, `settings:picker`, `choice:<v>` | Unchanged name and role. `content` keeps covering the whole area above the Action_Bar. The screen tags stay on the body of each screen. |
| `ring`, `clock`, `unsynced`, `decided`, `locked`, `noGps` | Unchanged name; `decided`, `locked` and `noGps` move to the icons named above. Not read by the current tests. |
| `score` | New, on the Data Page 0 score row (awake and ambient), for `AmbientLayoutTest`. |

### Validation and edge cases (Wear OS)

As the Apple list ("Validation and edge cases"), with these Wear points:

- **Round clipping.** Rows wider than the chord at their height are clipped by the display. Each layout keeps wide rows near the vertical centre; the checklist checks every round image.
- **Font scale above the assumed maximum.** `FitFirst` places the last variant clipped; no crash, no log. The fit test covers 1.0 and 1.24.
- **Missing icon resource.** A typo in a drawable name fails compilation (`R.drawable`), so it cannot reach run time.
- **AmbientModel score fields null** (score off): the score row is empty, its space kept.
- **`endHalfActionText` empty** (a state other than PLAYING or PAUSED, not reachable for END_HALF): the button shows only the `check` icon.

### Error handling (Wear OS)

The composables have no operation that can fail at run time beyond the cases above; they log nothing. Failures are in tests and builds:

| Operation | Failure | Kind | Result |
|---|---|---|---|
| `scripts/android.sh shots` (compare) | an image differs from its baseline | Expected while the redesign is in progress; a failure after task 7.9 | Gradle fails; diff images in `android/wear/build/outputs/roborazzi/`; the summary names the count |
| `FitTest` | a screen reports `-1`, or variant A is not chosen on large round at 1.0 | Test failure | Message with screen tag, shape, font scale and the variant heights |
| `ThemeContrastTest`, `WearContrastTest` | a pair under its threshold | Test failure | Message with both RGB values and the ratio |
| `AmbientLayoutTest` | a row moved by more than 2 dp | Test failure | Message with tag, shape and both bounds |
| `UiStringsTest` | an id missing from `Strings.ids()` | Test failure | Message with the id |
| `scripts/android.sh lint` | lint error (for example a malformed vector drawable) | Build failure | Lint report path in the summary |

### Invariants and owners (Wear OS)

- **Tap regions equal the Core's quadrants.** Owned by `matchInput` on the `content` box and `InputPolicy`, both unchanged. Screens and the header only draw. Checked by the unchanged `WearRootTest`, `InputDetectorTest` and `BackHandlerTest`.
- **Drawn region lines equal the tap splits.** Owned by `WearMatchScaffold`, which computes `ContentBox` from the `content` box with the same integer halves as `InputPolicy.onTap`; screens place region frames only from `ContentBox` ("Region lines"). Checked by checklist item 13 on the Sideline and Shootout images. The tests cannot catch a drawn line that is off, because they tap normalised points of the `content` box.
- **Lock applies to every tap.** Owned by `InputPolicy` and `MatchUi` as today.
- **Texts come from the Strings_Table.** Owned by the presenters and `Strings`; checked by `UiStringsTest` (`SumDist`, `SumPlay`, `AvgLabel`, `Sideline`, `Discard`, `EndMatch`, `EndShootout`) and review.
- **Contrast.** Owned by the Core helpers and the two tables; checked by `ThemeContrastTest` and `WearContrastTest`.
- **Fit.** Owned by each screen's `FitFirst`; checked by `FitTest`.
- **Two Cores in step.** The Kotlin and Swift helpers must give the same answers. Owned by the shared table in "Colour"; both test files assert every row, so a change to one table without the other is visible in review.

### Testing (Wear OS)

**Unit tests (Build_Host).** `ThemeContrastTest` (`core-test`): `contrastRatio` known values (black/white 21, `0x777777` on white about 4.48), `textOn` for every role, one assertion per row of the "Colour" table. In `:wear` (`jvm-test`): `WearContrastTest` (the Wear table), `UiStringsTest`, `FitTest`, `AmbientLayoutTest`.

**`FitTest`.** Robolectric with the qualifiers of the three shapes: large round (as `RoundScreenshotTest`), small round (`w192dp-h192dp-...-round-watch-xhdpi`) and square (as `SquareScreenshotTest`). For each shape and font scale 1.0 and 1.24 (set by wrapping the content in `CompositionLocalProvider(LocalDensity provides Density(density, fontScale))`), it composes every fit-set fixture (Data Page 0 playing and stoppage, Data Page 1, Sideline, HALF TIME, FULL TIME, Shootout, Summary page 0) inside the production frame (`WearRoot` for state screens) with `LocalFitReport` set, and asserts that no report is `-1` and that variant A is chosen on large round at 1.0.

**Roborazzi.** `ScreenshotTest` keeps its structure and file names. Harness changes: `shot` wraps the content in `FutbolWearTheme` and `CompositionLocalProvider(LocalTimeSource provides FixedTime("10:09"))`; `framed` uses `WearMatchScaffold` like `MatchUi`. New images: `break_etHalfTime` (a new `Fixtures.etHalfTime()` with knockout on, driven to the ET half-time Break), `shootout_hidden` (more than `ShootoutModel.SHOWN` Kicks per side), `ambient_sideline` and `ambient_break` (ambient fixtures in PAUSED and HALFTIME), `data0_promptDue` if `data0_stoppage` does not already show the STOPPAGE Action_Bar (task 7.8 checks). Each shape has 56 baselines today (112 in total, `shared/parity.md` F27), so that is 60 or 61 images per shape. Baselines are re-recorded on purpose: during tasks 7.4 to 7.8 `shots record` is run to see the new images; at Checkpoint W-B (task 7.9), after the checklist review, `shots record` is run once more and `shots` must then pass. Until then `shots` failing on the old baselines is expected and is not a defect.

**Instrumented tests (Mac).** `android-emu-test` (selection `main`) runs the existing in-process classes and host-driven phases unchanged. They do not read UI tags, so they check that the redesign breaks no flow on Wear OS 7.

**Test changes.** `ScreenshotTest.kt` and `PresenterFixtures.kt` as above. No other existing test file changes. If `ScalingLazyColumn` in `MenuScreen` changes what `BackHandlerTest` or `WearRootTest` can find (they find `menu` and `menu:SAVE`, the first row), the fix goes in `MenuScreen` (the tags), not in the tests.

**Checklist additions (Wear OS).** The "Screenshot checklist" applies to every round and square baseline, with: item 1 reads "nothing outside the circle on round images, nothing under the Action_Bar or the time text"; item 9 is checked by `AmbientLayoutTest` and by eye on the ambient images; item 10 compares structure with the Apple mock-up of the same screen. More items: 11. Settings, menus and pickers use the app scheme (no lavender); 12. On round Data Page 0 the time text sits inside the ring, follows it and does not touch it; 13. The Sideline and Shootout split lines are at the middle of the `content` box (91 dp of 182 dp on large round, 77 dp of 154 dp on small round and square), not at the middle of the body; 14. The longest header title (ET half time) fits beside the time with no truncation, curved on round and straight on square.

### Risks (Wear OS)

- **`TimeText` inside the ring.** `TimeText` is drawn from the full-screen root `Box`, so its arc is concentric with the ring and `contentPadding` moves it inward. If it still cannot be padded inside the ring on 1.7.2, the ring's top 40° is left as a gap behind the time text (track and fill skip it). Task 7.2 decides from a Roborazzi image.
- **Largest font scale.** 1.24 is assumed. If the Wear OS 7 emulator offers a larger step (checked once by the user during the final inspection, Settings > Display > Font size), `FitTest` gets that value and the variants absorb it; the `cappedSp` cap keeps the Hero roles at their 1.0 size.
- **Robolectric rendering.** Vector drawables and `BasicText` auto-size are not yet used in this project's screenshots. Task 7.2 renders one of each first.
- **Material Symbols download.** The Build_Host fetches about 25 SVG files from GitHub once. If it cannot, the files are fetched on the Mac and copied over.

## Decisions after acceptance (2026-12-13)

The first final Mac acceptance (watch-test 20261213-214332-377d0681, watch-ui-test 20261213-215021-69ff5259) failed two checklist items. The user chose:

1. **F1, real 42 mm inset (option 1).** On the Series 12 (42 mm) simulator the top safe-area inset is 48 pt, not 31 pt, so the Content_Area is 127 pt and Data Page 0 fell back to variant C (no progress row, no distance). The catalogue now uses the measured inset (other sizes scaled), the app still reads it at run time, and variant A of each screen was tightened to fit 127 pt: Data Page 0 and Shootout Hero 50 → 42 with 1 pt gaps and a 16 pt progress row; Data Page 1 rows 30 → 28 pt; Sideline clock 34 → 28; Break duration 40 → 36. The Action_Bar stays 40 pt. Summary page 0 shows C1 on 42 mm (see "Summary").
2. **F2, Kick-mark row (yes).** The Shootout Kick-mark row gets the horizontal fallback described in "Shootout", so it stays inside its quadrant at 40 mm and at large text sizes; at the default size on 42, 46 and 49 mm the layout is unchanged.

## Changes the main spec would need

Not made here (another workflow has uncommitted edits in `.kiro/specs/multi-platform-watch-apps/`). To apply after this spec is approved:

1. `design.md` "Input on watchOS", Always On bullet: replace "a reduced view with Period, score and `Text(timerInterval:)`" with "the Data Page 0 layout of the watch-ui-redesign spec, dimmed: Period, score, `Text(timerInterval:)` clock, distance and HR frozen at wrist drop in PLAYING, Action_Bar as an outline".
2. `design.md` Parity F9, watchOS column: add the adaptation "page 1 does not repeat the time of day; the system time is always visible" (Q4 answered: drop it). Wear OS column: "page 1 shows no time of day; the time text at the top of every match screen shows it".
3. `design.md` Parity F27, watchOS column: "SF Symbols where they exist, including `soccerball` and `flag.fill`; a SwiftUI `Shape` for the whistle; red text and glyphs on black use `Theme.badText` (0xFF453A)". Wear OS column: "Material Symbols as vector drawables (Apache 2.0), including `sports` for the whistle; red text and glyphs on black use `Theme.BAD_TEXT` (0xFF453A); app colour scheme for Wear Material 3 components".
4. `design.md` Core modules table, `Theme` row: note the helpers `contrastRatio`, `textOn` and `badText` / `BAD_TEXT` in both `Theme.kt` and `Theme.swift` (UI helpers, not part of presenter parity, no Behaviour_Vector; both test files assert the same table).
5. `design.md` "watchOS app" Components, UI row: "screens in a shared scaffold (header beside the system time, Content_Area, Action_Bar in the bottom corners); see `.kiro/specs/watch-ui-redesign/`".
6. `design.md` "Wear OS app" Components, UI row: add "screens in `WearMatchScaffold` (time text with the screen title at the top, drawn from the full-screen root: the Wear Material 3 curved `TimeText` on round screens, a straight row on square screens; Content_Area; the bottom-segment `ActionBar`), app colour scheme `FutbolWearTheme`; see `.kiro/specs/watch-ui-redesign/`".
7. `design.md` "Input on Wear OS", Ambient bullet: append "drawn on the Data Page 0 layout of the watch-ui-redesign spec (same row positions, outline score pills, Action_Bar as an outline with its label, TEXT and MUTED only)". The ambient content itself does not change.
8. `shared/parity.md` F27 row: the Wear baseline count changes from 112 to the new total (60 or 61 per shape, so 120 or 122; task 7.9 gives the number). This file is outside the main spec folder; it is applied together with these changes, because this phase changes nothing in `shared/`.
9. `tasks.md`: a pointer to the watch-ui-redesign phase after the last phase, naming both the Watch_App and the Wear_App.
10. Strings: no change. Requirements: no change (Requirement 3.4 and 4.3 hold as written on both platforms; on Wear OS, Requirement 4.3's "Match Clock that stays current" keeps its current reading: minutes, updated on each ambient update).
## Risks

- **Header beside the system time.** watchOS may change where it draws the time, or draw a title of its own. Mitigation: the header width is capped at 55 % and the catalogue and UI screenshots show any overlap; if it collides, the header moves into the top of the Content_Area (variant B of every screen already leaves room).
- **Action_Bar in the bottom corners.** The display corner radius per size is not published as an API. Mitigation: capsule ends of radius 20 with 8 pt insets stay inside a corner radius of up to about 40 pt (worked out for 42 mm); the user checks the Simulator window once.
- **`ImageRenderer` on watchOS** may not draw some views. Mitigation: spike in task 2.4 and the defined fallback.
- **Unverified sizes.** If the real 40 mm Content_Area is smaller than estimated, variants B and C absorb it; the fit test numbers are updated in `UIMetrics`.
- **Mac time.** The Mac is shared. The plan batches Mailbox runs at three Apple checkpoints and one Wear run (`android-emu-test` in task 8.1); the Wear screenshot, fit and contrast work runs on the Build_Host.
- **Wear OS risks** are listed in "Wear OS", "Risks (Wear OS)".

## Backlog

- Double Tap highlight on the Action_Bar.
- A Mailbox word or `SIM_NAME` pass-through to run `watch-ui-test` on a second simulator size.
- The F22 crown `Picker` for Settings values.
- A "Cancel" Strings id for the content description of the Wear confirmation's dismiss button (needs a main-spec Strings change).
- Wear tiles and an ambient look for the Ongoing Activity chip.

## Review responses

Round 1 (the round 1 review; round 2, which approved the spec, is `.kiro/specs/watch-ui-redesign/review.md`):

1. Save menu title (MEDIUM): addressed with option (a). "Save menu" now says there is no title or header. Mock-ups `14-savemenu.png` and `20-toast-error.png` were re-rendered without the "Save" header and the score line, so checklist item 10 matches the model.
2. Fit at `accessibility3` on 40 mm (MEDIUM): addressed. "Fitting rule" and "Type scale" cap Hero, Hero small and Score at `xxxLarge` in the last variant, and design row heights are minimums. Requirement 4.2 and Acceptance Criterion 4 state the same rule.
3. Always On values (MEDIUM): addressed with the snapshot in "Always On". The values are frozen at wrist drop and only the timer clock advances, so main-spec Requirement 4.3 holds without amendment.
4. to 11. (NIT): left as written for this round, as the review gate asks. They are small wording points for the implementer: `.breakEt` uses the HALF TIME layout and header colour; use `c.numPeriods()` for `endHalfActionText`; expose the lock as `.accessibilityValue` on `futbol.action`; read Content_Area sizes as width × height (187 × 144, 162 × 121); Requirement 2.9 excepts Always On; glyph sizes use `@ScaledMetric` and the 12 pt minimum is for text; FULL TIME pills use Hero small 30; taps during an event overlay act on the screen beneath, as today (Parity F26).

## Review responses, Wear OS round 1

Responses to `.kiro/specs/watch-ui-redesign/review-wear.md` (CHANGES_REQUESTED, 0 HIGH, 2 MEDIUM, 5 LOW). All seven findings are addressed.

1. `TimeText` always curved and not concentric inside the `content` box (MEDIUM): addressed. "Layout (Wear OS)" item 1 now draws `HeaderTime` from the full-screen root `Box` of `MatchUi` (after the `Column`, before the overlay branches) and of `AmbientScreen`. On round screens it is `TimeText`, whose arc is then concentric with the screen and the ring; on square screens it is a straight `BasicText` row with the same `TimeSource`. Requirement 7.1 stays as written (curved on round, straight on square). Task 7.2 renders the header on both shapes from the root `Box`; checklist item 12 says "follows" the ring; "Risks (Wear OS)" notes why padding now works.
2. Drawn tap regions split at the body's middle (MEDIUM): addressed. New "Region lines" rule in "Layout (Wear OS)": all region boundaries in `content`-box coordinates at the integer halves `InputPolicy.onTap` uses, read from the new `ContentBox` / `LocalContentBox` that `WearMatchScaffold` provides; the page-indicator padding moves no line. The Data Page 0, Sideline and Shootout bullets of "Screens (Wear OS)" point to it; a new invariant names its owner; checklist item 13 checks it; the requirements "Content_Area" term now says that on Wear OS the input area is the whole `content` box, header included. Because the region frames have exact sizes, `FitFirst` on Sideline and Shootout applies inside the regions, one per row ("Fitting rule (Wear OS)").
3. Image count (LOW): addressed. "60 or 61 images per shape" in "Testing (Wear OS)" and main-spec change 8 (120 or 122 in total).
4. Apple "Colour" says no Kotlin change (LOW): addressed. The sentence now points to "Colour (Wear OS)".
5. Header title and `BasicText` auto-size (LOW): addressed. "Type scale (Wear OS)": the round title is a `timeTextCurvedText` segment with `CurvedTextStyle` from `WearType.label`, limited by `maxSweepAngle` (`WearMetrics.headerSweep`); only the square header row uses auto-size. Checklist item 14 checks the longest title (ET half time).
6. `FitFirst` placement (LOW): addressed. The chosen variant is placed at its measured height, centred; variants use `Arrangement.spacedBy` and `heightIn(min = ...)`, not `weight` or `fillMaxHeight`.
7. Duplicated tags in unplaced variants (LOW): addressed with a two-step `FitFirst`: measuring copies are composed under `clearAndSetSemantics {}` and never placed; the chosen variant is composed once more under the `"placed"` slot and is the only copy with semantics. The cost (variant A composed twice per model update) is stated against NFR 3.

## Answers round (2026-12-13)

Not a review round: the user answered Q1 to Q4. Changes made: "Answers (2026-12-13)"; the new section "Wear OS"; the Wear items in "Changes the main spec would need" (items 2, 3, 4, 6, 7, 8, 9, 10); Risks and Backlog; every path to the research, the review and the mock-ups now points to the copies in `.kiro/specs/watch-ui-redesign/`. The working file `acceptance.md` stays in `.agents/tasks/watch-ui-redesign/` (agent workflow files stay out of Git). The settled decisions of the main spec (two native families, no shared source) are unchanged: the Kotlin helpers mirror the Swift ones, nothing is shared.
