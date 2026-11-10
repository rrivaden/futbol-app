# Extra Time and Penalties Design

## Overview

This feature adds knockout-match support to the Futbol watch app: two Extra Time halves (Periods 3 and 4) and a penalty Shootout, both behind a new "Knockout match" setting that is off by default. Terminology follows `requirements.md` in this directory, `.kiro/specs/futbol-activity-tracker/` and `.kiro/specs/match-clock-and-labels-fix/`.

The design keeps the existing architecture: every decision lives in `source/core` and is testable with the fakes in `test/Fakes.mc`; views and delegates stay thin. The main changes are:

| Area | Change in one line |
|------|--------------------|
| States | Two new `MatchState.Id` values: `FULL_TIME` (the Full-Time Decision and its "FULL TIME" Break screen) and `SHOOTOUT`. The ET Break and ET Halftime reuse `HALFTIME`, with the Break kind derived from the Period number. |
| Period rules | New core module `Periods`: Period kind, the one Period-naming function, compact labels, Period Length (Half Length or ET Length), Break kind and end-of-half text kind. |
| Controller | `onEndHalfConfirmed` gets a third outcome (`FULL_TIME`). New intents: choose Extra time, choose Penalties, End match from `FULL_TIME`, record Kick, Undo kick, End shootout. Every Half Length read for match logic becomes a Period Length read. |
| Shootout | New pure core class `Shootout`: Kick list, cap 30 per team, undo, scores, the Decided Shootout rule and the winner. |
| Input | `InputPolicy.onTap` maps the four Shootout quadrants to four new Kick actions; lock still gives `NONE`. |
| Settings | `SettingsModel` gains `etLen` (1..Half Length, default 15 capped to the Half Length and saved when capped at load; a lower Half Length lowers and saves it) and `knockout` (Boolean, default off). Settings menu gains "ET length" (Menu2 list) and the "Knockout match" toggle. |
| FIT | Session fields `et_length` (id 7), `pen_home` (id 8), `pen_away` (id 9), created only when Knockout At Kickoff is on. 255 means "not played". `num_periods` stays 2. One lap per Period played. |
| UI | `HalftimeView` draws all four Break kinds. New `ShootoutView`, `ShootoutDelegate`, `FullTimeDecisionDelegate`, `EndShootoutConfirmDelegate`. Match Menu, Summary, Settings, Toast and Renderer updated. |
| Tools | `tools/fit-check/check.mjs` and `tools/match-report/report.mjs` decode and show the new fields and ET laps, and accept files without them. |

With Knockout off, the controller makes exactly the same port calls in the same order as today, the FIT File has the same fields, laps and values, and no screen changes except the Settings menu items. This is Property 9.

### Research notes

- **FIT uint8 invalid value.** In the FIT protocol the invalid value of base type `uint8` is `0xFF` (255). Decoders such as `@garmin/fitsdk` may report a 255 developer-field value as invalid or drop it. The design uses 255 as the "not played" Shootout value, so a decoder that drops it and a decoder that keeps it both read "no Shootout", while a 0–0 Shootout stays 0 and 0. FIT_Check and Match_Report treat 255, `null` and a missing value the same way (Req 8.6). The field description is still present, which is how the tools tell "Knockout At Kickoff on, no Shootout" from "fields absent".
- **FitContributor field creation.** The base design already creates every field before `session.start()` (Assumption 4 of `futbol-activity-tracker/design.md`). The confirmed requirement to create the new fields only at kickoff keeps that rule, so no field is ever created on a running Session.
- **Glyphs.** The vivoactive3m system fonts cover ASCII and Latin-1 only, so "✓", "✗" and the en dash "–" in the requirement examples are not available as text. The Shootout Screen draws the tick and cross as lines (`Renderer.tick`, `Renderer.cross`), and every score string uses "-" as the existing code does (`home + "-" + away` in `MatchMenu.mc`). Example texts in this document use "-".
- **Number of Periods.** `FutbolApp.onStart` forces Number of Periods to 2 and the Settings menu does not offer it (header of `SettingsMenu.mc`). The core still supports 1..4. The design writes rules in terms of `n = numPeriods()` so they stay correct for any `n`, and blocks Number of Periods changes once Extra Time or the Shootout is reached.

## Architecture

### Layers

```mermaid
flowchart TB
    subgraph UI["source/ui (WatchUi, Graphics)"]
        VR[ViewRouter]
        HV[HalftimeView<br/>4 Break kinds]
        SV[ShootoutView + ShootoutDelegate]
        FT[FullTimeDecisionDelegate]
        MM[MatchMenu / HalfPromptDelegate]
        SUM[SummaryView]
        SET[SettingsMenu]
        TO[Toast]
        RE[Renderer.periodName / endHalfLabel]
    end
    subgraph CORE["source/core (pure)"]
        MC[MatchController]
        MS[MatchState]
        PE[Periods - new]
        SH[Shootout - new]
        IP[InputPolicy]
        SM[SettingsModel]
        FS[FitSchema]
        FMT[Format]
    end
    subgraph PLAT["source/platform"]
        REC[SessionRecorder]
        AL[Alerts]
        GPS[GpsControl]
    end
    UI --> CORE
    MC --> PE
    MC --> SH
    MC --> MS
    MC --> SM
    RE --> PE
    MC -->|RecorderPort, AlertPort, GpsPort| PLAT
    REC --> FS
```

`Periods` and `Shootout` import only `Toybox.Lang`. `MatchController` stays the only caller of the ports.

### State machine

New states are appended to `MatchState.Id` so the existing numeric values do not shift: `enum Id { PRE_MATCH, PLAYING, PAUSED, HALFTIME, SUMMARY, SAVE_MENU, FULL_TIME, SHOOTOUT }`.

```mermaid
stateDiagram-v2
    [*] --> PRE_MATCH
    PRE_MATCH --> PLAYING: button (kickoff, captures Knockout At Kickoff)
    PLAYING --> PAUSED: button
    PAUSED --> PLAYING: button / Resume tap
    PAUSED --> SUMMARY: Stop tap (STOPPED)

    PLAYING --> HALFTIME: End half, p < n (Halftime)\nor p = n+1 (ET Halftime)
    PAUSED --> HALFTIME: End half (same)
    PLAYING --> SUMMARY: End half, p = n, Knockout off (FINISHED, as today)
    PAUSED --> SUMMARY: (same)
    PLAYING --> FULL_TIME: End half, p = n and Knockout on,\nor p = n+2
    PAUSED --> FULL_TIME: (same)

    FULL_TIME --> SUMMARY: End match (FINISHED)
    FULL_TIME --> HALFTIME: Extra time (only p = n) -> ET Break
    FULL_TIME --> SHOOTOUT: Penalties

    HALFTIME --> PLAYING: button (next Period)
    HALFTIME --> SUMMARY: End match confirmed (ENDED_AT_HALFTIME)

    SHOOTOUT --> SHOOTOUT: Kick / Undo kick
    SHOOTOUT --> SUMMARY: End shootout confirmed (ENDED_AT_SHOOTOUT)

    SUMMARY --> SAVE_MENU: button / back
    SAVE_MENU --> PLAYING: Resume (STOPPED; FINISHED reopens last Period)
    SAVE_MENU --> HALFTIME: Resume (ENDED_AT_HALFTIME)
    SAVE_MENU --> SHOOTOUT: Resume (ENDED_AT_SHOOTOUT)
    SAVE_MENU --> PRE_MATCH: Save / Discard
```

`p` is the current Period and `n` is Number of Periods (2). The `HALFTIME` state has three Break kinds, derived by `Periods.breakKind(p, n)` from the last completed Period `p`:

| `p` in HALFTIME | Break kind | Title | Hint |
|---|---|---|---|
| `p < n` | `BREAK_HALF_TIME` | "HALF TIME" | "Press for 2nd half" |
| `p == n` | `BREAK_ET` (ET Break) | "EXTRA TIME" | "Press for 1st ET half" |
| `p == n + 1` | `BREAK_ET_HALF_TIME` (ET Halftime) | "ET HALF TIME" | "Press for 2nd ET half" |

`FULL_TIME` uses a fourth kind, `BREAK_FULL_TIME`: title "FULL TIME", hint "Press for options".

**Why reuse HALFTIME for the ET Breaks.** The ET Break and ET Halftime behave exactly like Halftime: the Session timer is stopped, GPS is off, the lap stays open until the next kickoff, the button starts the next Period, the Match Menu offers End match, and Resume after End match returns to the Break. Reusing the state reuses `_nextPeriod`, `onEndMatchConfirmed`, the `ENDED_AT_HALFTIME` Resume path, `halftimeMs()` and the lock and back rules with no new transitions. `p == n` can only be in HALFTIME after "Extra time" was chosen, because a Knockout-off end of Period `n` goes to SUMMARY and a Knockout-on end goes to FULL_TIME. That holds as long as `n` cannot change once Period `n` has ended, which `applyNumPeriods` now guarantees (see Components).

**Why a separate FULL_TIME state.** The Full-Time Decision has different items, a different button meaning ("reopen the Decision") and different Resume semantics ("End match" here is FINISHED, which reopens the last Period). Folding it into HALFTIME would turn every HALFTIME rule into a two-way branch. A separate state keeps `MatchState.allows` a flat table.

**Why a separate SHOOTOUT state.** The Shootout has its own tap mapping, its own Match Menu and its own end path, and no Period runs.

### Lap and Session timer timeline (2 × 45 + 2 × 15 + Shootout)

```mermaid
sequenceDiagram
    participant C as MatchController
    participant R as RecorderPort
    Note over C: Kickoff: create(spec with knockoutFields), start()
    C->>R: setLapFields(1, s1), stop()   (End 1st half -> HALFTIME)
    C->>R: setLapFields(1, s1), addLap(), start()   (kickoff P2)
    C->>R: stop(), setLapFields(2, s2)   (End 2nd half -> FULL_TIME, lap 2 open)
    Note over C: Extra time -> HALFTIME (ET Break), no port call
    C->>R: setLapFields(2, s2), addLap(), start()   (kickoff P3)
    C->>R: setLapFields(3, s3), stop()   (End 1st ET half -> HALFTIME)
    C->>R: setLapFields(3, s3), addLap(), start()   (kickoff P4)
    C->>R: stop(), setLapFields(4, s4)   (End 2nd ET half -> FULL_TIME, lap 4 open)
    Note over C: Penalties -> SHOOTOUT, Kicks: no recorder call
    C->>R: setKnockoutFields(15, 4, 3)   (End shootout)
    C->>R: setLapFields(4, s4), setSessionFields(...), setKnockoutFields(15, 4, 3), save()
    Note over R: save() closes lap 4: 4 laps for 4 Periods
```

The Shootout is not a lap. Lap 4's elapsed time includes the FULL_TIME and Shootout time, and its timer time does not, in the same way that a lap's elapsed time already includes Halftime.

## Components and Interfaces

### `Periods` (core, new module, `source/core/Periods.mc`)

One module holds every Period rule, so the controller, the UI and the tests share one source.

```monkeyc
module Periods {
    // Period kinds for names. Regulation keeps today's naming rules.
    enum Kind { HALF_1, HALF_2, PERIOD_N, ET_1, ET_2 }
    // Break kinds (HalftimeView title and hint).
    enum BreakKind { BREAK_HALF_TIME, BREAK_ET, BREAK_ET_HALF_TIME, BREAK_FULL_TIME }
    // End-of-half text kinds (banner and button prompt).
    enum EndKind { END_HALF_TIME, END_FULL_TIME, END_ET_HALF_TIME, END_OF_ET }

    function isEt(p as Number, n as Number) as Boolean            // p > n
    function isLastRegulation(p as Number, n as Number) as Boolean // p == n
    function isLastEt(p as Number, n as Number) as Boolean         // p == n + 2

    // The one Period-naming function (Req 4.8):
    //   p == n + 1 -> ET_1;  p == n + 2 -> ET_2;
    //   n <= 2 and p == 1 -> HALF_1;  n <= 2 and p == 2 -> HALF_2;
    //   otherwise PERIOD_N.
    function kind(p as Number, n as Number) as Kind

    // Compact Data Page label (Req 4.2): "1H"/"2H" (n <= 2), "P1".."P4"
    // (n > 2), "ET1"/"ET2" for ET Halves. Replaces Format.periodLabel.
    function label(p as Number, n as Number) as String

    // Period Length in minutes (Req 2.5): ET Length for an ET Half,
    // Half Length otherwise.
    function lengthMin(p as Number, n as Number, halfMin as Number, etMin as Number) as Number

    // Break kind for HALFTIME after Period p: p < n -> BREAK_HALF_TIME,
    // p == n -> BREAK_ET, p >= n + 1 -> BREAK_ET_HALF_TIME.
    function breakKind(p as Number, n as Number) as BreakKind

    // Banner / prompt text kind for Period p (Req 4.3 - 4.7, 11.3):
    //   p < n -> END_HALF_TIME; p == n -> END_FULL_TIME (whatever Knockout);
    //   p == n + 1 -> END_ET_HALF_TIME; p >= n + 2 -> END_OF_ET.
    function endKind(p as Number, n as Number) as EndKind
}
```

`Format.periodLabel` is removed and its callers (`DataPageView`, `PausedView`) call `Periods.label`. For `p <= n` `Periods.label` returns exactly what `Format.periodLabel` returned (Property 2). `MatchState.isLastPeriod(p, n)` delegates to `Periods.isLastRegulation(p, n)`. For the inputs it is called with today (`p <= n`), `p >= n` and `p == n` give the same result.

The UI maps kinds to strings in one place:

- `Renderer.periodName(p, n)`: switch on `Periods.kind(p, n)` to `Rez.Strings.Half1st`, `Half2nd`, `PeriodFormat`, `EtHalf1st` ("1st ET half") or `EtHalf2nd` ("2nd ET half"). `endHalfLabel`, Break hints (`NextPeriodHint` with `periodName(p + 1, n)`), Summary headers and the Paused End half button all go through it, so "End 1st ET half", "End 2nd ET half?" and "Press for 1st ET half" need no new format strings (Req 4.1).
- `Renderer.endText(kind, prompt)`: `END_HALF_TIME` gives "HALF TIME" / "Half time?", `END_FULL_TIME` "FULL TIME" / "Full time?", `END_ET_HALF_TIME` "ET HALF TIME" / "ET half time?", `END_OF_ET` "END OF ET" / "End of ET?". `Toast.halfTimeIfDue` and `HalfPromptDelegate.open` call it with `Periods.endKind(c.getPeriod(), c.numPeriods())`.
- `Renderer.breakTitle(kind)`: "HALF TIME", "EXTRA TIME", "ET HALF TIME", "FULL TIME".

### `Shootout` (core, new class, `source/core/Shootout.mc`)

```monkeyc
class Shootout {
    const MAX_KICKS = 30;               // per team (Req 5.7)
    enum Winner { NONE, HOME, AWAY }

    function initialize()
    // Appends a Kick. Returns false (and changes nothing) if that team
    // already has MAX_KICKS Kicks. Any team order is accepted (Req 5.8).
    function add(home as Boolean, scored as Boolean) as Boolean
    // Removes the most recent Kick of either team; false if none (Req 5.5, 5.6).
    function undo() as Boolean
    function kicks(home as Boolean) as Number      // Kicks taken by the team
    function score(home as Boolean) as Number      // scored Kicks of the team
    function size() as Number                      // all Kicks
    // i-th Kick of the team in Kick order (0-based): true scored, false missed.
    function kickAt(home as Boolean, i as Number) as Boolean
    function isDecided() as Boolean
    function winner() as Winner                    // NONE unless decided
}
```

**Storage.** One `Array<Number>` in Kick order, each entry `(home ? 0 : 1) | (scored ? 2 : 0)`, plus four counters (`_kh`, `_ka`, `_sh`, `_sa`) kept in step by `add` and `undo`. At most 60 entries. `kickAt(home, i)` scans the array, which is at most 60 steps and runs only when the Shootout Screen redraws.

**Decided rule (Req 6.8).** With `kh, ka` the Kicks taken and `sh, sa` the scored Kicks:

```
if (kh <= 5 && ka <= 5) {                       // first 5 Kicks per team
    return sh > sa + (5 - ka) || sa > sh + (5 - kh);
}
return kh == ka && sh != sa;                    // sudden death
```

At `kh == ka == 5` both branches agree (the first branch reduces to `sh != sa`). `winner()` returns HOME when decided and `sh > sa`, AWAY when decided and `sa > sh`, otherwise NONE.

### `MatchState` (core)

- `Id` gains `FULL_TIME` and `SHOOTOUT` (appended).
- `EndReason` gains `ENDED_AT_SHOOTOUT` (appended): Summary and Save behave as FINISHED, and Resume returns to SHOOTOUT.
- `Intent` gains `EXTRA_TIME`, `PENALTIES`, `KICK`, `UNDO_KICK`, `END_SHOOTOUT` (appended).

`allows` changes (unchanged rows are not repeated):

| Intent | Allowed in |
|---|---|
| `BUTTON` | unchanged (PRE_MATCH, PLAYING, PAUSED, HALFTIME, SUMMARY). In FULL_TIME and SHOOTOUT the button is a UI action (open the Decision, ask "End shootout?"), not a controller transition. |
| `END_MATCH` | HALFTIME, FULL_TIME |
| `EXTRA_TIME` | FULL_TIME |
| `PENALTIES` | FULL_TIME |
| `KICK`, `UNDO_KICK`, `END_SHOOTOUT` | SHOOTOUT |

`GOAL` and `UNDO` stay PLAYING and PAUSED only, so the Match score cannot change in FULL_TIME or SHOOTOUT (Req 5.9).

### `MatchController` (core) changes

New private state (see Data Models): `_etPlayed`, `_koFields`, `_shootout`, `_gpsOff`, `_decidedCount`.

**Period Length.** New read model `periodLengthMin()` = `Periods.lengthMin(_period, n, halfLength(), etLength())` and `periodLengthMs()`. Every match-logic read of `halfLength()` switches to it: `tick()` (end-of-half alert), `endHalfDue()`, `stoppageMs()`, and the `halfLen` argument of `_stats.endPeriod`. `_pushSessionFields` keeps writing `half_length` from `halfLength()`. Views pass `c.periodLengthMs()` to `Format.displayClockMs` / `isCountingDown` and `c.periodLengthMin()` to `Toast.halfTimeIfDue`, so Count down, Stoppage and the banner sub-text use the ET Length in ET Halves (Req 2.5 - 2.7).

**`onEndHalfConfirmed()`** chooses one of three outcomes, reading Knockout at this moment (Req 1.11):

```
var p = _period; var n = _settings.numPeriods();
if (Periods.isLastEt(p, n) || (Periods.isLastRegulation(p, n) && _settings.knockout())) {
    _endToFullTime(running)          // new
} else if (Periods.isLastRegulation(p, n)) {
    ... today's FINISHED path, unchanged ...
} else {
    ... today's HALFTIME path, unchanged (covers p < n and p == n + 1) ...
}
```

`_endToFullTime(running)`: `_clock.stop()`, `_rec.stop()` if running, `_setLapFields()`, `_stats.endPeriod(m, clock, periodLengthMin())`, `_gps.disable()` (sets `_gpsOff`), `_setState(FULL_TIME)`. No `addLap`: the lap stays open, as in Halftime, and is closed by the next kickoff (Extra time) or by `save()` (Req 1.1, 1.8, 1.9, 2.3).

**New intents.**

- `onFullTimeEndMatch()` (`END_MATCH` in FULL_TIME): `_freezeElapsed`, `_endReason = FINISHED`, unlock, SUMMARY (Req 1.3). `onEndMatchConfirmed()` dispatches to it when the state is FULL_TIME, so the UI has one End match call.
- `onExtraTimeChosen()` (`EXTRA_TIME`): only if `Periods.isLastRegulation(_period, n)`, else ignored. Sets `_etPlayed = true`, `_halftimeStartMs = now`, pushes the knockout fields, state HALFTIME (the ET Break). No recorder or GPS call (Req 1.4).
- `onPenaltiesChosen()` (`PENALTIES`): `_shootout = new Shootout()`, `_decidedCount` unchanged, state SHOOTOUT. No recorder or GPS call (Req 1.5, 5.9).
- `onKick(home, scored)` (`KICK`): ignored while locked. `wasDecided = sh.isDecided()`; `if (!sh.add(home, scored)) return` (cap, Req 5.7); `_alr.goalTick()` (short vibration, Req 5.4); if `!wasDecided && sh.isDecided()` then `_decidedCount++` and `_alr.shootoutDecided()` (Req 6.1); `_pushKnockoutFields()`; update callback.
- `onUndoKick() as Boolean` (`UNDO_KICK`): false if no Kick (UI shows "No kicks", Req 5.6). Same decided-transition check as `onKick`, so undoing out of and back into a Decided Shootout fires a new banner (Req 6.3).
- `onEndShootoutConfirmed()` (`END_SHOOTOUT`): `_freezeElapsed`, `_pushKnockoutFields()`, `_endReason = ENDED_AT_SHOOTOUT`, unlock, SUMMARY (Req 6.5, 6.7).

**`onResumeChosen()`** (Req 7.6 - 7.9):

- `STOPPED`: unchanged (`_rec.start()`, PLAYING), including in ET Halves.
- `FINISHED`: unchanged (`_clock.start()`, `_stats.reopen()`, `_rec.start()`, PLAYING), plus `_gps.enable()` when `_gpsOff` is true. With Knockout off the last half never turned GPS off, so `_gpsOff` is false and the port calls are today's. After a FULL_TIME "End match", GPS is turned back on for the reopened Period.
- `ENDED_AT_HALFTIME`: unchanged, except that the Number of Periods raise runs only when `!_etPlayed`. In the ET Break or ET Halftime the state returns to HALFTIME with the same `_period`, so the Break kind is the same.
- `ENDED_AT_SHOOTOUT` (new): back to SHOOTOUT, `_shootout` kept. No port calls.

**Settings during a Match.**

- `applyEtLength(v)`: `SettingsModel.setEtLength(v)`. If an ET Half is in progress and `etLength() * 60000 > clockMs()`, re-arm `_alertFired` (same rule as `applyHalfLength`). Pushes the knockout fields (Req 3.6).
- `applyHalfLength(v)`: re-arms the alert only when the current Period is a Regulation Period, since the ET Length rules an ET Half. If the new Half Length lowered the ET Length (`SettingsModel.setHalfLength` caps it), it also applies `applyEtLength`'s re-arm rule during an ET Half and pushes the knockout fields.
- `applyKnockout(v)`: `SettingsModel.setKnockout(v)` and an update callback. Nothing else: Knockout is read at the end of the Last Regulation Half, and the FIT field set was fixed at kickoff (Req 1.11, 8.3).
- `applyNumPeriods(v)`: also rejected (returns false) when `_etPlayed` is true or the state is FULL_TIME or SHOOTOUT, so Number of Periods stays 2 and the Break kind derivation stays valid (Req 11.8).

**Lock.** `setLocked(true)` is also accepted in SHOOTOUT (Match Menu "Lock", Req 5.11). It is not accepted in FULL_TIME, which has no Match Menu. `onKick` returns early while locked (Req 5.10, 11.6).

**Read model additions.** `periodLengthMin()`, `periodLengthMs()`, `etPlayed()`, `shootout() as Shootout?`, `decidedCount()`, `offersExtraTime()` (true in FULL_TIME when `Periods.isLastRegulation(_period, n)`; the Decision lists "Extra time" only then, Req 1.2, 1.9), `breakKind()` (`BREAK_FULL_TIME` in FULL_TIME, `Periods.breakKind(_period, n)` in HALFTIME).

`halftimeMs()` stays 0 in FULL_TIME. The FULL TIME screen shows no Break duration (Req 1.6 lists only the title and hint), so `_halftimeStartMs` is set when the ET Break starts, not when FULL_TIME is entered.

**Kickoff.** `_startMatch` reads `_koFields = _settings.knockout()` and passes `new FieldSpec(scoreOn, _koFields)` to `create` (Req 8.2, 8.3). After `_pushSessionFields()` it calls `_pushKnockoutFields()`, which writes `et_length = 0` and `pen_home = pen_away = 255`.

**`_pushKnockoutFields()`**: when `_koFields` is true only, calls `_rec.setKnockoutFields(_etPlayed ? etLength() : 0, pen(true), pen(false))`, where `pen(home)` is the Shootout score or `FitSchema.PEN_NOT_PLAYED` (255) when `_shootout == null`. Called at kickoff, on Extra time chosen, on ET Length change, on each Kick and Undo kick, at End shootout, in `onSaveChosen` and in `onAppExit`. When `_koFields` is false it makes no call, so the recorder call log for a Knockout-off kickoff stays today's (Property 9).

**`onAppExit()`** in FULL_TIME or SHOOTOUT: today's path (lap fields, session fields, `stop()`, `save()`) plus `_pushKnockoutFields()`. Lap `p` is still open, so the file has `p` laps.

**`_resetMatch()`** clears `_etPlayed`, `_koFields`, `_shootout`, `_gpsOff`. `_decidedCount` is never reset, like `_alertCount`, so the UI's "seen" counter stays valid across Matches.

### `RecorderPort`, `AlertPort`, `FieldSpec` (core, `Ports.mc`)

- `FieldSpec` gains `var knockoutFields as Boolean`; `initialize(scoreFields, knockoutFields)`.
- `RecorderPort` gains `setKnockoutFields(etLen as Number, penHome as Number, penAway as Number) as Void` (no-op base). A separate method, rather than three more `setSessionFields` arguments, keeps the Knockout-off call log identical to today's.
- `AlertPort` gains `shootoutDecided() as Void` (no-op base). `Alerts` implements it as one vibration of the same strength and length as `endOfHalf`, without a tone.

### `FitSchema` (core)

```monkeyc
const FIELD_ET_LENGTH = 7;   const NAME_ET_LENGTH = "et_length";   // uint8, "min", session
const FIELD_PEN_HOME = 8;    const NAME_PEN_HOME = "pen_home";     // uint8, "", session
const FIELD_PEN_AWAY = 9;    const NAME_PEN_AWAY = "pen_away";     // uint8, "", session
const FIELD_COUNT = 10;
const PEN_NOT_PLAYED = 255;  // FIT uint8 invalid value: no Shootout
// True when field id exists in a Session with this spec:
// ids 0..4 always, 5..6 iff score, 7..9 iff knockout.
function inSpec(id as Number, score as Boolean, knockout as Boolean) as Boolean
```

The tables `NAMES`, `TYPES`, `MESGS`, `UNITS` get three more entries. Ids 0..6 are unchanged and no id is reused (Req 8.7).

### `SessionRecorder` (platform)

- `create(spec)`: the type check loop and the creation loop run over `0..FIELD_COUNT - 1` and skip ids where `!FitSchema.inSpec(id, spec.scoreFields, spec.knockoutFields)`. With Knockout off and score on, the ids and order are 0..6 as today. With score off and Knockout on, ids are 0..4, 7, 8, 9.
- `setKnockoutFields(et, ph, pa)`: three `_set` calls. `_set` already ignores fields that were not created (Req 8.3).

### `SettingsModel` (core)

```monkeyc
const KEY_ET_LEN = "etLen";        const DEFAULT_ET_LEN = 15;
const KEY_KNOCKOUT = "knockout";   const DEFAULT_KNOCKOUT = false;
function etLength() as Number
function setEtLength(v as Object?) as Boolean     // validEtLength, then write
function knockout() as Boolean
function setKnockout(v as Boolean) as Boolean
static function validEtLength(v as Object?) as Boolean   // v instanceof Number && 5 <= v <= 30
```

`load()` reads both keys with today's fallback pattern: invalid or missing gives the default (Req 3.2, 3.4, 3.10). Setters follow today's write-failure rule (`lastWriteFailed`).

### `InputPolicy` (core)

```monkeyc
enum Action { NONE, RESUME, STOP, GOAL_HOME, GOAL_AWAY, DISMISS_REMINDER, END_HALF,
              KICK_HOME_SCORED, KICK_HOME_MISSED, KICK_AWAY_SCORED, KICK_AWAY_MISSED }
```

In `onTap`, after the lock check (still first, so locked gives NONE):

```
if (state == MatchState.SHOOTOUT) {
    var home = x < w / 2;
    var scored = y < h / 2;
    return home ? (scored ? KICK_HOME_SCORED : KICK_HOME_MISSED)
                : (scored ? KICK_AWAY_SCORED : KICK_AWAY_MISSED);
}
```

FULL_TIME taps return NONE. `onBack` also returns true in FULL_TIME and SHOOTOUT, so back is swallowed and the Match is unchanged (Req 6.9, 11.7). Back on the Decision menu is the Menu2 delegate's own back (pop, Req 1.6), not `onBack`.

### UI components

**`ViewRouter._viewsFor`.**

- `HALFTIME`: `HalftimeView` (reads `c.breakKind()`), `MatchInputDelegate`.
- `FULL_TIME`: `HalftimeView` with `BREAK_FULL_TIME`, `FullTimeInputDelegate` (a `MatchInputDelegate` subclass whose button opens the Decision). After `switchToView`, the router pushes the Decision with `FullTimeDecisionDelegate.open(c)` (same pattern as `SaveMenuDelegate.open` over Summary), so the Decision appears without an extra tap (Req 1.1).
- `SHOOTOUT`: `ShootoutView`, `ShootoutDelegate`.

**`HalftimeView`.** Title from `Renderer.breakTitle(kind)`, hint from `NextPeriodHint` with `Renderer.periodName(p + 1, n)` or, for `BREAK_FULL_TIME`, `Rez.Strings.OptionsHint` ("Press for options"). The Break duration and the completed Period's distance and Playing Time are drawn for the three HALFTIME kinds, as today (Req 2.1, 2.4). For `BREAK_FULL_TIME` only the title, the Match score (if on) and the hint are drawn. Text colours: title STOPPAGE as today, ET kinds the same.

**`FullTimeDecisionDelegate`** (Menu2InputDelegate, new global). `open(c)`: `Menu2` titled "Extra time?" when `c.offersExtraTime()`, else "Penalties?"; items "End match" (`:endMatch`, focused first), "Extra time" (`:et`, only when offered), "Penalties" (`:pens`) (Req 1.2, 1.9). `onSelect` pops the menu, re-checks `getState() == FULL_TIME`, then calls `onFullTimeEndMatch`, `onExtraTimeChosen` or `onPenaltiesChosen`. A Menu2 select is not a Confirmation, so pop then call in one handler follows the view-stack contract rule 3 (same as `HalfPromptDelegate`). Back: default pop, leaving the FULL TIME Break screen (Req 1.6). The button on that screen reopens it (Req 1.7).

**`ShootoutView`** (new global). Layout on the 240 × 240 round screen; rows are computed in `onLayout` from font heights and `Renderer.chord`, as `PausedView` does, and scale with the real size:

```
y  12   lock indicator (when locked)
y ~32   "PENALTIES"                   FONT_XTINY, TEXT, centred
y ~50   "2-2"  Match score            FONT_XTINY, MUTED (only if scoreEnabled)
------- vertical DIM divider at x = w/2 from y ~62 to h - 40, broken around the score
y ~84   [Home ✓]          |  [Away ✓]       FONT_TINY label + drawn tick, HOME / AWAY colour
y ~120  "4  -  3"  Shootout Score    FONT_NUMBER_MILD, home digit HOME, "-" TEXT, away digit AWAY,
                                     centred on (w/2, h/2), straddles both dividers
======= horizontal DIM divider at y = h/2, full chord, broken around the score
y ~146  ● ● ○ ● ●         |  ● ○ ● ●        Kick marks, last 5 per team, oldest first
y ~172  [Home ✗]          |  [Away ✗]       FONT_TINY label + drawn cross
y ~200  (empty, no hint row)
```

- **Labels** sit inside their quadrants (Req 5.3). Each label gets `maxW = chord(y) / 2 - DIV_GAP` and is centred at `w/2 ∓ (DIV_GAP + maxW/2)`, as `PausedView` centres Resume and Stop. Font ladder `[FONT_TINY, FONT_XTINY]`.
- **Kick marks** (Req 5.1): 10 px dots, 14 px pitch, so 5 marks need 66 px; the half-chord at y ≈ 146 is about 110 px. Scored: filled dot in the team colour. Missed: 2 px ring in MUTED with a drawn cross. When a team has more than 5 Kicks, the row shows its last 5 and a small "+k" (k hidden Kicks) in MUTED before them, so a 30-Kick Shootout still fits.
- **Score digits** are drawn over the dividers' gap; the tap areas are the integer quadrants whatever is drawn there.
- **No finish hint** (Req 6.2). The layout is the same whether or not the Shootout is decided. The button opens "End shootout?" at any time (Req 6.4), and the decided state is shown by the winner banner (`Toast.decidedIfDue`) and the Shootout Score.
- **Palette** only: HOME 0x55AAFF, AWAY 0xFFFF55, ACCENT 0x00AA55, TEXT, MUTED, DIM (Req 12.1).
- **Score off**: the Match score row is not drawn (Req 10.2).

**`ShootoutDelegate`** (BehaviorDelegate subclass of `MatchInputDelegate` behaviour, new global):

- Tap: `InputPolicy.onTap(SHOOTOUT, locked, ...)`; a Kick action calls `c.onKick(home, scored)`. NONE does nothing.
- Hold: `MatchMenuDelegate.open` while unlocked; while locked, hold unlocks as in every other in-match screen.
- Button (`KEY_ENTER`, also when locked): `EndShootoutConfirmDelegate.confirm(c)` (Req 6.4).
- Back: consumed via `InputPolicy.onBack` (Req 6.9).
- `onUpdate` callback path: `Toast.decidedIfDue(c)` shows "HOME WINS 4-3" or "AWAY WINS 4-3" (ring ACCENT, `BANNER_MS`) once per `c.decidedCount()` change, with the same `_seen` counter pattern as `halfTimeIfDue` (Req 6.1, 6.3).

**`EndShootoutConfirmDelegate`** (ConfirmationDelegate, new global). `confirm(c)` pushes `Confirmation("End shootout?")`. YES starts the `END_HALF_DELAY_MS` one-shot timer and, when it fires, calls `c.onEndShootoutConfirmed()` only if the state is still SHOOTOUT (same deferral as `PausedEndHalf`, because the system pops the Confirmation after `onResponse`). NO does nothing (Req 6.6). The Match Menu's "End shootout" item uses the same delegate, after popping the menu.

**Match Menu items per state** (`MatchMenuDelegate.open`):

| State | Items, in order |
|---|---|
| PLAYING, PAUSED (any Period, ET included) | End `<Period name>`, Settings, Lock, Undo Goal (score on) |
| HALFTIME (Halftime, ET Break, ET Halftime) | End match, Settings, Lock |
| SHOOTOUT | Undo kick (sub-label "4-3"), End shootout, Settings, Lock (Req 5.11) |
| FULL_TIME | not opened (the Full-Time Decision is the menu) |

"Undo kick": `c.onUndoKick()`; true pops the menu, false shows `Toast.info(Rez.Strings.NoKicks)` ("No kicks", Req 5.6).

**`HalfPromptDelegate.open`.** Title from `Renderer.endText(Periods.endKind(p, n), true)`; items unchanged ("Pause", `endHalfLabel`), so in ET1 it is "ET half time?" with "Pause" / "End 1st ET half" and in ET2 "End of ET?" with "Pause" / "End 2nd ET half" (Req 4.5, 4.6). `endHalfDue()` uses the Period Length, so the prompt opens once the ET Length is reached.

**`Toast.halfTimeIfDue(c, periodMin)`.** Text from `Renderer.endText(Periods.endKind(p, n), false)` (Req 4.3, 4.4, 4.7). Sub-text `Format.mmss(periodMin * 60000)`.

**`SummaryView`.** Period pages use `Renderer.periodName` (Req 7.1). Totals already sum `periodStats()` (Req 7.2). The score line is built by a new core function `Format.scoreLine(home, away, penHome, penAway)`:

- score on, no Shootout: "2-2" (today)
- score on, Shootout: "2-2 (4-3 pen)" (Req 7.3)
- score off, Shootout: "Pens 4-3" (Req 7.4)
- score off, no Shootout: null (no line, today)

On 240 × 240 "2-2 (4-3 pen)" in FONT_SMALL is about 130 px, inside the 200 px chord of the score row. The row uses the ladder `[FONT_SMALL, FONT_TINY, FONT_XTINY]` with `Renderer.chord`, so it never clips (Req 7.10). Four Period pages follow the existing per-Period page pattern, one Period per page, so 4 Periods add pages and not rows.

**`SettingsMenu`.**

- "ET length" after "Half Length": `ThemeIcon.item(Rez.Strings.EtLength, "15 min", :etLen, :clock, ...)`, always shown (Req 3.5). Select opens a Menu2 list "1 min".."N min" with N the current Half Length, item index `v - 1`, focus on the current value, then `onEtLengthPicked(v)` calls `controller.applyEtLength(v)`.
- "Knockout match" `ToggleMenuItem` right after "Count down" (Req 3.11): `controller.applyKnockout(item.isEnabled())`; `refresh()` keeps it in step.

**`DataPageView`, `PausedView`.** `Periods.label` for the compact label (Req 4.2) and `c.periodLengthMs()` for the clock display, Stoppage and the "▼ left" hint.

**`Tour`** (`(:tour)` only, Req 12.4). New steps after the existing 2nd-half steps: turn Knockout on (`settings-knockout`), end the 2nd half (`fulltime-decision`), back to the Break screen (`fulltime-break`), Extra time (`et-break`), kickoff ET1 and clock past 15:00 (`et1-banner`, `et1-prompt`), End 1st ET half (`et-halftime`), ET2 past 15:00 (`et2-banner`), End 2nd ET half (`penalties-decision`), Penalties with 5 + 4 Kicks ending decided at 4-2 (`shootout`, `shootout-decided`), Match Menu in the Shootout (`shootout-menu`), End shootout (`summary-pens`), and the ET Length list (`settings-et-length`). `tools/sim-docker/tour.sh` picks up `TOUR` lines automatically; its default timeout is raised for the extra steps.

### Tools

**`tools/fit-check/check.mjs`.**

- Decode developer fields 7..9 by name from the field descriptions.
- If any of them exists: all three exist; `et_length` is 0 or 1..`half_length` (fail above `half_length`); `pen_home` and `pen_away` are both "not played" (255, null or missing value) or both 0..30.
- If none exists: pass (Req 8.10).
- `num_periods == 2` only when the file has any of fields 7..9 or ET laps (`period > num_periods`); regulation-only files may legitimately have `num_periods` 1..4 (Req 8.8, 8.10).
- Lap count equals the highest lap `period`; lap `period` values are 1..k in order; laps with `period > num_periods` exist only as 3 and 4 (Req 8.1, 8.11).
- If `et_length > 0`, at least one ET lap exists; if ET laps exist and `et_length` exists, `et_length > 0`.

**`tools/match-report/report.mjs`.**

- Lap names: `period <= num_periods` uses today's names; `period == num_periods + 1` "1st ET half", `+ 2` "2nd ET half", whether or not `et_length` exists (Req 9.1).
- Periods line: "2 + ET" when ET laps exist, else today's "n of 2" (Req 9.2).
- Scoreboard: "(4-3 pen)" after the score when a Shootout was played; without `home_score`, the Shootout Score alone (Req 9.3).
- No ET laps and no Shootout: the HTML is byte-identical to today's, checked by the self-test against a stored golden output (Req 9.4).
- Self-test fixtures (Req 9.5): regulation-only without the new fields; ET; ET and Shootout; ET laps without the new fields (Knockout turned on after kickoff).

**Docs.** `docs/fit-schema.md` and `resources/fit/fitContributions.xml` document ids 7..9 with labels "ET length" (min), "Pens home", "Pens away", the 255 value, and that the fields exist only when Knockout At Kickoff is on (Req 8.9).

## Data Models

### Controller state additions (`MatchController`)

| Field | Type | Set | Cleared | Meaning |
|---|---|---|---|---|
| `_koFields` | Boolean | `_startMatch` (Knockout At Kickoff) | `_resetMatch` | The Session has fields 7..9. |
| `_etPlayed` | Boolean | `onExtraTimeChosen` | `_resetMatch` | Extra time was chosen: `et_length` is written as the ET Length; Number of Periods is frozen. |
| `_shootout` | `Shootout?` | `onPenaltiesChosen` | `_resetMatch` | Shootout state; non-null means a Shootout was played. |
| `_gpsOff` | Boolean | every in-match `_gps.disable()` | every `_gps.enable()`, `_resetMatch` | Lets Resume(FINISHED) turn GPS back on after FULL_TIME. |
| `_decidedCount` | Number | `+1` on each undecided-to-decided change | never | Once-per-change Decided banner in the UI. |

Existing fields keep their meaning. `_period` runs 1..n+2. `_halftimeStartMs` / `_halftimeHeldMs` also time the ET Break and ET Halftime.

### Settings (Application.Storage keys)

| Key | Type | Range | Default | New |
|---|---|---|---|---|
| `halfLen` | Number | 1..60 | 45 | |
| `numPeriods` | Number | 1..4 (forced 2) | 2 | |
| `position` | Number | 0..4 | 0 | |
| `scoreOn` | Boolean | | true | |
| `remindOff` | Boolean | | false | |
| `clockDown` | Boolean | | true | |
| `etLen` | Number | 1..`halfLen` (load: 1..60, then capped to `halfLen`; a capped value is saved) | 15 | yes |
| `knockout` | Boolean | | false | yes |

### Shootout

| Field | Type | Invariant |
|---|---|---|
| `_kicks` | `Array<Number>` | entries in Kick order, each `team bit | scored bit`; size = `_kh + _ka` ≤ 60 |
| `_kh`, `_ka` | Number | count of home / away entries, each ≤ 30 |
| `_sh`, `_sa` | Number | count of scored home / away entries; `_sh ≤ _kh`, `_sa ≤ _ka` |

### FIT Schema (developer fields)

| Id | Name | Message | Type | Units | Created when | Value |
|---|---|---|---|---|---|---|
| 0 | `period` | lap | uint8 | | always | Period number, 1..4 |
| 1 | `stoppage_time` | lap | uint16 | s | always | against the Period Length |
| 2 | `half_length` | session | uint8 | min | always | Half Length |
| 3 | `num_periods` | session | uint8 | | always | 2 (Regulation Periods), also with ET |
| 4 | `position` | session | uint8 | | always | 0..4 |
| 5 | `home_score` | session | uint8 | | score on at kickoff | Match score |
| 6 | `away_score` | session | uint8 | | score on at kickoff | Match score |
| 7 | `et_length` | session | uint8 | min | Knockout At Kickoff | ET Length if Extra time chosen, else 0 |
| 8 | `pen_home` | session | uint8 | | Knockout At Kickoff | Shootout score, or 255 not played |
| 9 | `pen_away` | session | uint8 | | Knockout At Kickoff | Shootout score, or 255 not played |

Laps: exactly one per Period played, `period` 1..k. The Shootout adds no lap and no record.

### Memory and globals budget

- **Memory** (Req 12.7): the Shootout holds at most 60 Numbers plus 4 counters (well under 1 KB). Two more `PeriodStats` records (Periods 3 and 4) are the same size as today's two. `ShootoutView` allocates no per-frame arrays; mark positions are computed in the draw loop. The 2 × 45 + 2 × 15 match with a 30-Kick Shootout is added to the on-device memory checklist with the existing 75% `usedMemory` check.
- **Globals** (Req 12.3): new top-level symbols are `Periods`, `Shootout` (core) and `ShootoutView`, `ShootoutDelegate`, `FullTimeDecisionDelegate`, `FullTimeInputDelegate`, `EndShootoutConfirmDelegate` (UI): 7 in total. Enum values, constants and functions inside existing modules and classes are not new globals. If the release build's count gets within 7 of 253, `FullTimeInputDelegate` folds into `MatchInputDelegate` (a state check on the button) and `EndShootoutConfirmDelegate` folds into `EndHalfConfirmDelegate` (a mode flag), saving 2. The count is checked in the release build as for the earlier specs.

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system-essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

All properties are over the core layer, driven by the fakes in `test/Fakes.mc` (`FakeTime`, `FakeMetrics`, `FakeRecorder`, `FakeGps`, `FakeAlerts`, `MemoryStore`) and the seeded `Prng`. "Any sequence" means a generated sequence of intents and fake-time advances, as in the base spec: each step advances fake time by 0..600 s and the fake metrics advance `timerTimeMs` only while `FakeRecorder` is started. Intents now include `applyKnockout`, `applyEtLength`, `onExtraTimeChosen`, `onPenaltiesChosen`, `onKick`, `onUndoKick`, `onEndShootoutConfirmed` and `onEndMatchConfirmed` in FULL_TIME. `n` is Number of Periods (2 unless stated).

### Property 1: Settings round-trip with ET Length and Knockout

*For any* valid values of every settings key (Half Length 1..60, Number of Periods, Position, score tracking, reminder dismissal, Count down, ET Length 1..Half Length, Knockout), setting them on a `SettingsModel` backed by a `MemoryStore` and loading a new `SettingsModel` from the same store SHALL return the same values. *For any* stored map in which `etLen` is missing, not a Number or outside 1..60, the loaded ET Length SHALL be 15 (then capped to the loaded Half Length); load SHALL write `etLen` exactly once, with the capped value, when the cap lowers the ET Length and SHALL write nothing otherwise, and *for any* stored `knockout` that is missing or not a Boolean, Knockout SHALL be off. *For any* rejected `setEtLength(v)` (v not a Number or outside 1..Half Length), the previous value SHALL be kept and nothing SHALL be written.

**Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.7, 3.8, 3.9, 3.10, 3.12**

### Property 2: One Period-naming rule

*For any* `n` in 1..4 and Period `p` in 1..n+2: `Periods.kind(p, n)` SHALL be ET_1 when `p == n + 1`, ET_2 when `p == n + 2`, and for `p <= n` the same kind today's `Renderer.periodName` picks (HALF_1 / HALF_2 when `n <= 2`, else PERIOD_N); `Periods.label(p, n)` SHALL be "ET1" / "ET2" for ET Halves and equal today's `Format.periodLabel(p, n)` for `p <= n`. `Periods.endKind(p, n)` SHALL be END_HALF_TIME for `p < n`, END_FULL_TIME for `p == n`, END_ET_HALF_TIME for `p == n + 1` and END_OF_ET for `p == n + 2`, with no Knockout input. `Periods.breakKind(p, n)` SHALL be BREAK_HALF_TIME for `p < n`, BREAK_ET for `p == n` and BREAK_ET_HALF_TIME for `p == n + 1`.

**Validates: Requirements 2.1, 2.4, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 11.3**

### Property 3: Period Length rules the clock logic

*For any* Half Length, ET Length, sequence reaching a Period `p` in Playing or Paused, and clock value: `periodLengthMin()` SHALL equal the ET Length when `p > n` and the Half Length otherwise; `endHalfDue()` SHALL be true exactly in Playing with `clockMs() >= periodLengthMs()`; `stoppageMs()` SHALL equal `max(0, clockMs() - periodLengthMs())`; and the end-of-half alert SHALL fire exactly once per crossing of `periodLengthMs()` while the clock runs, paused or not. *For any* ET Length change during an ET Half to a value above the clock, the alert SHALL fire again when the clock reaches the new length. No tick SHALL change the state.

**Validates: Requirements 2.5, 2.6, 2.7, 2.9, 3.6**

### Property 4: End-half outcome

*For any* sequence reaching Period `p` in Playing or Paused, with random Knockout toggles and score tracking on or off, `onEndHalfConfirmed()` SHALL lead to: HALFTIME when `p < n` or `p == n + 1`; FULL_TIME when `p == n + 2`, or `p == n` and Knockout is on at the moment of the call; SUMMARY with FINISHED when `p == n` and Knockout is off at the moment of the call. In FULL_TIME, `offersExtraTime()` SHALL be true exactly when `p == n`, and `onExtraTimeChosen()` SHALL be ignored when it is false.

**Validates: Requirements 1.1, 1.2, 1.9, 1.10, 1.11, 2.3, 10.1**

### Property 5: Kick then undo restores the Shootout

*For any* Kick sequence (random team, random result, length 0..70, so caps are reached) applied to a `Shootout`, and any further Kick that is accepted, calling `undo()` SHALL restore the previous `kicks`, `score` and `kickAt` values for both teams. *For any* empty `Shootout`, `undo()` SHALL return false and change nothing.

**Validates: Requirements 5.5, 5.6, 5.12**

### Property 6: Shootout invariants

*For any* Kick sequence in any team order applied with `add` (and random `undo` calls mixed in), for each team: `score(team)` SHALL equal the number of that team's scored Kicks in a reference list kept by the test, `score(team) <= kicks(team) <= 30`, `add` SHALL return false exactly when the team already had 30 Kicks, and `kickAt(team, i)` SHALL equal the reference list's i-th Kick of the team.

**Validates: Requirements 5.7, 5.8, 5.13**

### Property 7: Decided rule matches the reference model

*For any* Kick counts and results with `kh, ka` in 0..30, `isDecided()` SHALL equal a reference implementation that, when `kh <= 5` and `ka <= 5`, enumerates every outcome of each team's remaining Kicks up to 5 and returns true exactly when the same team wins strictly in all of them; and otherwise returns true exactly when `kh == ka` and the scores differ. `winner()` SHALL be the leading team when decided and NONE otherwise.

**Validates: Requirements 6.8**

### Property 8: Decided banner once per change

*For any* sequence of Kicks and Undo kicks on a controller in SHOOTOUT (lock on or off), `decidedCount()` and the number of `FakeAlerts.shootoutDecided` calls SHALL each increase by exactly the number of steps at which `shootout().isDecided()` changed from false to true, `FakeAlerts.goalTick` SHALL increase by the number of accepted Kicks, and while locked `onKick` SHALL change nothing. No Kick or Undo kick SHALL change the state.

**Validates: Requirements 5.4, 5.10, 6.1, 6.3, 6.7**

### Property 9: Knockout off preserves today's Match

*For any* regulation-only intent sequence with Knockout off from kickoff to Save, Discard or exit (ET Length changes included), the controller SHALL reach the same state after every step, and `FakeRecorder` SHALL hold the same call log (create spec, start, stop, addLap, setLapFields and setSessionFields arguments, save) and `FakeGps` the same call log, as a reference model of today's controller kept in the test. The FieldSpec SHALL have `knockoutFields == false` and `setKnockoutFields` SHALL never be called.

**Validates: Requirements 1.10, 11.1, 11.3, 11.4, 11.5, 11.9**

### Property 10: Nothing is recorded outside a Period

*For any* sequence, while the state is HALFTIME, FULL_TIME or SHOOTOUT: the recorder SHALL be stopped, GPS SHALL be off, the Match Clock SHALL not run, no `addLap` or `start` SHALL be called except by the button kickoff from HALFTIME, and the Match score SHALL not change.

**Validates: Requirements 1.8, 2.2, 5.9**

### Property 11: One lap and one Period record per Period played

*For any* sequence that ends in Save or exit with Knockout on or off, the number of laps in `FakeRecorder` (addLap calls plus the lap closed by save) SHALL equal the Last Played Period `k`, the lap `period` values SHALL be 1..k in order, each lap's `stoppage_time` SHALL equal `FitSchema.stoppageSec(max(0, clock at end - Period Length))` of that Period, every `setSessionFields` call SHALL write `num_periods == 2`, and `periodStats()` in Summary SHALL have `k` records with periods 1..k whose playing times sum to `totalPlayingMs()`.

**Validates: Requirements 2.2, 7.1, 7.2, 8.1, 8.8, 8.11, 11.8**

### Property 12: Knockout fields follow Knockout At Kickoff

*For any* Knockout and score settings at kickoff and random Knockout toggles later: the FieldSpec passed to `create` SHALL have `knockoutFields` equal to Knockout At Kickoff, `FitSchema.inSpec` SHALL give ids 0..4 always, 5..6 iff score on and 7..9 iff Knockout At Kickoff, and `setKnockoutFields` SHALL be called only when Knockout At Kickoff is on. In that case the last call before `save` SHALL write `et_length` = ET Length if Extra time was chosen else 0, and `pen_home`, `pen_away` = the Shootout Score if a Shootout was played, else 255 each.

**Validates: Requirements 8.2, 8.3, 8.4, 8.5, 8.6, 10.3, 11.2**

### Property 13: Every end path freezes Elapsed and Resume round-trips

*For any* sequence reaching an end path (Stop in any Period, End match in FULL_TIME, End match in any HALFTIME Break kind, End shootout), `summaryElapsedMs()` SHALL equal the metrics elapsed time read when the Match ended through any later time advances in SUMMARY and SAVE_MENU. After `onResumeChosen()`: STOPPED SHALL return to PLAYING with the clock running; FINISHED SHALL return to PLAYING in the same Period with the clock continuing from its held value, GPS on and no new lap; ENDED_AT_HALFTIME SHALL return to HALFTIME with the same Period, Break kind and held Break duration and no port call; ENDED_AT_SHOOTOUT SHALL return to SHOOTOUT with the same Kick list.

**Validates: Requirements 1.3, 2.10, 6.5, 7.5, 7.6, 7.7, 7.8, 7.9, 11.5**

### Property 14: Shootout tap quadrants and lock

*For any* screen size `w, h` in 100..500 and tap `(x, y)` inside it, `InputPolicy.onTap(SHOOTOUT, false, ...)` SHALL return the Kick action for team `x < w / 2 ? home : away` and result `y < h / 2 ? scored : missed`. *For any* state, including FULL_TIME and SHOOTOUT, and any tap, `onTap` with `locked == true` SHALL return NONE and `onSwipe` with `locked == true` SHALL return the same page. `onBack` SHALL return true in PLAYING, PAUSED, HALFTIME, FULL_TIME and SHOOTOUT, locked or not. Taps in states other than SHOOTOUT SHALL map as before this feature.

**Validates: Requirements 5.2, 5.10, 6.9, 11.6, 11.7**

### Property 15: Score line format

*For any* Match score `home, away` (or null when score tracking is off) and Shootout Score `ph, pa` in 0..30 (or null when no Shootout), `Format.scoreLine` SHALL return `"home-away"` with no Shootout, `"home-away (ph-pa pen)"` with both, `"Pens ph-pa"` with only a Shootout, and null with neither.

**Validates: Requirements 7.3, 7.4**

## Error Handling

| Situation | Handling |
|---|---|
| Kick for a team that already has 30 Kicks | `Shootout.add` returns false; `onKick` makes no vibration and no update. Req 5.7 asks only that the Kick is ignored, so no toast. |
| Undo kick with no Kick | `onUndoKick` returns false; Match Menu shows "No kicks" over the menu (Req 5.6). |
| Stale Decision item or stale "End shootout?" | Every UI handler re-checks `getState()` before calling the controller, and the controller's `allows` check makes a wrong-state intent a no-op (logged at debug level). |
| "Extra time" chosen after the 2nd ET Half | `onExtraTimeChosen` is ignored unless `p == n`; the item is not built in that case. |
| Knockout turned on after kickoff | Extra Time and the Shootout still run; `_koFields` is false, so `setKnockoutFields` is never called and the Shootout Score is only on the Summary Screen (confirmed trade-off). |
| Number of Periods change requested after Extra time or in FULL_TIME / SHOOTOUT | `applyNumPeriods` returns false; the Settings menu does not offer the item anyway. |
| `setKnockoutFields` throws or a field is missing | `SessionRecorder._set` catches and logs, as for the existing fields. The Match continues. |
| App stopped by the system in FULL_TIME or SHOOTOUT | `onAppExit` writes lap, session and knockout fields, stops and saves. The open lap closes, so the file has one lap per Period played. |
| Save fails after a Shootout | Unchanged: state stays SAVE_MENU with "Save failed"; Resume still returns to SHOOTOUT with the Kicks kept. |
| Stored `etLen` or `knockout` invalid | Default used (15, off); the stored value is overwritten on the next successful set. Store write failure shows "Not saved" as today. |
| Confirmation popped by the system after `onResponse` | Same 100 ms deferral as End Half (`END_HALF_DELAY_MS`), so the router never switches views under the Confirmation. |
| Old FIT Files and files without fields 7..9 | FIT_Check passes them; Match_Report renders today's HTML, or names ET laps by `period > num_periods` when the fields are absent. |

## Testing Strategy

The project's dual approach stays: `(:test)` property tests over the core layer with the seeded `Prng`, example tests for specific cases, Node self-tests for the tools, the `(:tour)` screenshot tour for screens, and the on-device checklist. Monkey C has no property-based testing library, so the existing `test/Prng.mc` generator is the PBT harness; nothing new is written from scratch.

**Property test rules** (as in `futbol-activity-tracker/design.md`):

- Each correctness property is implemented by a single property test, at least 100 iterations, seed = iteration index plus a fixed base per test, so failures reproduce.
- On failure the test logs the seed and step with `logger.error` and returns false.
- Each test function starts with the tag comment `// Feature: extra-time-and-penalties, Property N: <title>`.
- Long state-machine properties (4, 8, 9, 10, 11, 12, 13) are split into several `(:test)` functions over different seed ranges (for example 4 × 25 iterations), so each stays under the simulator watchdog limit. Sequences are up to 40 steps; Shootout sequences up to 70 Kicks.
- Every test file is wrapped in exactly one `(:test)` module (Req 12.5).

**New and changed test files.**

| File | Contents |
|---|---|
| `test/SettingsEtKnockoutPropertyTest.mc` | Property 1; examples: defaults 15 and off, boundaries 4/5/30/31, `15.0` and `"15"` rejected. |
| `test/PeriodsPropertyTest.mc` | Property 2, with today's `periodLabel` / `periodName` kind rules copied into the test as the reference for `p <= n`. Examples: "1H", "2H", "P3" (n = 3), "ET1", "ET2". |
| `test/MatchControllerPeriodLengthPropertyTest.mc` | Property 3. |
| `test/MatchControllerEndHalfOutcomePropertyTest.mc` | Property 4; examples: `offersExtraTime` true after Period 2, false after Period 4. |
| `test/ShootoutPropertyTest.mc` | Properties 5 and 6 (two test functions); examples: undo on empty, 31st Kick ignored. |
| `test/ShootoutDecidedModelTest.mc` | Property 7 with the brute-force reference; examples: 3-0 after 3 Kicks each decided, 4-3 after 5 each decided, 5-5 then 6-5 after 6 each decided, 6-5 with 6 home and 5 away Kicks not decided. |
| `test/MatchControllerShootoutPropertyTest.mc` | Property 8. |
| `test/MatchControllerKnockoutOffPreservationTest.mc` | Property 9, with a reference model of today's transitions and port call log in the test; split over seed ranges. |
| `test/MatchControllerBreakInvariantPropertyTest.mc` | Property 10. |
| `test/MatchControllerLapsPropertyTest.mc` | Property 11, including the 2 × 45 + 2 × 15 + 30-Kick example. |
| `test/MatchControllerKnockoutFieldsPropertyTest.mc` | Property 12; examples: Knockout on, no ET, no Shootout gives (0, 255, 255); 0-0 Shootout gives (et, 0, 0). |
| `test/MatchControllerEndPathsPropertyTest.mc` | Property 13. |
| `test/InputPolicyShootoutPropertyTest.mc` | Property 14; boundary examples at `x = w/2 - 1`, `w/2` and `y = h/2 - 1`, `h/2` on 240 × 240 and 218 × 218. |
| `test/FormatScoreLinePropertyTest.mc` | Property 15. |
| `test/FitSchemaTest.mc` (update) | ids 7..9, names, types, units, `FIELD_COUNT == 10`, `inSpec` table, `PEN_NOT_PLAYED == 255`. |
| `test/Fakes.mc` (update) | `FakeRecorder.setKnockoutFields` logged; `FakeAlerts.decided` counter; FieldSpec with two flags. |
| Existing tests | Callers of `new FieldSpec(x)` and `Format.periodLabel` updated; existing state machine properties extended to Periods 3 and 4 by allowing Knockout on in their generators. |

**Node tool tests.**

- `tools/fit-check`: self-test fixtures for no new fields, all three fields with ET and Shootout, fields with "not played", and failing cases (only one pen field, `et_length` 40, laps 1, 2, 4).
- `tools/match-report`: the four fixtures of Req 9.5, plus a golden HTML comparison for the regulation-only fixture (Req 9.4).

**Smoke and on-device checks** (not property tests): build with `monkeyc --typecheck` for vivoactive3m at SDK 9.3.0 and check the release build's global count is under 253 (Req 12.3, 12.6); `grep` that `source/core` imports no `WatchUi` or `Graphics` (Req 12.2) and that tour code is `(:tour)`-only (Req 12.4); the tour screenshots for the new screens (Decision, FULL TIME, EXTRA TIME, ET HALF TIME, ET1/ET2 Data Pages, banners and prompts, Shootout Screen with 30 Kicks, Summary with 4 Periods and "2-2 (4-3 pen)") for layout and clipping (Req 5.1, 5.3, 7.10, 10.2); and one on-device 2 × 45 + 2 × 15 Match with a Shootout, checking `usedMemory` at or below 75% of the limit, the Decision back and button behaviour, the "End shootout?" button while locked, and the FIT File through FIT_Check (Req 1.6, 1.7, 6.4, 6.6, 12.7).
