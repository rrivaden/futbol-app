# Review: watch-ui-redesign spec, Wear OS additions (round 2)

Reviewed: the round 1 fixes in `.kiro/specs/watch-ui-redesign/` (`design.md`, `requirements.md`, `tasks.md`) against the round 1 findings, and the text that changed. I re-checked the changed parts against `android/wear/src/main/kotlin/futbol/wear/ui/WearRoot.kt` (the `MatchUi` root `Box`, the `Column` with the `content` box and `ActionBar`, the overlay `when` and the event-overlay branch), `AmbientScreen.kt`, `Menus.kt`, `Overlays.kt` and `SettingsScreen.kt`. The Apple design stays as approved in `review.md`. The settled decisions of `.kiro/steering/multi-platform-watch-apps.md` are untouched: the Kotlin helpers mirror the Swift ones, with no shared source.

**Verdict: APPROVED** (0 HIGH, 0 MEDIUM, 4 LOW).

## Round 1 findings

| # | Round 1 | Status | Where it is fixed |
|---|---|---|---|
| 1 | MEDIUM: `TimeText` always curved and not concentric inside the `content` box | Closed | "Layout (Wear OS)" item 1: `HeaderTime` is drawn from the full-screen root `Box` of `MatchUi`, after the `Column` and before the overlay branches. Round screens use `TimeText`; square screens use a straight `BasicText` row with the same time source. `AmbientScreen` uses the same structure. Task 7.2 renders both shapes. Requirement 7.1 is kept. |
| 2 | MEDIUM: drawn region lines at the body's middle, not at the `content`-box split | Closed | New "Region lines" rule with `ContentBox` / `LocalContentBox` and the integer halves (91 of 182 dp, 77 of 154 dp). The invariant has an owner, checklist item 13 checks it, and the requirements Content_Area term is amended. Tasks 7.4 and 7.6 carry it. |
| 3 | LOW: image count | Closed | "60 or 61 per shape", and 120 or 122 in main-spec change 8. |
| 4 | LOW: Apple "Colour" said no Kotlin change | Closed | The sentence now points to "Colour (Wear OS)". |
| 5 | LOW: curved title cannot auto-size | Closed | `CurvedTextStyle` plus `WearMetrics.headerSweep`; checklist item 14 checks the longest title. |
| 6 | LOW: `FitFirst` placement | Closed | The chosen variant is placed at its measured height, centred. Variants use no `weight` or `fillMaxHeight`. |
| 7 | LOW: duplicate tags from unplaced variants | Closed | Two-step `FitFirst`: measuring copies sit under `clearAndSetSemantics {}` and are never placed, and only the `"placed"` copy has semantics. The cost is stated against NFR 3. |

## New findings (round 2)

### 1. LOW: The header relies on menus staying opaque, but the new `MenuScreen` does not say so

Where: "Menus, Save menu and Settings (Wear OS)", together with "Layout (Wear OS)" item 1 ("menus, Settings, the confirmation and event overlays (all opaque and full screen) cover it").

`HeaderTime` is now drawn above the state screen and below the overlay branch. Today `MenuScreen` is `fillMaxSize().background(WearColors.bg)`, so it covers the header. A `ScalingLazyColumn` has no background by default, so a rewrite could let the header and the state screen show through the Match Menu and the half prompt. Fix: in "Menus, Save menu and Settings (Wear OS)" add "`MenuScreen` keeps `Modifier.fillMaxSize().background(WearColors.bg)` on its outer container."

### 2. LOW: Ambient header when the model is null

Where: "Ambient (Wear OS)", "The model is null on PreMatch: the screen is then black, as today", and "`HeaderTime` with `periodLabel` in MUTED is drawn from the root `Box`".

With a null model there is no `periodLabel`, and the text does not say whether the time is drawn. Fix: add "When the model is null, `AmbientScreen` draws nothing, `HeaderTime` included."

### 3. LOW: `ContentBox` has no helper for the goal-half pill centres

Where: "Layout (Wear OS)", item 2 and "Region lines".

The pill centres are at 30 % and 70 % of the `content` width. On Data Page 0, which is paged, the body is shifted by the 6 dp trailing padding. `ContentBox` gives only `splitXInBody` and `splitYInBody`. The implementer can still compute the centres from `widthPx` and `bodyStartPx`. Fix (optional): add `fun xInBody(fraction: Float) = (widthPx * fraction).toInt() - bodyStartPx` and use it for the pills.

### 4. LOW: One `FitFirst` per row on Sideline and Shootout must lay out both regions itself

Where: "Fitting rule (Wear OS)", last paragraph.

One `FitFirst` spans both top regions. Its variant must therefore be a `Row` of two boxes whose widths come from `ContentBox` (left box ends at `splitXInBody`), not two `weight(1f)` halves of the body. The two give the same result only while the body padding is symmetric. Fix: add "Each row variant is a `Row` of two boxes with widths from `ContentBox`, so the inner edge is at `splitXInBody`."

## Verified assumptions

- **Root structure.** `MatchUi` (`WearRoot.kt` lines 232 to 266) is a full-screen `Box`. Inside it, in order, are `ProgressRing` (PLAYING page 0), a `Column` with the `content` box (`fillMaxWidth().weight(1f).testTag("content").matchInput(...)`) and `ActionBar`, then the `when (overlay)` branch (menus, Settings, `ConfirmDialog`), then the event overlay (`OverlayView`). A sibling drawn between the `Column` and the overlay branch fits the design. It is covered by the overlays and has no pointer input, so taps reach the `content` box.
- **Opaque overlays today.** `MenuScreen` (`Menus.kt:45`) and `ConfirmDialog` (`Overlays.kt:79`) use `fillMaxSize().background(WearColors.bg)`. SAVE_MENU draws `MenuScreen` inside the `content` box, and the design leaves out the header there.
- **Ambient.** `AmbientScreen(model: AmbientModel?)` is a full-screen `Column` today and returns early on a null model. The new signature `AmbientScreen(model, actionLabel)` and its root-`Box` structure are UI-only changes inside the AC 16 paths.
- **Tap splits.** As in round 1: `InputPolicy.onTap` takes the `content` box size and splits at the integer `h/2` and `w/2`. The 91 dp and 77 dp values follow from the 182 dp and 154 dp boxes.
- **Requirements and tasks.** They agree with the design. Requirement 7.1 says curved on round and straight on square. The Content_Area term names the Wear input area. Tasks 7.2, 7.4, 7.5 and 7.6 carry the header in the root `Box`, `ContentBox`, the two-step `FitFirst` and checklist item 13.
- **Answers and paths.** These are unchanged since round 1 and still correct: Q1 to Q4 are recorded, and `research.md`, `review.md` and `mockups/` are in the spec folder.

## Unverified or wrong assumptions

- **Unverified:** whether `TimeText` 1.7.2, drawn as a child of the root `Box` with the default modifier, takes the full screen as its `CurvedLayout` bounds. The class files show that the radius comes from the incoming maximum constraints, which are the screen size here, so it should work. The spike in task 7.2 confirms it from an image.
- **Unverified, carried from round 1:** the largest Wear font scale of 1.24 (task 8.3 asks the user); Robolectric rendering of vector drawables and `TextAutoSize` (task 7.2); the Material Symbols file names (task 7.3); the small round 192 dp qualifier.
- **Wrong:** none found in this round.
