# Match_Record, schema version 1

A Match_Record is one JSON document per finished Match. It is the watch outbox file, the sync payload (Wear Data Layer asset, WatchConnectivity file) and the companion's stored match (`matches/<id>.json`). A Garmin FIT file imported on a companion is mapped to the same document.

- Schema: [`shared/schema/match-record.schema.json`](../shared/schema/match-record.schema.json) (JSON Schema 2020-12).
- Fixtures: [`shared/fixtures/match-record/`](../shared/fixtures/match-record/) (see `shared/fixtures/README.md`).
- Encoding: plain UTF-8 JSON, no compression. A 2-hour Match with 1 Hz route and HR is about 350 KB.
- Core code: `MatchRecordBuilder` (final read model plus sample log), `MatchRecordCodec` (encode, decode), `MatchRecordValidator` (the rules below). The Android_Core and the Apple_Core implement all three; the Garmin App writes FIT, not Match_Records.

## Fields

All times are Unix epoch milliseconds (UTC). All durations are milliseconds.

| Key | Type | Required | Meaning |
|---|---|---|---|
| `schema` | integer | yes | Always `1` |
| `id` | string | yes | UUID of the Match (any version, either case) |
| `app` | string | yes | `wear`, `watchos`, or `garmin` (imported from a Garmin FIT file) |
| `appVersion` | string | no | Version of the app that recorded the Match; for imports, the FIT `developer_data_id.application_version` as a decimal string |
| `startEpochMs` | integer | yes | First kickoff |
| `endEpochMs` | integer | yes | End of the Match (Summary entered; for imports `start_time + total_elapsed_time`) |
| `endReason` | string or null | `wear`, `watchos`: yes, non-null. `garmin`: null or absent | `STOPPED`, `FINISHED`, `ENDED_AT_HALFTIME`, `ENDED_AT_SHOOTOUT`, `LOST` |
| `import` | object | `garmin`: yes. `wear`, `watchos`: absent or null | `{ "fitActivityId": "<manufacturer>-<product>-<serial_number>-<time_created>" }`, 1..100 chars, from the FIT `file_id` |
| `settings` | object | yes | Settings at the first kickoff: `halfLen`, `numPeriods`, `etLen`, `knockoutAtKickoff`, `scoreOn`, `position` |
| `periods` | array | yes | 1..4 Periods in order: 1st half, 2nd half, ET 1st half, ET 2nd half |
| `totals` | object | yes | Whole-Match totals |
| `score` | object | iff `settings.scoreOn` | `{ "home", "away" }` |
| `shootout` | object | only if a Shootout was played | `{ "home", "away", "kicks" }`; `home`/`away` are the Shootout Score |
| `route` | array | yes (may be empty) | `[epochMs, lat, lon, accuracyM, speedMps]` items |
| `hr` | array | yes (may be empty) | `[epochMs, bpm]` items |

**`settings`**: `halfLen` minutes 1..60; `numPeriods` always 2; `etLen` minutes 1..`halfLen`; `knockoutAtKickoff` boolean (the Garmin `knockout` setting as it was at the first kickoff); `scoreOn` boolean; `position` 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD.

**`periods[i]`**: `period` (i + 1), `kickoffEpochMs`, `endEpochMs`, `durationMs` (`playingMs` + `sidelineMs`, up to 1 s of rounding), `stoppageMs`, `playingMs`, `sidelineMs`, and the optional stats `distanceM`, `avgHr`, `maxHr`, `maxSpeedMps`. For imports, the stats come from the FIT records within the Period, because the FIT lap totals include the Break after the Period. Imported `distanceM` includes Sideline stretches: the on-pitch odometer is not in the FIT file.

**`totals`**: `playingMs`, `sidelineMs`, `elapsedMs`, and the optional stats `distanceM`, `avgHr`, `maxHr`, `maxSpeedMps`, `calories` (kcal, active + basal).

**`shootout.kicks`**: `{ "home": bool, "scored": bool }` per kick, in order. Watch records always carry it, and its scored counts equal `home` and `away`. FIT imports have no `kicks`: the FIT file holds only the Shootout Score (`pen_home`, `pen_away`).

**`route` items** `[epochMs, lat, lon, accuracyM, speedMps]`, always 5 elements:
- `lat`, `lon`: WGS 84 degrees.
- `accuracyM`: horizontal accuracy in metres, 0..50. Non-null on watch records (points worse than 50 m are dropped by the metrics adapters). Null allowed on imports only: FIT records carry no accuracy unless `gps_accuracy` is present.
- `speedMps`: the location's own speed, or null.
  - Wear: the Health Services `LocationData` speed when present; else the `SPEED` sample within 2 s of the point if the capability set offers `SPEED`; else the speed computed from this and the previous fix, as `HsMetrics` does (both fixes ≤ 50 m accuracy and at most 5 s apart); else null. The first point of a route has no previous fix, so on the emulator (no `SPEED` for `SOCCER`) its speed is null.
  - watchOS: `CLLocation.speed`, null when `speedAccuracy` < 0.
  - Import: the record's `enhanced_speed`, else null.
  - The Health Connect `SpeedRecord` samples are built from the non-null values.

**`hr` items** `[epochMs, bpm]`, bpm an integer.

**Null and absent.** An optional key whose value is null counts as absent. Optional stats are null or absent when not measured (shown as "--").

**Unknown keys** are ignored at every level, so a later writer can add keys within version 1. Fixtures use this for their `_expectRule` and `_defect` keys.

**Imported records** (`app` `garmin`) have 1 s time resolution, `endReason` null, an `import` object, possibly null `accuracyM`, and `shootout` without `kicks`. The Companion replaces a stored Match with the same `import.fitActivityId` and keeps its `id`.

## Validation rules

`MatchRecordValidator` in each Core checks these rules in number order and rejects the whole record with the **name** of the first rule that fails. The names are stable: they appear in reject messages, logs and the invalid fixtures' `_expectRule` keys. Never renumber or rename a rule; add new rules at the end.

"Schema" rules are also expressed in the JSON Schema (the node carries `"$comment": "rule: <name>"`). "Cross-field" rules compare values the schema cannot compare; "decoding" rules apply to the bytes before parsing. Every rule except the decoding rules has one invalid fixture `invalid-<name>.json`, which is a valid fixture with exactly one defect.

| # | Name | Kind | Rule |
|---|---|---|---|
| 1 | `size` | decoding | The file is at most 4 MiB (4,194,304 bytes) |
| 2 | `json` | decoding | The bytes are UTF-8 and parse as one JSON object |
| 3 | `schema` | schema | `schema` is the integer 1 |
| 4 | `id` | schema | `id` is a UUID string `8-4-4-4-12` hex digits |
| 5 | `app` | schema | `app` is `wear`, `watchos` or `garmin` |
| 6 | `app-version` | schema | `appVersion`, when present, is a string of 1..64 chars |
| 7 | `start-epoch` | schema | `startEpochMs` is an integer in 2020-01-01..2100-01-01 (1,577,836,800,000..4,102,444,800,000) |
| 8 | `end-epoch` | schema | `endEpochMs` is an integer in the same range |
| 9 | `end-after-start` | cross-field | `endEpochMs` ≥ `startEpochMs` |
| 10 | `match-length` | cross-field | `endEpochMs` − `startEpochMs` ≤ 6 h (21,600,000 ms) |
| 11 | `end-reason` | schema | `endReason` is one of the five values or null; for `wear` and `watchos` it is required and non-null |
| 12 | `end-reason-import` | schema | For `garmin`, `endReason` is null or absent |
| 13 | `import-id` | schema | `import`, when present, is an object with `fitActivityId` a string of 1..100 chars; for `garmin` it is required |
| 14 | `import-forbidden` | schema | For `wear` and `watchos`, `import` is null or absent |
| 15 | `settings` | schema | `settings` has all six keys: `halfLen` integer 1..60, `numPeriods` 2, `etLen` integer 1..60, `knockoutAtKickoff` and `scoreOn` booleans, `position` integer 0..4 |
| 16 | `settings-et-len` | cross-field | `settings.etLen` ≤ `settings.halfLen` |
| 17 | `periods` | schema | `periods` is an array of 1..4 objects, each with `period`, `kickoffEpochMs`, `endEpochMs` (integers in the range of rule 7), `durationMs`, `stoppageMs`, `playingMs`, `sidelineMs` (integers ≥ 0) |
| 18 | `period-number` | schema | `periods[i].period` = i + 1 |
| 19 | `period-duration` | schema | Each `durationMs` ≤ 6 h (21,600,000) |
| 20 | `period-stoppage` | cross-field | Each `stoppageMs` ≤ `durationMs` |
| 21 | `period-split` | cross-field | Each `playingMs` + `sidelineMs` ≤ `durationMs` + 1000 |
| 22 | `period-order` | cross-field | The Periods lie within the Match and do not overlap: `startEpochMs` ≤ `kickoffEpochMs`₁; for each Period `kickoffEpochMs` ≤ `endEpochMs`; `endEpochMs`ᵢ ≤ `kickoffEpochMs`ᵢ₊₁; last `endEpochMs` ≤ the Match `endEpochMs` |
| 23 | `totals` | schema | `totals` is an object with `playingMs`, `sidelineMs`, `elapsedMs` integers ≥ 0 |
| 24 | `stats-range` | schema | In every Period and in `totals`, when non-null: `distanceM` number 0..50,000; `avgHr`, `maxHr` integers 20..250; `maxSpeedMps` number 0..15; `totals.calories` number 0..10,000 |
| 25 | `stats-hr-order` | cross-field | In every Period and in `totals`, when both are non-null: `avgHr` ≤ `maxHr` |
| 26 | `score` | schema | `score`, when present, is an object with `home` and `away` integers 0..255 |
| 27 | `score-presence` | schema | `score` is present iff `settings.scoreOn` is true |
| 28 | `shootout` | schema | `shootout`, when present, is an object with `home` and `away` integers 0..30 and optional `kicks`, an array of `{ "home": bool, "scored": bool }` |
| 29 | `shootout-kicks-max` | schema | `kicks` has at most 30 kicks with `home` true and at most 30 with `home` false |
| 30 | `shootout-kicks-required` | schema | For `wear` and `watchos`, a present `shootout` has a non-null `kicks` array |
| 31 | `shootout-kicks-count` | cross-field | When `kicks` is present, the number of kicks with `home` true and `scored` true equals `shootout.home`, and with `home` false and `scored` true equals `shootout.away` |
| 32 | `route` | schema | `route` is an array of at most 30,000 items |
| 33 | `route-item` | schema | Each `route` item is an array of exactly 5 elements: integer, number, number, number or null, number or null |
| 34 | `route-lat-lon` | schema | `lat` −90..90 and `lon` −180..180 |
| 35 | `route-accuracy` | schema | A non-null `accuracyM` is 0..50 |
| 36 | `route-accuracy-null` | schema | For `wear` and `watchos`, `accuracyM` is not null |
| 37 | `route-speed` | schema | A non-null `speedMps` is 0..15 |
| 38 | `route-time` | cross-field | Each `route` time is within `startEpochMs`..`endEpochMs` (inclusive) and not less than the previous item's |
| 39 | `hr` | schema | `hr` is an array of at most 30,000 items |
| 40 | `hr-item` | schema | Each `hr` item is an array of exactly 2 integers, bpm 20..250 |
| 41 | `hr-time` | cross-field | Each `hr` time is within `startEpochMs`..`endEpochMs` (inclusive) and not less than the previous item's |

Notes on the rules:

- A missing required top-level key fails the rule named after that key (`totals` missing → `totals`; `route` missing → `route`). A missing `endReason` on a watch record fails `end-reason`.
- One defect can break later rules too (an end before the start also puts the Periods outside the Match). The reported rule is the first in number order, and that is the rule each invalid fixture names.
- The decoding rules have no fixture file. Tests build a `size` case by padding a valid fixture with an unknown key past 4 MiB, and a `json` case by truncating a valid fixture; a committed 4 MiB file and a file that does not parse (and so cannot carry `_expectRule`) are not useful in the repo.
- Rule 30 does not reject `kicks` on an import. `FitImportMapper` never writes it, and a present `kicks` on an import is still checked by rules 29 and 31.

On failure the companion stores nothing, sends the reject message with the rule name to the watch (sync) or shows "Import failed" (FIT import), and logs a warning with the rule name.
