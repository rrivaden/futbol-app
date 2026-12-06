# FIT Schema

The FitContributor developer fields that Futbol Activity Tracker writes to each activity's FIT File (Requirement 9.4). The constants live in `garmin/source/core/FitSchema.mc`, the only source `SessionRecorder` uses for field ids.

## Fields

| Id | Name | FIT message | Type | Units | Written | Value |
|---|---|---|---|---|---|---|
| 0 | `period` | lap | uint8 | — | live while the Session timer runs, and before each `addLap()` and `save()` | 1..4 |
| 1 | `stoppage_time` | lap | uint16 | s | same as `period` | `min(65535, stoppageMs/1000)` |
| 2 | `half_length` | session | uint8 | min | at start and on change | 1..60 (value at save) |
| 3 | `num_periods` | session | uint8 | — | at start and on change | 1..4 (value at save) |
| 4 | `position` | session | uint8 | — | at start and on change | 0 = not set, 1..4 |
| 5 | `home_score` | session | uint8 | — | on each goal or undo, if score was on at start | 0..255 |
| 6 | `away_score` | session | uint8 | — | same as `home_score` | 0..255 |
| 7 | `et_length` | session | uint8 | min | if Knockout At Kickoff was on | ET Length (1..`half_length`) if an ET Half was played, else 0 |
| 8 | `pen_home` | session | uint8 | — | if Knockout At Kickoff was on | 0..30 Shootout goals, 255 = not played |
| 9 | `pen_away` | session | uint8 | — | same as `pen_home` | 0..30 Shootout goals, 255 = not played |
| 10 | `playing_time` | lap | uint16 | s | same as `period` | `min(65535, playingMs/1000)`, On pitch time in the lap's Period |
| 11 | `sideline_time` | lap | uint16 | s | same as `period` | `min(65535, sidelineMs/1000)`, Sideline time in the lap's Period |
| 12 | `total_playing_time` | session | uint16 | s | same as `period` | `min(65535, totalPlayingMs/1000)`, Playing Time for the Match |
| 13 | `total_sideline_time` | session | uint16 | s | same as `period` | `min(65535, totalSidelineMs/1000)`, Sideline time for the Match |

- `position` values: 0 None (not set), 1 GK, 2 DEF, 3 MID, 4 FWD.
- `home_score` and `away_score` are created only when score tracking is on at match start. A mid-match toggle takes effect at the next Match, so the field set is fixed for the whole Session.
- `playing_time`, `sideline_time`, `total_playing_time` and `total_sideline_time` are always created. Lap and session fields use distinct names so lookups by name are unambiguous.
- In a Break the open lap keeps its Period's final values. They restart at the next kickoff.
- All fields are created with `session.createField(...)` before `session.start()`.
## Timer time
- The Session timer runs from kickoff to Summary, through Sideline stretches and Breaks. A Resume from the Save menu starts it again until the next Summary. There are no timer start or stop events at Sideline switches or Breaks.
- A lap opens at a kickoff and closes at the next kickoff (or at `save()`), so its `total_timer_time` covers its Period plus the Break after it. The session `total_timer_time` covers kickoff to Summary, plus any Resume stretches.
- Timer time is therefore not Playing Time. Playing Time is `playing_time` per lap and `total_playing_time` for the Match.
- Files from before these fields existed (no ids 10 to 13) stopped the timer on the Sideline and in Breaks, so their Playing Time is the timer time. `tools/fit-check` and the match report fall back to it.
- The device takes a lap value only while the timer runs, so the app writes the lap values every second. The last lap closes at `save()` with the timer stopped, so it keeps the values from Summary entry. After Summary(STOPPED) the Match Clock keeps running, so that lap's `stoppage_time` on the device may be the value at Summary entry, not at Save.
- The match report's per-Period distance and heart rate come from the native lap totals. These now include the Sideline and the Break after the Period.
## Sport
- Sessions are created as Training / Cardio Training (`Activity.SPORT_TRAINING` / `Activity.SUB_SPORT_CARDIO_TRAINING`), with the name "Soccer". Watches with no soccer profile record an unknown sport pair with their Run profile, which adds Run auto-laps by distance. Cardio is a native profile with no auto-lap.
- The player can change the activity type to Soccer in Garmin Connect.

## Extra time and the shootout

- `et_length`, `pen_home` and `pen_away` exist only when Knockout At Kickoff is on, that is, when the Knockout setting was on when the Session was created. If Knockout is turned on later in the Match, Extra Time and the Shootout can still be played and the ET laps are still recorded, but the FIT File has none of these fields. Regulation-only files recorded with Knockout off are unchanged.
- There is one lap per Period. The ET Halves are Periods 3 and 4, so a Match with Extra Time has 4 laps, with lap `period` = 3 and 4. Their `stoppage_time` is measured against the ET Length. The Shootout records no lap.
- `num_periods` stays 2 (the number of Regulation Periods) whether or not Extra Time was played. ET Halves are never counted in it. A lap with `period` greater than `num_periods` is an ET Half.
- `pen_home` = `pen_away` = 255 means no Shootout was played, so a Shootout that ended 0–0 stays distinct. 255 is the FIT uint8 invalid value (`FitSchema.PEN_NOT_PLAYED`). Some decoders drop the field or report it as null; `tools/fit-check` and the match report treat 255, null and a missing field the same way, as "not played".

## Rules

- Ids and names are fixed forever. A new field gets a new id, and an id is never reused, even if a field is removed.
- No record-level (per-second) developer fields are written (Requirement 9.5). Native record fields (position, `enhanced_speed`, `heart_rate`, distance) come from the Session itself, which is created as Training / Cardio Training (see Sport). Files from before this change were created with `SPORT_SOCCER` / `SUB_SPORT_GENERIC` and recorded as Run on watches with no soccer profile.
## Garmin Connect labels
`garmin/resources/fit/fitContributions.xml` gives each field a label and unit for Garmin Connect's Activity Details page. The `fitField` id is the same number passed to `session.createField(...)`; no extra `createField` option links the two.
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
| 10 | Playing time | s | Activity Laps |
| 11 | Sideline time | s | Activity Laps |
| 12 | Playing time | s | Activity Summary |
| 13 | Sideline time | s | Activity Summary |
- No field has `displayInChart` (there are no record-level fields). `precision="0"`, `sortOrder` = id.
- The schema requires `unitLabel` on every field. Unitless fields use a one-space string (an empty string is a compiler warning).
- `position` shows as its number (0..4); Garmin Connect has no value-to-name mapping.
- Garmin Connect only shows these labels (and the developer fields at all) for apps installed from the Connect IQ Store. Sideloaded builds still write the fields to the FIT file; read them with `tools/fit-check`.
