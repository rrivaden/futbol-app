// Feature: futbol-activity-tracker, Property 17: Position recording
//
// For any valid position `p`, the session `position` field written before
// `save()` equals `p` (0 for None), and no other controller output (clock,
// alerts, stats) differs between runs that differ only in `p`.
// Validates: Requirements 11.3, 11.4, 11.5
//
// Interpretation of Req 11.3/11.4: this test encodes design.md's choice, the
// Req 11.4 option "write 0 (not set)". The `position` session field is always
// written (at kickoff and with every session-field push), and None is written
// as 0. It does not accept "field omitted" for None.
//
// Each iteration builds twin controllers A and B wired to fakes with the same
// start time, and drives both with the same random sequence of intents
// (button with random create failure, Resume/Stop taps, End Half, Summary
// done, Resume/Save/Discard with random failures, lock, goals, undo, Half
// Length, Number of Periods and score-tracking changes, metric changes, ticks,
// time advances, overruns past Half Length, app exit). Interleaved at random
// moments, B alone also gets applyPosition(v) for v in -1..5 or null; A keeps
// the default (None). So A and B differ only in Position.
//
// After every step the test checks:
//   - an independent reference model (state machine from the design's state
//     diagram, Number of Periods with its minimum, accepted Position) matches
//     B's state and Period;
//   - B's recorder `position` equals the model's Position whenever a Session
//     exists (kickoff and every accepted change during a Session included);
//   - an accepted applyPosition during a Session adds exactly one
//     setSessionFields call; in PreMatch it adds no recorder call (it reaches
//     the recorder at the next kickoff); a rejected value returns false and
//     adds no recorder call, and the setting and stored value stay unchanged;
//   - after a successful save (Save or app exit) B's saved `position` equals
//     the last accepted Position, and A's equals 0 (None);
//   - the stored value equals the last accepted Position (reloaded at the end);
//   - A and B agree on every other output: state, Period, end reason, lock,
//     start failure, clock, stoppage, Playing Time, halftime, minNumPeriods,
//     per-Period stats, scores, alert and goal-tick counts, GPS, recorder
//     started/recording/saved/discarded, lap fields, closed laps, the other
//     session fields, intent return values, and the recorder call log with
//     setSessionFields calls removed. B has exactly as many extra
//     setSessionFields calls as accepted in-Session Position changes.
// Each iteration builds its own Prng from (base seed + iteration), so a failing
// seed logged here replays exactly. Iterations are split by seed range across
// several (:test) functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// Everything lives in one module so the file adds a single member to the
// globals module (the device limit is 253).
(:test)
module P17Prop {
    // Controller wired to fakes (mirrors ScoreRig), with the store kept so the
    // saved Position can be read back.
    class Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var store as MemoryStore;
        var settings as SettingsModel;
        var ctl as MatchController;
        // Index of the next recorder call not yet compared.
        var callIdx as Number = 0;
        var sessionPushes as Number = 0;

        function initialize(startMs as Number) {
            time = new FakeTime(startMs);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            store = new MemoryStore();
            settings = new SettingsModel(store);
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }

        // Next recorder call after callIdx that is not setSessionFields (counted
        // in sessionPushes), or null if none.
        function nextOtherCall() as String? {
            while (callIdx < rec.calls.size()) {
                var c = rec.calls[callIdx];
                callIdx++;
                if (c.equals("setSessionFields")) {
                    sessionPushes++;
                } else {
                    return c;
                }
            }
            return null;
        }
    }

    // Reference model: state machine, Number of Periods and accepted Position.
    class Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var period as Number = 0;
        var numPeriods as Number = 2;
        var endedAtHt as Boolean = false;   // Summary/SaveMenu reached by End Match in Halftime
        var locked as Boolean = false;
        var position as Number = 0;          // last accepted Position (0 = None)
        var extraPushes as Number = 0;       // accepted Position changes during a Session

        function initialize() {
        }

        function inSession() as Boolean {
            return state != MatchState.PRE_MATCH;
        }

        function minNumPeriods() as Number {
            if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.SUMMARY || state == MatchState.SAVE_MENU) {
                return period;
            }
            if (state == MatchState.HALFTIME) {
                return period + 1;
            }
            return 1;
        }

        function reset() as Void {

            endedAtHt = false;
            state = MatchState.PRE_MATCH;
            period = 0;
            locked = false;
        }

        function button(createFails as Boolean) as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    if (!createFails) {
                        state = MatchState.PLAYING;
                        period = 1;
                        locked = false;
                    }
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    state = MatchState.PLAYING;
                    period += 1;
                    break;
                case MatchState.SUMMARY:
                    state = MatchState.SAVE_MENU;
                    break;
            }
        }

        function resumeTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.PLAYING;
            }
        }

        function stopTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.SUMMARY;
                locked = false;
            }
        }

        function endHalf() as Void {
            if (state != MatchState.PLAYING && state != MatchState.PAUSED) {
                return;
            }
            if (period < numPeriods) {
                state = MatchState.HALFTIME;
            } else {
                state = MatchState.SUMMARY;
                locked = false;
            }
        }

        function summaryDone() as Void {
            if (state == MatchState.SUMMARY) {
                state = MatchState.SAVE_MENU;
            }
        }

        // End Match in Halftime (Req 7.8): Summary, nothing else changes.

        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                state = MatchState.SUMMARY;
                locked = false;
                endedAtHt = true;
            }

        }


        // After End Match, Resume returns to Halftime (Req 6.10); Number of

        // Periods is raised to Period + 1 if it was lowered to Period.

        function resumeChosen() as Void {
            if (state == MatchState.SAVE_MENU && endedAtHt) {
                state = MatchState.HALFTIME;
                endedAtHt = false;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                }
            } else if (state == MatchState.SAVE_MENU) {
                state = MatchState.PLAYING;
            }
        }

        // Save/Discard: true if the Session ends.
        function finish(success as Boolean) as Boolean {
            if (state == MatchState.SAVE_MENU && success) {
                reset();
                return true;
            }
            return false;
        }

        function setLocked(on as Boolean) as Void {
            if (!on) {
                locked = false;
            } else if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.HALFTIME) {
                locked = true;
            }
        }

        function numPeriodsOk(v as Number) as Boolean {
            var lo = minNumPeriods();
            if (lo < 1) {
                lo = 1;
            }
            return v >= lo && v <= 4;
        }

        // Design: valid positions are Numbers 0..4 (None, GK, DEF, MID, FWD).
        function positionOk(v as Object?) as Boolean {
            return v instanceof Number && (v as Number) >= 0 && (v as Number) <= 4;
        }
    }


    const ITERATIONS_PER_TEST = 25;
    const STEPS = 60;
    const SEED = 170000;

    function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                  msg as String) as Boolean {
        logger.error("Property 17 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
        return false;
    }

    function eqStats(x as PeriodStats, y as PeriodStats) as Boolean {
        return x.period == y.period && x.durationMs == y.durationMs && x.stoppageMs == y.stoppageMs
            && x.playingMs == y.playingMs && x.distanceM == y.distanceM && x.avgHr == y.avgHr
            && x.maxHr == y.maxHr && x.maxSpeedMps == y.maxSpeedMps;
    }

    // Every output other than Position must agree between A and B.
    function compareTwins(a as Rig, b as Rig) as String? {
        var ca = a.ctl;
        var cb = b.ctl;
        if (ca.getState() != cb.getState() || ca.getPeriod() != cb.getPeriod()
                || ca.endReason() != cb.endReason()) {
            return "state/period/endReason differ: A " + ca.getState() + "/" + ca.getPeriod() + "/"
                + ca.endReason() + " B " + cb.getState() + "/" + cb.getPeriod() + "/" + cb.endReason();
        }
        if (ca.isLocked() != cb.isLocked() || ca.startFailed() != cb.startFailed()) {
            return "lock/startFailed differ";
        }
        if (ca.clockMs() != cb.clockMs() || ca.stoppageMs() != cb.stoppageMs()) {
            return "clock differs: A " + ca.clockMs() + " B " + cb.clockMs();
        }
        if (ca.periodPlayingMs() != cb.periodPlayingMs() || ca.totalPlayingMs() != cb.totalPlayingMs()
                || ca.halftimeMs() != cb.halftimeMs() || ca.minNumPeriods() != cb.minNumPeriods()) {
            return "playing/halftime/minNumPeriods differ";
        }
        if (ca.homeScore() != cb.homeScore() || ca.awayScore() != cb.awayScore()
                || ca.scoreEnabled() != cb.scoreEnabled()) {
            return "score differs";
        }
        if (a.alr.endOfHalfCount != b.alr.endOfHalfCount || a.alr.goalTickCount != b.alr.goalTickCount) {
            return "alerts differ: A " + a.alr.endOfHalfCount + "/" + a.alr.goalTickCount
                + " B " + b.alr.endOfHalfCount + "/" + b.alr.goalTickCount;
        }
        if (a.gps.enabled != b.gps.enabled || a.gps.enableCalls != b.gps.enableCalls
                || a.gps.disableCalls != b.gps.disableCalls) {
            return "GPS differs";
        }
        var ra = a.rec;
        var rb = b.rec;
        if (ra.started != rb.started || ra.recording != rb.recording || ra.saved != rb.saved
                || ra.discarded != rb.discarded || ra.timerMs() != rb.timerMs()) {
            return "recorder status differs";
        }
        if (ra.lapPeriod != rb.lapPeriod || ra.lapStoppageSec != rb.lapStoppageSec) {
            return "lap fields differ";
        }
        if (ra.halfLen != rb.halfLen || ra.numPeriods != rb.numPeriods || ra.home != rb.home
                || ra.away != rb.away) {
            return "non-position session fields differ";
        }
        if (ra.closedLaps.size() != rb.closedLaps.size()) {
            return "closed lap count differs";
        }
        for (var i = 0; i < ra.closedLaps.size(); i++) {
            if (ra.closedLaps[i][0] != rb.closedLaps[i][0] || ra.closedLaps[i][1] != rb.closedLaps[i][1]) {
                return "closed lap " + i + " differs";
            }
        }
        var sa = ca.periodStats();
        var sb = cb.periodStats();
        if (sa.size() != sb.size()) {
            return "periodStats count differs";
        }
        for (var j = 0; j < sa.size(); j++) {
            if (!eqStats(sa[j], sb[j])) {
                return "periodStats " + j + " differ";
            }
        }
        if (ca.snapshot().timerTimeMs != cb.snapshot().timerTimeMs
                || ca.snapshot().distanceM != cb.snapshot().distanceM) {
            return "snapshot differs";
        }
        // Recorder call logs without setSessionFields.
        while (true) {
            var x = a.nextOtherCall();
            var y = b.nextOtherCall();
            if (x == null && y == null) {
                break;
            }
            if (x == null || y == null || !(x as String).equals(y as String)) {
                return "recorder call differs: A " + x + " B " + y;
            }
        }
        return null;
    }

    // B against the reference model.
    function checkModel(b as Rig, m as Model, aPushes as Number) as String? {
        var c = b.ctl;
        if (c.getState() != m.state || c.getPeriod() != m.period) {
            return "B state/period " + c.getState() + "/" + c.getPeriod() + " != model "
                + m.state + "/" + m.period;
        }
        if (m.inSession() && b.rec.position != m.position) {
            return "recorder position " + b.rec.position + " != " + m.position + " in Session";
        }
        if (b.settings.position() != m.position) {
            return "setting " + b.settings.position() + " != " + m.position;
        }
        if (b.sessionPushes != aPushes + m.extraPushes) {
            return "B setSessionFields " + b.sessionPushes + " != A " + aPushes + " + " + m.extraPushes;
        }
        return null;
    }

    // Position change on B only. Returns the op, or "!" + error.
    function stepPosition(rng as Prng, b as Rig, m as Model) as String {
        var a = rng.intIn(-1, 6);
        var v = a == 6 ? null : a;
        var op = "position " + v;
        var callsBefore = b.rec.calls.size();
        var storedBefore = b.store.data.get("position");
        var ok = b.ctl.applyPosition(v);
        var added = b.rec.calls.size() - callsBefore;
        if (!m.positionOk(v)) {
            if (ok) {
                return "!" + op + ": invalid value accepted";
            }
            if (added != 0) {
                return "!" + op + ": rejected value touched the recorder";
            }
            if ((b.store.data.get("position") as Object?) != (storedBefore as Object?)) {
                return "!" + op + ": rejected value stored";
            }
            return op + " rejected";
        }
        if (!ok) {
            return "!" + op + ": valid value rejected";
        }
        m.position = v as Number;
        if ((b.store.data.get("position") as Object?) != m.position) {
            return "!" + op + ": stored " + b.store.data.get("position");
        }
        if (m.inSession()) {
            m.extraPushes++;
            if (added != 1 || !b.rec.calls[callsBefore].equals("setSessionFields")) {
                return "!" + op + ": " + added + " recorder calls during Session, expected 1 push";
            }
            if (b.rec.position != m.position) {
                return "!" + op + ": recorder position " + b.rec.position;
            }
        } else if (added != 0) {
            return "!" + op + ": PreMatch change touched the recorder";
        }
        return op;
    }

    // Same intent on both rigs. Returns the op, or "!" + error.
    function stepBoth(rng as Prng, a as Rig, b as Rig, m as Model) as String {
        var rigs = [a, b] as Array<Rig>;
        var k = rng.intIn(0, 41);
        if (k >= 40) {
            a.ctl.onEndMatchConfirmed();
            b.ctl.onEndMatchConfirmed();
            m.endMatch();
            return "endMatch";
        } else if (k < 9) {
            var cf = m.state == MatchState.PRE_MATCH && rng.intIn(0, 4) == 0;
            for (var i = 0; i < 2; i++) {
                rigs[i].rec.failCreate = cf;
                rigs[i].ctl.onButton();
                rigs[i].rec.failCreate = false;
            }
            var kickoff = m.state == MatchState.PRE_MATCH && !cf;
            m.button(cf);
            if (kickoff && (b.rec.position != m.position || a.rec.position != 0)) {
                return "!kickoff: positions A " + a.rec.position + " B " + b.rec.position
                    + ", expected 0 / " + m.position;
            }
            return "button" + (cf ? " createFail" : "");
        } else if (k < 10) {
            a.ctl.onResumeTapped();
            b.ctl.onResumeTapped();
            m.resumeTap();
            return "resumeTap";
        } else if (k < 11) {
            a.ctl.onStopTapped();
            b.ctl.onStopTapped();
            m.stopTap();
            return "stopTap";
        } else if (k < 15) {
            a.ctl.onEndHalfConfirmed();
            b.ctl.onEndHalfConfirmed();
            m.endHalf();
            return "endHalf";
        } else if (k < 16) {
            a.ctl.onSummaryDone();
            b.ctl.onSummaryDone();
            m.summaryDone();
            return "summaryDone";
        } else if (k < 17) {
            a.ctl.onResumeChosen();
            b.ctl.onResumeChosen();
            m.resumeChosen();
            return "resumeChosen";
        } else if (k < 19) {
            var sf = rng.intIn(0, 2) == 0;
            var res = [false, false] as Array<Boolean>;
            for (var i = 0; i < 2; i++) {
                rigs[i].rec.failSave = sf;
                res[i] = rigs[i].ctl.onSaveChosen();
                rigs[i].rec.failSave = false;
            }
            var ended = m.finish(!sf);
            var op = "save fail=" + sf;
            if (res[0] != res[1] || res[1] != ended) {
                return "!" + op + ": results A " + res[0] + " B " + res[1] + ", model " + ended;
            }
            if (ended && (b.rec.position != m.position || a.rec.position != 0 || !b.rec.saved)) {
                return "!" + op + ": saved positions A " + a.rec.position + " B " + b.rec.position
                    + ", expected 0 / " + m.position;
            }
            return op;
        } else if (k < 20) {
            var df = rng.intIn(0, 2) == 0;
            var dres = [false, false] as Array<Boolean>;
            for (var i = 0; i < 2; i++) {
                rigs[i].rec.failDiscard = df;
                dres[i] = rigs[i].ctl.onDiscardConfirmed();
                rigs[i].rec.failDiscard = false;
            }
            var dEnded = m.finish(!df);
            if (dres[0] != dres[1] || dres[1] != dEnded) {
                return "!discard fail=" + df + ": results differ";
            }
            return "discard fail=" + df;
        } else if (k < 22) {
            var on = rng.bool();
            a.ctl.setLocked(on);
            b.ctl.setLocked(on);
            m.setLocked(on);
            return "setLocked " + on;
        } else if (k < 24) {
            var home = rng.bool();
            a.ctl.onGoal(home);
            b.ctl.onGoal(home);
            return "goal " + home;
        } else if (k < 25) {
            if (a.ctl.onUndoGoal() != b.ctl.onUndoGoal()) {
                return "!undo: results differ";
            }
            return "undo";
        } else if (k < 26) {
            var np = rng.intIn(0, 5);
            var want = m.numPeriodsOk(np);
            var ra = a.ctl.applyNumPeriods(np);
            var rb = b.ctl.applyNumPeriods(np);
            if (ra != rb || rb != want) {
                return "!numPeriods " + np + ": results A " + ra + " B " + rb + ", model " + want;
            }
            if (want) {
                m.numPeriods = np;
            }
            return "numPeriods " + np;
        } else if (k < 28) {
            var len = rng.intIn(0, 61);
            if (a.ctl.applyHalfLength(len) != b.ctl.applyHalfLength(len)) {
                return "!halfLength " + len + ": results differ";
            }
            return "halfLength " + len;
        } else if (k < 29) {
            var se = rng.bool();
            a.ctl.applyScoreEnabled(se);
            b.ctl.applyScoreEnabled(se);
            return "scoreEnabled " + se;
        } else if (k < 30) {
            var hr = rng.intIn(0, 3) == 0 ? null : rng.intIn(60, 200);
            var dist = rng.intIn(0, 3) == 0 ? null : rng.intIn(0, 12000).toFloat();
            var spd = rng.intIn(0, 3) == 0 ? null : rng.intIn(0, 90) / 10.0;
            for (var i = 0; i < 2; i++) {
                rigs[i].met.hr = hr;
                rigs[i].met.distanceM = dist;
                rigs[i].met.speedMps = spd;
            }
            return "metrics hr=" + hr + " d=" + dist + " v=" + spd;
        } else if (k < 32) {
            a.ctl.tick();
            b.ctl.tick();
            return "tick";
        } else if (k < 34) {
            var over = a.settings.halfLength() * 60000 + rng.intIn(0, 10 * 60000);
            a.time.advance(over);
            b.time.advance(over);
            a.ctl.tick();
            b.ctl.tick();
            return "overrun " + over;
        } else if (k == 34 && rng.intIn(0, 3) == 0) {
            var wasSession = m.inSession();
            a.ctl.onAppExit();
            b.ctl.onAppExit();
            if (wasSession) {
                m.reset();
                if (b.rec.position != m.position || a.rec.position != 0 || !b.rec.saved) {
                    return "!appExit: saved positions A " + a.rec.position + " B " + b.rec.position
                        + ", expected 0 / " + m.position;
                }
            }
            return "appExit";
        }
        var ms = rng.intIn(0, 3) == 0 ? rng.intIn(0, 1000) : rng.intIn(0, 10 * 60000);
        var t = rng.bool();
        for (var i = 0; i < 2; i++) {
            rigs[i].time.advance(ms);
            if (t) {
                rigs[i].ctl.tick();
            }
        }
        return "advance " + ms + (t ? " +tick" : "");
    }

    // Runs iterations [from, from + count) of the property.
    function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
        var inSessionChanges = 0;
        var kickoffs = 0;
        for (var it = from; it < from + count; it++) {
            var seed = SEED + it;
            var rng = new Prng(seed);
            var t0 = rng.intIn(0, 1000000);
            var a = new Rig(t0);
            var b = new Rig(t0);
            var m = new Model();
            for (var s = 1; s <= STEPS; s++) {
                var op;
                var wasSession = m.inSession();
                var wasPreMatch = m.state == MatchState.PRE_MATCH;
                var pushesBefore = m.extraPushes;
                if (rng.intIn(0, 5) == 0) {
                    op = stepPosition(rng, b, m);
                } else {
                    op = stepBoth(rng, a, b, m);
                }
                if (op.find("!") == 0) {
                    return fail(logger, seed, s, op.substring(1, op.length()) as String, "step check");
                }
                if (m.extraPushes > pushesBefore && wasSession) {
                    inSessionChanges++;
                }
                if (wasPreMatch && m.state != MatchState.PRE_MATCH) {
                    kickoffs++;
                }
                var err = compareTwins(a, b);
                if (err == null) {
                    err = checkModel(b, m, a.sessionPushes);
                }
                if (err != null) {
                    return fail(logger, seed, s, op, err);
                }
            }
            // The saved value survives a restart (Req 11.2) and equals the last
            // accepted Position.
            var reloaded = new SettingsModel(b.store);
            reloaded.load();
            if (reloaded.position() != m.position) {
                return fail(logger, seed, STEPS, "reload", "reloaded position " + reloaded.position()
                    + " != " + m.position);
            }
        }
        if (inSessionChanges == 0 || kickoffs == 0) {
            logger.error("Property 17: vacuous run in seeds " + (SEED + from) + ".." + (SEED + from + count - 1)
                + " (" + kickoffs + " kickoffs, " + inSessionChanges + " in-Session changes)");
            return false;
        }
        logger.debug("Property 17: " + kickoffs + " kickoffs, " + inSessionChanges + " in-Session changes checked");
        return true;
    }

    (:test)
    function matchControllerP17PositionRecordingSeeds0(logger as Test.Logger) as Boolean {
        return run(logger, 0, ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP17PositionRecordingSeeds1(logger as Test.Logger) as Boolean {
        return run(logger, ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP17PositionRecordingSeeds2(logger as Test.Logger) as Boolean {
        return run(logger, 2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP17PositionRecordingSeeds3(logger as Test.Logger) as Boolean {
        return run(logger, 3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP17PositionRecordingSeeds4(logger as Test.Logger) as Boolean {
        return run(logger, 4 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }
}
