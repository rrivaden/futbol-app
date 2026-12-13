# Review: watch-ui-redesign spec (round 2)

Reviewed: the revised `.kiro/specs/watch-ui-redesign/` (requirements.md, design.md, tasks.md), `research.md`, and the re-rendered mock-ups `14-savemenu.png` and `05-alwayson-datapage0.png`. I checked them against the round 1 findings and the current source (`RootView.swift`, `WatchView.swift`, `DataPageModel`, `AlwaysOnModel`).

**Verdict: APPROVED** (0 HIGH, 0 MEDIUM, 9 NIT). All three round 1 MEDIUM findings are closed. The remaining NITs do not block and can be handled during implementation.

## Round 1 findings

| # | Severity | Status | Note |
|---|---|---|---|
| 1 | MEDIUM | **Closed** | design "Save menu" now says there is no title and no header (`MenuModel.saveMenu` has `title: nil`, and SAVE_MENU sets no score field). Mock-up `14-savemenu.png` was re-rendered with only the Save, Discard and Resume rows, so checklist item 10 matches. Task 5.2 states the same rule. |
| 2 | MEDIUM | **Closed** | "Fitting rule" and "Type scale" cap Hero, Hero small and Score at `xxxLarge` in the last variant, and design row heights are now `minHeight`. Requirement 4.2, AC 4, the fit set in "Screen_Catalogue" and task 4.1 all state the same rule. |
| 3 | MEDIUM | **Closed** | "Always On" defines `@State aoSnapshot` taken from `v.dataPage?.primary` on `onChange(of: isLuminanceReduced)` and cleared on wake or when the state leaves PLAYING. Only `Text(timerInterval:)` advances. Requirement 5.2 says that distance and HR are the values at dim time, and task 4.3 builds it. Main-spec Requirement 4.3 holds without amendment. |
| 4 | NIT | Unchanged | The `.breakEt` header colour is covered in "Review responses" only, not in "Breaks". |
| 5 | NIT | Unchanged | "Confirmation" still says `settings.numPeriods()`; "Review responses" says `c.numPeriods()`. Follow the responses. |
| 6 | NIT | Unchanged | `futbol.locked` inside the Button label; "Review responses" says use `.accessibilityValue`. |
| 7 | NIT | Unchanged | "Layout system" still writes height × width (144 × 187); "Screens" uses width × height. |
| 8 | NIT | Unchanged | Requirement 2.9 does not yet except Always On. |
| 9 | NIT | Unchanged | Glyph sizes: "Review responses" gives the rule; "Type scale" is not updated. |
| 10 | NIT | Unchanged | The FULL TIME pill font is still given two ways in "Breaks". |
| 11 | NIT | Unchanged | Pass-through taps during event overlays: stated in "Review responses" only. |

Having the NIT resolutions only in "Review responses" is acceptable. The implementer should treat that section as overriding the body text where they differ.

## New findings

### 12. NIT: The first Always On frame draws before the snapshot exists

Where: design "Always On". `onChange(of: isLuminanceReduced)` runs after the body has rendered with `reduced == true`. So for one frame `aoSnapshot` is nil, and the pills, fill and metrics are missing. The current `RootView` switches on `reduced` directly in `body` (line 19).

Fix: `AlwaysOnScreen` draws from `aoSnapshot ?? v.dataPage?.primary`, so the first frame uses the live values, which are the same at that moment.

## Verified assumptions

- `WatchView` has `dataPage: DataPageModel?` and `alwaysOn: AlwaysOnModel?`, and `DataPageModel.primary` holds `homeScoreText`, `awayScoreText`, `ringFraction`, `inStoppage`, `distanceText`, `hrText`, `hrZone` and `hrZoneColor`. Every field the snapshot needs is therefore in one `Equatable` value.
- `AlwaysOnModel` has `periodLabel`, `scoreText`, `running`, `countsDown`, `timerStartEpochMs`, `timerEndEpochMs` and `fixedText`, which the Always On clock and header use.
- `RootView` reads `@Environment(\.isLuminanceReduced)` today, so the `onChange` hook is available where the design puts it.
- Mock-up 14 no longer shows a "Save" header or a score line.
- The mock-up 05 layout matches the awake Data Page 0 rows (score row, clock, progress, metrics, outlined Action_Bar), as AC 9 requires.
- tasks.md still has ordered groups 0 to 6, Checkpoints A (2.5), B (4.10) and a final checkpoint (6), and screenshot-based acceptance recorded in `acceptance.md`. Task 0 waits for the answers to Q1 to Q4, which design.md still records as open questions.
- No accessibility identifier is broken without being announced. The identifier table and "Test changes" are unchanged from round 1, and round 1 verified them against the UI tests.
- research.md has 34 cited URLs. The claims checked in round 1 are still cited.
- The settled decisions are unchanged: native Swift only, the input model unchanged, and Strings unchanged ("no new text id").

## Unverified or wrong assumptions

- **Unverified:** that the `xxxLarge` cap is enough on 40 mm at `accessibility3`, since the HR Value row keeps full scaling. The estimate is close to the 121 pt Content_Area. The fit test at Checkpoint B will show it, and "Risks" names variants B and C and `UIMetrics` as the remedy. If it still fails, the cleanest change is to extend the Requirement 4.2 cap to the Data Page 0 HR value in the last variant.
- **Unverified (unchanged from round 1):** the screen sizes and insets for 40, 46 and 49 mm; whether `ImageRenderer` renders on watchOS (task 2.4 spike, with a fallback); whether the header collides with the system time on newer watchOS (listed in Risks).
