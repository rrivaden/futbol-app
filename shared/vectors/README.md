# Behaviour_Vectors

A Behaviour_Vector is a JSON description of one piece of Futbol behaviour: a scripted Match or a table of inputs, plus the values a Core must produce for it. This directory holds the vectors and their schema, `vector.schema.json` (JSON Schema draft 2020-12). The vectors keep the three Cores in step without sharing source (Requirement 11):

- the Garmin core in `garmin/source/core`, which is the Reference_Core,
- the Android_Core (Kotlin, `android/core`),
- the Apple_Core (Swift, `apple/FutbolCore`).

The format is defined in `.kiro/specs/multi-platform-watch-apps/design.md`, section "Behaviour_Vector format". This README summarises it and records the details the schema adds.

## Where expected values come from

Expected values come from the Garmin core, never from the Android_Core or the Apple_Core (Requirement 11.2). A vector that targets `garmin` must pass on the Garmin core, through its generated Monkey C test, before a new Core is required to pass it. If a new Core disagrees with such a vector, the new Core is wrong. Change a Garmin-targeted vector only when the Garmin behaviour itself changes, and land that change in the Garmin core first.

How the expected values in a Garmin-targeted vector were captured (first done for `regulation.json`, task 2.4):

1. Write the steps with every expected value set to a schema-valid placeholder that cannot be right (for example `77`, `7777.0`, or the wrong enum).
2. Run `scripts/vectors.sh gen`, then build a throwaway single-batch test `.prg` from the generated `garmin/test/Vec<Name>Test.mc` plus `Fakes.mc` and `Prng.mc`, with each step's `if (!ok) { return false; }` replaced by `ok = true;` so every check runs. Run it in the simulator container (`run_prg_in_sim` in `scripts/build.sh`).
3. Each `chkEq` failure logs `<id> step <n> <what>: expected <placeholder>, got <actual>`. Copy each actual value into the vector. Enum values log as their ordinal; translate them with the enum order in `MatchState.mc` and `Periods.mc`.
4. Regenerate, rerun the probe until it passes with no logged errors, delete the probe, and run `scripts/build.sh run-tests-batched`.

`tools/vectorgen/capture.sh <vector.json>` does steps 2 and 3 for one vector file:
```sh
tools/vectorgen/capture.sh shared/vectors/sideline.json
```
It generates the file's test into `bin/vectors/capture/<name>/` (never into `garmin/test`), turns each step's early `return false;` into `ok = true;`, builds it with `Fakes.mc` and `Prng.mc`, runs it in the simulator container and prints one line per mismatch, `<id> step <n> <what>: expected <X> got <Y>   -> <JSON value>`. Enum ordinals are already translated to names. It also writes `bin/vectors/capture/<name>.suggested.json`, the vector with every mismatching expected value replaced by the actual one. It never writes into `shared/vectors`: review the suggestion (written in the compact one-line-per-step layout, which may differ from yours) and copy it over yourself. Lines marked `MANUAL` (`periodStats.size`, or `pens` expected `null` when there is a Shootout) need a hand edit, and a wrong `periodStats.size` stops that vector's checks at that step, so run the tool again after fixing it. The simulator's PASSED line means nothing here, because the probe never fails a step. The probe sources and `.prg` are deleted on exit; the run log stays at `bin/vectors/capture/<name>.run.log`. A vector is done when `capture.sh` reports `0 mismatch(es)`. Table kinds work the same way: their lines read `<id> case <n> <what>: ...` and the suggestion replaces the case's `expect` value (or an `ops[i].returns` for `shootout`); `InputPolicy.Action`, `Periods` and `Shootout.Winner` ordinals are translated to names. For `settingsLoad` and `settingsSet`, `writes` and `store <key>` lines are `MANUAL`.

Vectors for behaviour that exists only in the new Cores leave `garmin` out of `targets` (Requirement 11.5). These are presenter texts (`present`), Match_Journal replay, the "Recording ended by the watch" path (`recorderLost`, `recorderFails`, end reason `LOST`), Max HR (`maxHr`, `fromMaxHr`), and the decision 3 C kinds `settingsPush`, `liveStatus` and `heatMap`. Their expected values come from the design's rules and the Garmin UI texts. The `fromMaxHr` cases in `periods-format.json` (vector `hr-zones-max-hr-01`, Max HR 100, 185 and 230, targets `android` and `apple`) are the documented exception for Max HR: the Garmin core has no Max HR, so their bounds and zones are derived from the formula in design Property 5, `[(50m+50)/100, (60m+50)/100, (70m+50)/100, (80m+50)/100, (90m+50)/100, m]` with integer division, and `zoneFor` on those bounds follows the Garmin rule pinned by `hr-zones-01`. The vector's title says so. The Garmin-targeted `hrZones` cases (`hr-zones-01`, profile zone arrays) come from the Garmin core as usual. Fixture-sized `heatMap` cases are the one exception: they are recorded once from the Android_Core, reviewed by hand, and from then on both Cores must match them exactly. A later mismatch is a failure. Do not record the case again.

## How vectors are run

| Core | Runner | Task |
|---|---|---|
| Garmin | `tools/vectorgen/gen.mjs` validates every file against the schema with `ajv`, skips vectors without `garmin` in `targets`, and writes one generated test file per vector file, `garmin/test/Vec<Name>Test.mc` (git-ignored). `scripts/build.sh test`, `run-tests` and `run-tests-batched` run `scripts/vectors.sh gen` first. | 2.2, 2.3 |
| Android | The JUnit Vector_Runner in the Android_Core reads every vector that targets `android` from this directory at test time (system property `futbol.shared`). It creates one dynamic test per vector. | 4.5 |
| Apple | The XCTest Vector_Runner in the Apple_Core reads every vector that targets `apple` from this directory at test time (`#filePath`, override `FUTBOL_SHARED_DIR`). | 7.4 |

`scripts/vectors.sh check` validates every vector file against the schema.

Runners never copy vectors by hand and never skip one silently. Each runner fails a malformed vector and names the file and the JSON pointer of the problem (Requirement 11.6). Runners also enforce these rules, which JSON Schema cannot express:

- `t` never decreases within a vector (within a case, for `present` and `liveStatus`).
- Vector ids are unique across all files.
- An `expect` or `final` key the Core cannot read fails the vector. It is never ignored.
- A `heatMap` `record` path must exist under `shared/`.

## File and naming rules

- Each `*.json` file in this directory, apart from `vector.schema.json`, holds one vector object or a non-empty array of vectors.
- File names are lower-case kebab-case, for example `end-paths.json`. The Garmin generator turns the file name into PascalCase for the test file and module, so `end-paths.json` becomes `VecEndPathsTest.mc` with module `VecEndPaths`. No handwritten Garmin test may use the `Vec` prefix.
- `id` is lower-case kebab-case (`^[a-z0-9]+(-[a-z0-9]+)*$`, at most 80 characters) and is unique across all files. Prefer `<topic>-<nn>`, for example `ko-et-shootout-01`.
- `title` says in one line what the vector proves.
- `targets` is a non-empty set of `garmin`, `android` and `apple`.

## Format summary

Every vector has `id`, `title`, `targets` and `kind`. Unknown keys fail everywhere: at the top level, in steps, in `expect`, `final` and cases.

### `match` vectors

```json
{
  "id": "goal-01", "title": "A home goal in the first half", "targets": ["garmin", "android", "apple"],
  "kind": "match",
  "store": { "halfLen": 45, "scoreOn": true },
  "steps": [
    { "t": 0, "metrics": { "distanceM": 0.0, "hr": 120, "speedMps": 0.0 } },
    { "t": 0, "do": "button" },
    { "t": 61000, "do": "goal", "home": true, "expect": { "home": 1, "away": 0, "alerts": { "goalTick": 1 } } }
  ],
  "final": { "state": "PLAYING", "recorder": ["create", "start"] }
}
```

- `store` seeds the KeyValueStore before the controller is created. Keys: `halfLen`, `numPeriods`, `position`, `scoreOn`, `remindOff`, `clockDown`, `etLen`, `knockout`, `maxHr`. A value may have the wrong type on purpose, to test the rule that a stored value of the wrong type loads as the default. Write a Float as `{ "float": 15.0 }`, because parsed JSON cannot tell `15.0` from `15`. `null` means the key is absent.
- `steps` (at least one). `t` is the absolute fake time in ms (0..2^31−1), monotonic within the vector. A step sets the time, then the metrics (if any), then runs `do`, then checks `expect`. A step has at least one of `metrics`, `do` and `expect`, and may carry a `note`.
- `metrics`: the FakeMetrics / MetricsSnapshot fields `nullInfo`, `distanceM`, `hr`, `avgHr`, `maxHr`, `speedMps`, `maxSpeedMps`, `calories`, `gpsQuality`, `hrSensorOk`. Omitted fields keep their previous value, and `null` means no data.
- `do` (Core method in brackets where the name differs): `button` (`onButton`), `resumeTap`, `stopTap`, `endHalfConfirmed`, `endMatchConfirmed`, `fullTimeEndMatch`, `extraTime`, `penalties`, `kick` (`home`, `scored`), `undoKick`, `endShootoutConfirmed`, `summaryDone`, `save`, `discardConfirmed`, `resume`, `goal` (`home`), `undoGoal`, `lock` (`on`), `setting` (`key`, `value`; calls the matching `apply*`; keys `halfLen`, `etLen`, `knockout`, `numPeriods`, `position`, `scoreOn`, `clockDown`), `tick`, `appExit`. The new Cores also have `recorderLost` and `recorderFails` (the next `create`, `save` or `discard` call returns false), and for Match_Journal recovery (`journal.json`): `restore` (a process restart: new recorder, metrics, GPS, alert and logger fakes and a new controller built by `restore(entries, now)` from the `FakeJournal` entries at the step's `t`; store, time and journal survive, live metric values carry over; returns a Boolean), `endRecovered` (returns a Boolean) and `journalFails` (the next `JournalPort.append` returns false). A match vector may also carry a top-level `journal`, the entries seeded into `FakeJournal` before the first step, each `{t, do, args, m, stats, settings, epochMs}` with the vector names (`args`: `home`, `scored`, `on`, `key`, `value`; `stats` on the Period-close entry; `settings` and `epochMs` on the kickoff entry). The `journal` expect key lists the `do` names of the entries now in `FakeJournal` (`[]` = empty). All of these are rejected in a vector that targets `garmin` (the Garmin core has no journal). Arguments are required with their `do` and rejected anywhere else.
- `expect` and `final` keys (all optional, at least one, only the listed keys are checked): `state`, `period`, `endReason`, `clockMs`, `stoppageMs`, `periodPlayingMs`, `totalPlayingMs`, `periodSidelineMs`, `totalSidelineMs`, `halftimeMs`, `summaryElapsedMs`, `alertCount`, `decidedCount`, `home`, `away`, `pens` (`{home, away}` plus optional `homeKicks`, `awayKicks`, or `null`), `locked`, `endHalfDue`, `isLastPeriod`, `offersExtraTime`, `breakKind`, `returns` (the result of this step's call, so it needs a `do`), `gps` (`on`/`off`), `alerts` (counts of `endOfHalf`, `goalTick`, `shootoutDecided`, `sidelineOn`, `sidelineOff`), `recorder` (the lifecycle subsequence of `create`, `start`, `stop`, `addLap`, `save`, `discard`), `facts` (Garmin: the last values written to the FakeRecorder fields; new Cores: the last `MatchFacts`; keys `halfLen`, `numPeriods`, `position`, `home`, `away`, `etLen`, `penHome`, `penAway`), and `periodStats`. `periodStats` is the full list in Period order, so its length is checked. Within each item only the listed fields are compared, and `period` is required.
- Enums use the Garmin names. States: `PRE_MATCH`, `PLAYING`, `PAUSED`, `HALFTIME`, `SUMMARY`, `SAVE_MENU`, `FULL_TIME`, `SHOOTOUT`. End reasons: `STOPPED`, `FINISHED`, `ENDED_AT_HALFTIME`, `ENDED_AT_SHOOTOUT`, `LOST` (new Cores only), or `null`. Break kinds: `BREAK_HALF_TIME`, `BREAK_ET`, `BREAK_ET_HALF_TIME`, `BREAK_FULL_TIME`.

### Table kinds

Table kinds have no `store`, `steps` or `final`. They have a non-empty `cases` array, and every case may carry a `note`.

| Kind | Case fields | Targets |
|---|---|---|
| `tap` | `state`, `locked`, `page`, `x`, `y`, `w`, `h`, `scoreOn` → `expect`: `InputPolicy.Action` name | any |
| `swipe` | `locked`, `dir` (`up`/`right`/`down`/`left`), `page`, `pageCount` → `expect`: page | any |
| `back` | `locked`, `state` → `expect`: swallowed | any |
| `consumesUnmapped` | `state` → `expect` | any |
| `periods` | `p`, `n`, plus `halfMin` and `etMin` when `lengthMin` is expected → `expect`: any of `kind`, `label`, `isEt`, `isLastRegulation`, `isLastEt`, `lengthMin`, `breakKind`, `endKind` | any |
| `format` | `fn` (`mmss`, `displayClockMs`, `isCountingDown`, `plusMmss`, `metric`), `args` (typed per `fn`) → `expect` | any |
| `scoreLine` | `home`, `away`, `penHome`, `penAway` (each nullable) → `expect`: string or `null` | any |
| `units` | `fn` (`distance`/`speed`), `value`, `units` (`metric`/`statute`), optional `tol` → `expect` | any |
| `hrZones` | either `zones` (a `zoneFor` input, possibly invalid) or `maxHr` (`fromMaxHr`, new Cores only); `hr` when `expect.zone` is given → `expect`: `zones` (needs `maxHr`) and/or `zone` | any; `maxHr` not with `garmin` |
| `settingsLoad` | `store` → `expect`: settings values, optional `writes` (exact store writes; `{}` = none) | any; `maxHr` not with `garmin`, `remindOff` only with `garmin` |
| `settingsSet` | optional `store`, `key`, `value`, `minAllowed` (only and always for `numPeriods`) → `expect`: `returns`, optional `values`, `writes` | as `settingsLoad` |
| `shootout` | `ops` (`{op: "add", home, scored}` or `{op: "undo"}`, each with an optional `returns`) → `expect`: any of `home`, `away`, `homeKicks`, `awayKicks`, `size`, `decided`, `winner` | any |
| `present` | optional `store`, optional `steps` (match steps), `model` (presenter name), optional `args` → `expect`: model fields (see below) | `android`, `apple` (`HealthNotes`: `android`) |
| `settingsPush` | `channel` (`push`/`report`), the message as exactly one of `json` (UTF-8 text) or `base64` (raw bytes) → `expect`: `decoded` or the failing codec `rule`; for a push that decodes, optionally `store` and `watchChanged`, with `apply` → `values` after `PendingSettings.apply`, `ignored` keys, `writes` | `android`, `apple` |
| `liveStatus` | optional `store`, `steps`: match steps that may also carry `lease` (`open`/`close`), `expectSend` (the `LiveScheduler` decision at `t`, after `do` and `lease`), `expectStatus` (Live_Status fields, needs `expectSend: true`) and `expectAbsent` (`home`/`away` absent) | `android`, `apple` |
| `heatMap` | `record` (path relative to `shared/`, under `fixtures/match-record/` or `fixtures/fit/`), `selection` (`"whole"` or a Period 1..4) → `expect`: `{noRoute: true}` or `theta` (`cos`, `sin` fixed point, scale 10^9), `frame` (`uMin`, `vMin`, `width`, `height` in cm), `max`, `counts` (16 rows along v, row 0 at `vMin`, each with 24 columns along u, column 0 at `uMin`) | `android`, `apple` |

#### `present` cases

A `present` case pins one presenter model (design "Presenters") for one controller state:

```json
{ "store": { "halfLen": 1 }, "steps": [ { "t": 0, "do": "button" }, { "t": 30000, "do": "tick" } ],
  "model": "DataPageModel", "args": { "page": 0 }, "expect": { "periodLabel": "1H", "clockText": "00:30" } }
```

- The state comes from a short match script: `store` seeds the settings, then `steps` run exactly as in a `match` vector (same `do`, `metrics` and step `expect` vocabulary, `t` monotonic within the case). Without `steps` the controller is new, in `PRE_MATCH` (enough for the Settings menus and the Pre-Match screen).
- `model`: `PreMatchModel`, `DataPageModel`, `SidelineModel`, `BreakModel`, `ShootoutModel`, `SummaryModel`, `MenuModel`, `ActionBarModel`, `HealthNotes` (Android only). `OverlayEvents` and `LiveViewModel` are reserved; a runner without an executor for them fails the vector.
- `args`: `page` (required for `DataPageModel`, 0 or 1, and `SummaryModel`, the page index, 0 = totals), `menu` (required for `MenuModel`: `matchMenu`, `halfPrompt`, `fullTimeDecision`, `saveMenu`, `settings`, `halfLengthChoices`, `etLengthChoices`, `positionChoices`), `distUnits` and `speedUnits` (`metric`/`statute`), `zones` (the six HR zone limits for the Data Page zone colour), `unsyncedCount` (Pre-Match). An arg the model does not use fails the vector.
- `expect` names model fields (the property names of the Android_Core models, which the Apple_Core uses as well). Only the given fields are compared. Texts are exact, enums compare by name (`"ZONE_3"`, `"BREAK_HALF_TIME"`, `"OK"`), Doubles within 0.001. A nested object compares only its given keys; its reserved key `type` is the variant name (`TotalsPage`, `PeriodPage`, `Scoreboard`, `FullTime`, `ScoreLine`). An array compares every item and the length. `{"size": n, "<index>": item}` compares a list's length and only the given items. `{"isNull": true}` alone means the builder returns no model (a menu that does not exist in that state, no Action_Bar in `SAVE_MENU`). A field the model does not have fails the vector. `HealthNotes` takes only `expect.text`, the notes of the Match_Record built from the controller in Summary.
- Texts come from the Garmin UI code paths and `strings.xml`, plus design "Strings" list (c) for new texts; each vector's title cites the `.mc` file and lines.

`format` `metric` follows the Garmin `Lang.Double.format` (C `printf`) rounding: an exact binary tie rounds half to even (`1.25` with 1 decimal gives `"1.2"`, `2.5` with 0 gives `"2"`), while a value just above the tie in binary rounds up (`12.345` as a 32-bit Float gives `"12.35"`). Kotlin `String.format` rounds half up, so the Android_Core cannot use it as is. Swift `String(format:)` uses `printf`. `format-01` pins these cases.
Floating-point expectations (`units`, `periodStats.distanceM` and `maxSpeedMps`, Live_Status `distanceM`) are compared with an absolute tolerance of `tol` when the case gives one, else 0.001. Every other value is compared exactly.

## Validating by hand

Use `scripts/vectors.sh check` (task 2.2). To check the schema itself or a single file without it:

```sh
npx --yes ajv-cli@5 compile -s shared/vectors/vector.schema.json --spec=draft2020 --strict=true
npx --yes ajv-cli@5 validate -s shared/vectors/vector.schema.json --spec=draft2020 --strict=true -d shared/vectors/regulation.json
```
