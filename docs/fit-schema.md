# FIT Schema

The FitContributor developer fields that Futbol Activity Tracker writes to each activity's FIT File (Requirement 9.4). The constants live in `source/core/FitSchema.mc`, the only source `SessionRecorder` uses for field ids.

## Fields

| Id | Name | FIT message | Type | Units | Written | Value |
|---|---|---|---|---|---|---|
| 0 | `period` | lap | uint8 | — | before each `addLap()` and before `save()` | 1..4 |
| 1 | `stoppage_time` | lap | uint16 | s | same as above | `min(65535, stoppageMs/1000)` |
| 2 | `half_length` | session | uint8 | min | at start and on change | 1..60 (value at save) |
| 3 | `num_periods` | session | uint8 | — | at start and on change | 1..4 (value at save) |
| 4 | `position` | session | uint8 | — | at start and on change | 0 = not set, 1..4 |
| 5 | `home_score` | session | uint8 | — | on each goal or undo, if score was on at start | 0..255 |
| 6 | `away_score` | session | uint8 | — | same as `home_score` | 0..255 |
| 7 | `et_length` | session | uint8 | min | if Knockout At Kickoff was on | 5..30 if an ET Half was played, else 0 |
| 8 | `pen_home` | session | uint8 | — | if Knockout At Kickoff was on | 0..30 Shootout goals, 255 = not played |
| 9 | `pen_away` | session | uint8 | — | same as `pen_home` | 0..30 Shootout goals, 255 = not played |

- `position` values: 0 None (not set), 1 GK, 2 DEF, 3 MID, 4 FWD.
- `home_score` and `away_score` are created only when score tracking is on at match start. A mid-match toggle takes effect at the next Match, so the field set is fixed for the whole Session.
- All fields are created with `session.createField(...)` before `session.start()`.

## Extra time and the shootout

- `et_length`, `pen_home` and `pen_away` exist only when Knockout At Kickoff is on, that is, when the Knockout setting was on when the Session was created. If Knockout is turned on later in the Match, Extra Time and the Shootout can still be played and the ET laps are still recorded, but the FIT File has none of these fields. Regulation-only files recorded with Knockout off are unchanged.
- There is one lap per Period. The ET Halves are Periods 3 and 4, so a Match with Extra Time has 4 laps, with lap `period` = 3 and 4. Their `stoppage_time` is measured against the ET Length. The Shootout records no lap.
- `num_periods` stays 2 (the number of Regulation Periods) whether or not Extra Time was played. ET Halves are never counted in it. A lap with `period` greater than `num_periods` is an ET Half.
- `pen_home` = `pen_away` = 255 means no Shootout was played, so a Shootout that ended 0–0 stays distinct. 255 is the FIT uint8 invalid value (`FitSchema.PEN_NOT_PLAYED`). Some decoders drop the field or report it as null; `tools/fit-check` and the match report treat 255, null and a missing field the same way, as "not played".

## Rules

- Ids and names are fixed forever. A new field gets a new id, and an id is never reused, even if a field is removed.
- No record-level (per-second) developer fields are written (Requirement 9.5). Native record fields (position, `enhanced_speed`, `heart_rate`, distance) come from the Session itself, which is created with `SPORT_SOCCER` / `SUB_SPORT_GENERIC`.
## Garmin Connect labels
`resources/fit/fitContributions.xml` gives each field a label and unit for Garmin Connect's Activity Details page. The `fitField` id is the same number passed to `session.createField(...)`; no extra `createField` option links the two.
| Id | Label | Unit | Shown in |
|---|---|---|---|
| 0 | Period | — | Activity Laps |
| 1 | Stoppage time | s | Activity Laps |
| 2 | Half length | min | Activity Summary |
| 3 | Number of halves | — | Activity Summary |
| 4 | Position | — | Activity Summary |
| 5 | Home score | — | Activity Summary |
| 6 | Away score | — | Activity Summary |
| 7 | ET length | min | Activity Summary |
| 8 | Pens home | — | Activity Summary |
| 9 | Pens away | — | Activity Summary |
- No field has `displayInChart` (there are no record-level fields). `precision="0"`, `sortOrder` = id.
- The schema requires `unitLabel` on every field. Unitless fields use a one-space string (an empty string is a compiler warning).
- `position` shows as its number (0..4); Garmin Connect has no value-to-name mapping.
- Garmin Connect only shows these labels (and the developer fields at all) for apps installed from the Connect IQ Store. Sideloaded builds still write the fields to the FIT file; read them with `tools/fit-check`.
