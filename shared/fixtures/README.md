# Shared fixtures

Test inputs shared by the Wear, watchOS and companion test suites. Other subdirectories may add their own sections here.

## routes/

`pitch-loop.gpx` is a **synthetic** route. No real person or place recorded it. `routes/make-pitch-loop.py` generates it deterministically (`python3 make-pitch-loop.py > pitch-loop.gpx`).

- Location: a made-up 105 × 68 m pitch centred at 10.000000 N, 30.000000 W, which is open Atlantic Ocean, so the route is obviously synthetic. The pitch's long axis is laid out at bearing 25°. The main axis of the points themselves is about 20°, because the stops weight some spots more than others.
- Path: 11 laps of a rounded rectangle 2 m inside the lines (6 m corner radius). The route starts and ends at the same point, mid-touchline.
- Timing: 901 points at 1 Hz, 2025-01-01T10:00:00Z to 10:15:00Z (900 s). The run covers 3,507 m at a mean of 3.9 m/s and a top speed of 8.8 m/s. It includes 72 stopped seconds, walks, jogs, and 62 seconds of sprinting at 6.5 m/s or more.
- Format: GPX 1.1, valid against the topografix `gpx.xsd`. It has one `<wpt lat lon><time/></wpt>` per line and no `<trk>` or `<rte>`. Xcode scheme location simulation reads waypoints with times. Scripts that feed `xcrun simctl location start` can pull `lat,lon` per line, as `spikes/s6-workout/run-s6.sh` does. `valid-pitch-loop.json` in `match-record/` is built from these points. Without `<trk>` or `<rte>`, no point is counted twice.
- Consumers that need a longer route loop it. It ends where it starts, so a loop has no jump.

## hr/

`match-hr.csv` is a **synthetic** heart-rate trace for fakes and demo mode (`DemoMetrics`). `hr/make-match-hr.py` generates it deterministically with a fixed seed.

- Format: a header `offset_s,bpm`, then one row per second. `offset_s` is an integer number of seconds from the start of the trace, from 0 to 7200, strictly increasing in steps of 1. `bpm` is an integer from 60 to 200; the values in the file run from 65 to 188.
- Shape:

  | Offset (s) | Phase | Mean bpm |
  |---|---|---|
  | 0–600 | Warm-up, from about 65 at rest up to 130 | 100 |
  | 600–3300 | First half (45 min), with 5–12 s sprint peaks | 160 |
  | 3300–4200 | Half-time (15 min), drops to about 95 | 98 |
  | 4200–6900 | Second half (45 min), a few bpm above the first half | 167 |
  | 6900–7200 | Cool-down (5 min) | 107 |

- Kickoff is offset 600. The trace has no extra time. A consumer that runs past offset 7200, such as demo mode with 2 × 15 min extra time, must clamp or wrap.
## match-record/
Match_Record fixtures for the Core codec and validator tests (Requirements 9.1, 9.5, 9.6; design Property 3). The schema is `shared/schema/match-record.schema.json`, and `docs/match-record.md` defines the fields and the numbered validation rules. All data is **synthetic**: the route coordinates come from `routes/pitch-loop.gpx` (open ocean at 10 N, 30 W), and the ids, times and stats are made up.
- `valid-*.json` must decode, pass the validator, and round-trip unchanged:
  | File | What it covers |
  |---|---|
  | `valid-regulation.json` | Wear, 2 halves, score on, `FINISHED` |
  | `valid-knockout-et-shootout.json` | watchOS, 2 halves + 2 ET halves, Shootout with `kicks`, `ENDED_AT_SHOOTOUT` |
  | `valid-score-off.json` | Wear, score tracking off (no `score`), `STOPPED` in the 2nd half, no HR (`hr` empty, HR stats null) |
  | `valid-lost.json` | watchOS, 1 Period, `LOST`, all route speeds null |
  | `valid-imported-fit.json` | Garmin FIT import: `app` `garmin`, `import.fitActivityId`, `endReason` null, null `accuracyM`, Shootout Score without `kicks`, 1 s times |
  | `valid-pitch-loop.json` | Wear, 2 × 7 min halves over the 901 points of `routes/pitch-loop.gpx` with HR from `hr/match-hr.csv`; the 1 min Break points lie outside every Period. Used by the `heatMap` vectors |
- Route items are `[epochMs, lat, lon, accuracyM, speedMps]`; every valid fixture with route items has some null speeds. In `valid-pitch-loop.json` the speed is computed from consecutive fixes (the Wear fallback), so only the first point's speed is null.
- `invalid-<rule>.json` is a valid fixture with exactly one defect. Its `_expectRule` key names the rule from `docs/match-record.md` that the validator must report (the first failing rule in rule order), and `_defect` describes the change. Both keys are unknown keys, which the validator ignores. There is one file per rule except the decoding rules `size` and `json`, which tests build in code.
- A few defects also break later rules (for example, `invalid-end-after-start.json` also puts the Periods outside the Match). The expected rule is still the first one.
- `make-pitch-loop-record.py` regenerates `valid-pitch-loop.json` deterministically: `python3 make-pitch-loop-record.py > valid-pitch-loop.json`. The other files are static; edit them directly.
- `generated/` is reserved for records written by the Core test runs (design "Trust"). It is not part of this fixture set and must be git-ignored; `.gitignore` does not list it yet.
## fit/
FIT files for the Companion FIT_Import tests (design "Garmin FIT import", Requirements 21.3, 21.4, 21.7, 21.8). All data is **synthetic**.
- `not-futbol.fit`, `corrupt-crc.fit` and `truncated.fit` are built deterministically by `tools/fit-fixtures/` (`cd tools/fit-fixtures && npm ci && npm run gen`). `not-futbol.fit` is a valid soccer activity with no developer data ("Not a Futbol activity"); the other two are derived from it and must fail the integrity check ("Import failed"). `tools/fit-fixtures/README.md` lists the content and the `tools/fit-check` output.
- `regulation-score.fit`, `score-off.fit` and `knockout-et-shootout.fit`, each with `<name>.expected.json`, are recorded with the Garmin_App in the Connect IQ simulator on the Mac. They are not here yet.
