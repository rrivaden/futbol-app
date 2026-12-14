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
FIT files for the Companion FIT_Import tests (design "Garmin FIT import", Requirements 21.3, 21.4, 21.7, 21.8). All data is **synthetic** (built, or recorded in a simulator with no real person or place).
- `not-futbol.fit`, `corrupt-crc.fit` and `truncated.fit` are built deterministically by `tools/fit-fixtures/` (`cd tools/fit-fixtures && npm ci && npm run gen`). `not-futbol.fit` is a valid soccer activity with no developer data ("Not a Futbol activity"); the other two are derived from it and must fail the integrity check ("Import failed"). `tools/fit-fixtures/README.md` lists the content and the `tools/fit-check` output.
- `regulation-score.fit`, `score-off.fit` and `knockout-et-shootout.fit` are Garmin_App recordings from the Connect IQ simulator, patched (below). Each has `<name>.expected.json`: the Match_Record the Companions must produce, without `id`, written from the design's mapping table and checked by hand against `tools/fit-check` and against the Android `FitImportMapper` (phone `FitFixturesTest`). The iOS `FitFixturesTests` compares against the same files.
- `raw/<name>.sim.fit` are the unpatched recordings, kept for provenance. They are not fixtures: the Android tests list only the top level of `fit/`, and `apple/project.yml` excludes `raw/**` from the bundle.

### Recorded fixtures: provenance

Recorded on 2026-12-14 by playing each Match by hand in the Connect IQ simulator on the Mac (device `vivoactive3m`; `file_id` manufacturer `garmin` (1), product 2988 `vivoactive3mW`; FIT protocol 2.0, profile 21.210), with `garmin/bin/futbol.prg` built on the Build_Host with Connect IQ SDK 9.3.0 (`connectiq-sdk-lin-9.3.0-2026-10-20`), and fetched with the Mailbox word `upload-fit` (steps in `docs/testing.md`, "Task 6.20 recordings"). No simulated sensor data was running, so the records hold no position, no HR and zero distance and speed (`tools/fit-check` fails its `records` check for that reason only).

| Fixture | Raw upload (`~/futbol-sim/fit/`) | Settings | As recorded |
|---|---|---|---|
| `regulation-score` | `20261214-115057-2026-12-14-11-49-48.fit` | Half Length 1 min, Score tracking on, Knockout off | 2 Periods (Playing/Sideline 16/5 s, 12/3 s), score 2-1 |
| `score-off` | `20261214-115152-2026-12-14-11-51-03.fit` | Half Length 1 min, Score tracking off, Knockout off | 2 Periods (4/3 s, 5/2 s), no score fields |
| `knockout-et-shootout` | `20261214-130712-2026-12-14-13-01-06.fit` | Half Length 1 min, ET length 1 min, Score tracking on, Knockout on | 2 Periods and 2 Extra Time Halves (64/5 s, 66/0 s, 68/0 s, 68/0 s; stoppage 10, 6, 8, 8 s), final score **2-2 as recorded**, Shootout 3-1 |

The Match 3 final score is 2-2, not the 1-1 of the scripted steps in `docs/testing.md`; it is kept as recorded. The four earlier `…-13-01-06.fit` uploads of that Match are partial copies taken while the simulator was still writing (CRC error at byte 16) and are not used.

### Recorded fixtures: patch

The simulator leaves some device fields empty or at placeholder values that a real watch fills in. `node tools/fit-fixtures/gen.mjs --patch` turns `raw/<name>.sim.fit` into `<name>.fit` by overwriting these bytes in place (offsets found from the definition messages; no re-encode, same length), then recomputing the header CRC and the file CRC:

| Field | Raw value | Patched value | Why |
|---|---|---|---|
| `developer_data_id.application_id` | 16 zero bytes | `d5ab6c61-a7c3-46f6-9dad-a1ecb885baae` (the `garmin/manifest.xml` id, bytes in UUID string order) | The Futbol check (design step 3) needs the manifest id; a real watch writes it |
| `file_id.serial_number` | 0 (the uint32z invalid value, so absent) | 3456789012 (fixed, made up) | `import.fitActivityId` needs a serial (`1-2988-3456789012-<time_created>`) |
| `session` and `lap` `avg_heart_rate`, `max_heart_rate` | 1 bpm | 0xFF (the uint8 invalid value, so absent) | 1 bpm is a simulator placeholder outside the Match_Record range 20..250 (`docs/match-record.md` rule `stats-range`), so the import would fail; a watch without HR data leaves the fields invalid. `totals.avgHr` and `maxHr` are null |

Everything else is byte-identical to the recording (`npm run self-test` checks this, the CRCs and the decoded values). `developer_data_id.application_version` stays 0 as recorded, so `appVersion` is `"0"`.
