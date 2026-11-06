// Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
//
// For any regulation-only intent sequence with Knockout off from kickoff to
// Save, Discard or exit (ET Length changes included), the controller reaches
// the same state after every step, and FakeRecorder holds the same call log
// (create spec, start, stop, addLap, setLapFields and setSessionFields
// arguments, save, discard) and FakeGps the same call log, as a reference
// model of today's controller kept in this file. The FieldSpec has
// knockoutFields == false and setKnockoutFields is never called.
// **Validates: Requirements 1.10, 11.1, 11.3, 11.4, 11.5, 11.9**
//
// The reference model (Model below) is a compact copy of the controller
// before extra-time-and-penalties: Half Length rules the alert, stoppage and
// "half due"; End half after the last regulation half goes straight to
// Summary(FINISHED); ET Length is a stored setting with no Match effect; the
// FULL_TIME / SHOOTOUT intents do not exist (here they must be no-ops).
//
// After every step the test compares the controller with the model: state,
// Period, end reason, lock, start failure, Match Clock, stoppage, halftime
// timer, Period Length, Number of Periods and its minimum, last-Period and
// half-due flags, score, alert and goal-tick counts, settings, the knockout
// read model (no ET, no Shootout, nothing decided), the GPS calls, every new
// recorder call name, the last lap and session field arguments (each step
// makes at most one call of each, so every argument is checked), the closed
// laps and the FieldSpec of each kickoff.
//
// Each iteration builds its own Prng from (SEED + iteration), so a failing
// seed replays exactly. Iterations are split by seed range across several
// (:test) functions to stay under the simulator watchdog. Strings are built
// only on failure.
import Toybox.Lang;
import Toybox.Test;

// One module per file: a single member of the globals module (limit 253).
(:test)
module KnockoutOffPreservationProp {
    const ITERATIONS_PER_TEST = 20;
    const RANDOM_STEPS = 32;
    const FINAL_STEPS = 8;
    const SEED = 90900;

    // Op codes (names only for failure messages).
    const OP_BUTTON = 0;
    const OP_RESUME_TAP = 1;
    const OP_STOP_TAP = 2;
    const OP_END_HALF = 3;
    const OP_END_MATCH = 4;
    const OP_SUMMARY_DONE = 5;
    const OP_RESUME = 6;
    const OP_SAVE = 7;
    const OP_DISCARD = 8;
    const OP_GOAL = 9;
    const OP_UNDO = 10;
    const OP_LOCK = 11;
    const OP_HALF_LEN = 12;
    const OP_ET_LEN = 13;
    const OP_NUM_PERIODS = 14;
    const OP_POSITION = 15;
    const OP_SCORE_ON = 16;
    const OP_CLOCK_DOWN = 17;
    const OP_TICK = 18;
    const OP_OVERRUN = 19;
    const OP_EXIT = 20;
    const OP_EXTRA_TIME = 21;
    const OP_PENALTIES = 22;
    const OP_KICK = 23;
    const OP_UNDO_KICK = 24;
    const OP_END_SHOOTOUT = 25;
    const OP_FT_END_MATCH = 26;
    const OP_ADVANCE = 27;

    function opName(op as Number) as String {
        var names = ["button", "resumeTap", "stopTap", "endHalf", "endMatch", "summaryDone",
            "resumeChosen", "save", "discard", "goal", "undoGoal", "setLocked", "halfLength",
            "etLength", "numPeriods", "position", "scoreEnabled", "clockDown", "tick", "overrun",
            "appExit", "extraTime", "penalties", "kick", "undoKick", "endShootout",
            "fullTimeEndMatch", "advance"] as Array<String>;
        return op >= 0 && op < names.size() ? names[op] : "op" + op;
    }

    // Controller wired to fakes, Knockout off (the default).
    class Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        // Recorder calls and closed laps already compared.
        var callIdx as Number = 0;
        var lapIdx as Number = 0;
        // Last op and its argument (for the failure message).
        var op as Number = -1;
        var arg as Object? = null;

        function initialize(startMs as Number) {
            time = new FakeTime(startMs);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }
    }

    // Reference model of today's controller (pre extra-time-and-penalties)
    // and of the port calls it makes. Session timer rule from
    // in-match-focus-loss-hardening (design section 1): start at kickoff and
    // at each Resume, stop at each Summary entry and at exit; no start / stop
    // at Sideline switches, End half or the next kickoff.
    class Model {
        private var _time as FakeTime;
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var period as Number = 0;
        var endReason as MatchState.EndReason? = null;
        var locked as Boolean = false;
        var startFailed as Boolean = false;
        // Match Clock.
        var clkAcc as Number = 0;
        var clkStart as Number = 0;
        var clkRun as Boolean = false;
        var alertFired as Boolean = false;
        var alerts as Number = 0;
        var goalTicks as Number = 0;
        var htStart as Number? = null;
        var htHeld as Number = 0;
        // Score of this Match (hasScore: score on at kickoff).
        var hasScore as Boolean = false;
        var home as Number = 0;
        var away as Number = 0;
        var goals as Array<Boolean> = [] as Array<Boolean>;
        // Settings mirror (defaults).
        var halfLen as Number = 45;
        var numPeriods as Number = 2;
        var position as Number = 0;
        var scoreSetting as Boolean = true;
        var clockDown as Boolean = true;
        var etLen as Number = 15;
        // Expected recorder log and last field arguments.
        var calls as Array<String> = [] as Array<String>;
        var closedLaps as Array<Array<Number?>> = [] as Array<Array<Number?>>;
        var lapPeriod as Number? = null;
        var lapStop as Number? = null;
        var sHalf as Number? = null;
        var sNum as Number? = null;
        var sPos as Number? = null;
        var sHome as Number? = null;
        var sAway as Number? = null;
        // Expected GPS calls.
        var gpsOn as Boolean = false;
        var gpsEn as Number = 0;
        var gpsDis as Number = 0;
        // Coverage counters.
        var kickoffs as Number = 0;
        var halftimes as Number = 0;
        var finishes as Number = 0;
        var sessionsEnded as Number = 0;

        function initialize(time as FakeTime) {
            _time = time;
        }

        function clock() as Number {
            return clkRun ? clkAcc + (_time.nowMs() - clkStart) : clkAcc;
        }
        private function _clkStart() as Void {
            if (!clkRun) {
                clkStart = _time.nowMs();
                clkRun = true;
            }
        }
        private function _clkStop() as Void {
            if (clkRun) {
                clkAcc += _time.nowMs() - clkStart;
                clkRun = false;
            }
        }
        private function _clkReset() as Void {
            clkAcc = 0;
            clkStart = 0;
            clkRun = false;
        }

        function stoppageMs() as Number {
            var s = clock() - halfLen * 60000;
            return s > 0 ? s : 0;
        }
        function halftimeMs() as Number {
            var t = htStart;
            return (state == MatchState.HALFTIME && t != null) ? _time.nowMs() - t : 0;
        }
        function inSession() as Boolean {
            return state != MatchState.PRE_MATCH;
        }
        function inPeriod() as Boolean {
            return state == MatchState.PLAYING || state == MatchState.PAUSED;
        }
        function minNumPeriods() as Number {
            if (inPeriod() || state == MatchState.SUMMARY || state == MatchState.SAVE_MENU) {
                return period;
            }
            if (state == MatchState.HALFTIME) {
                return period + 1;
            }
            return 1;
        }

        private function _setLapFields() as Void {
            calls.add("setLapFields");
            lapPeriod = period;
            var ms = stoppageMs();
            var s = ms <= 0 ? 0 : ms / 1000;
            lapStop = s > 65535 ? 65535 : s;
        }
        private function _pushSession() as Void {
            calls.add("setSessionFields");
            sHalf = halfLen;
            sNum = numPeriods;
            sPos = position;
            sHome = hasScore ? home : null;
            sAway = hasScore ? away : null;
        }
        private function _closeLap() as Void {
            closedLaps.add([lapPeriod, lapStop] as Array<Number?>);
        }
        private function _gpsEnable() as Void {
            gpsEn++;
            gpsOn = true;
        }
        private function _gpsDisable() as Void {
            gpsDis++;
            gpsOn = false;
        }
        private function _reset() as Void {
            state = MatchState.PRE_MATCH;
            period = 0;
            endReason = null;
            locked = false;
            htStart = null;
            htHeld = 0;
            alertFired = false;
            _clkReset();
            hasScore = false;
            home = 0;
            away = 0;
            goals = [] as Array<Boolean>;
            sessionsEnded++;
        }

        function button(createFails as Boolean) as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    calls.add("create");
                    if (createFails) {
                        startFailed = true;
                        return;
                    }
                    startFailed = false;
                    hasScore = scoreSetting;
                    home = 0;
                    away = 0;
                    goals = [] as Array<Boolean>;
                    endReason = null;
                    locked = false;
                    htStart = null;
                    htHeld = 0;
                    _pushSession();
                    calls.add("start");
                    period = 1;
                    _clkReset();
                    _clkStart();
                    alertFired = false;
                    _gpsEnable();
                    state = MatchState.PLAYING;
                    kickoffs++;
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    _setLapFields();
                    calls.add("addLap");
                    _closeLap();
                    period += 1;
                    _clkReset();
                    _clkStart();
                    alertFired = false;
                    htStart = null;
                    _gpsEnable();
                    state = MatchState.PLAYING;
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
                endReason = MatchState.STOPPED;
                locked = false;
                calls.add("stop");
                state = MatchState.SUMMARY;
            }
        }

        function summaryDone() as Void {
            if (state == MatchState.SUMMARY) {
                state = MatchState.SAVE_MENU;
            }
        }

        // Today: p < n goes to Halftime, otherwise Summary(FINISHED).
        function endHalf() as Void {
            if (!inPeriod()) {
                return;
            }
            if (period < numPeriods) {
                _setLapFields();
                _clkStop();
                _gpsDisable();
                htStart = _time.nowMs();
                state = MatchState.HALFTIME;
                halftimes++;
            } else {
                _clkStop();
                _setLapFields();
                endReason = MatchState.FINISHED;
                locked = false;
                calls.add("stop");
                state = MatchState.SUMMARY;
                finishes++;
            }
        }

        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                htHeld = halftimeMs();
                htStart = null;
                endReason = MatchState.ENDED_AT_HALFTIME;
                locked = false;
                calls.add("stop");
                state = MatchState.SUMMARY;
            }
        }

        function resumeChosen() as Void {
            if (state != MatchState.SAVE_MENU) {
                return;
            }
            if (endReason == MatchState.ENDED_AT_HALFTIME) {
                htStart = _time.nowMs() - htHeld;
                htHeld = 0;
                endReason = null;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                    _pushSession();
                }
                calls.add("start");
                state = MatchState.HALFTIME;
                return;
            }
            if (endReason == MatchState.FINISHED) {
                _clkStart();
            }
            calls.add("start");
            endReason = null;
            state = MatchState.PLAYING;
        }

        function save(fails as Boolean) as Boolean {
            if (state != MatchState.SAVE_MENU) {
                return false;
            }
            _setLapFields();
            _pushSession();
            calls.add("save");
            if (fails) {
                return false;
            }
            _closeLap();
            _gpsDisable();
            _reset();
            return true;
        }

        function discard(fails as Boolean) as Boolean {
            if (state != MatchState.SAVE_MENU) {
                return false;
            }
            calls.add("discard");
            if (fails) {
                return false;
            }
            _gpsDisable();
            _reset();
            return true;
        }

        function tick() as Void {
            if (clkRun && !alertFired && clock() >= halfLen * 60000) {
                alertFired = true;
                alerts++;
            }
        }

        function setLocked(on as Boolean) as Void {
            if (!on) {
                locked = false;
            } else if (inPeriod() || state == MatchState.HALFTIME) {
                locked = true;
            }
        }

        function goal(h as Boolean) as Void {
            if (!hasScore || locked || !inPeriod()) {
                return;
            }
            if (h) {
                home++;
            } else {
                away++;
            }
            goals.add(h);
            goalTicks++;
            _pushSession();
        }

        function undoGoal() as Boolean {
            var n = goals.size();
            if (!hasScore || !inPeriod() || n == 0) {
                return false;
            }
            if (goals[n - 1]) {
                home--;
            } else {
                away--;
            }
            goals = goals.slice(0, n - 1);
            _pushSession();
            return true;
        }

        function applyHalfLength(v as Number) as Boolean {
            if (v < 1 || v > 60) {
                return false;
            }
            halfLen = v;
            if (halfLen * 60000 > clock()) {
                alertFired = false;
            }
            // A Half Length below the ET Length lowers the ET Length (no ET
            // Half and no knockout fields with Knockout off).
            if (etLen > halfLen) {
                etLen = halfLen;
            }
            if (inSession()) {
                _pushSession();
            }
            return true;
        }

        // Today ET Length is only a stored setting, 1..Half Length.
        function applyEtLength(v as Number) as Boolean {
            if (v < 1 || v > halfLen) {
                return false;
            }
            etLen = v;
            return true;
        }

        function applyNumPeriods(v as Number) as Boolean {
            var lo = minNumPeriods();
            if (lo < 1) {
                lo = 1;
            }
            if (v < lo || v > 4) {
                return false;
            }
            numPeriods = v;
            if (inSession()) {
                _pushSession();
            }
            return true;
        }

        function applyPosition(v as Number) as Boolean {
            if (v < 0 || v > 4) {
                return false;
            }
            position = v;
            if (inSession()) {
                _pushSession();
            }
            return true;
        }

        function appExit() as Void {
            if (inSession()) {
                _setLapFields();
                _pushSession();
                calls.add("stop");
                calls.add("save");
                _closeLap();
                _reset();
            }
            _gpsDisable();
        }
    }

    function tail(a as Array<String>, from as Number) as String {
        var s = "";
        for (var i = from; i < a.size(); i++) {
            s += (i > from ? "," : "") + a[i];
        }
        return "[" + s + "]";
    }

    // Controller and fakes against the model. Null when they agree.
    function check(r as Rig, m as Model) as String? {
        var c = r.ctl;
        if (c.getState() != m.state || c.getPeriod() != m.period || c.endReason() != m.endReason) {
            return "state/period/endReason " + c.getState() + "/" + c.getPeriod() + "/" + c.endReason()
                + " != model " + m.state + "/" + m.period + "/" + m.endReason;
        }
        if (c.isLocked() != m.locked || c.startFailed() != m.startFailed) {
            return "lock/startFailed " + c.isLocked() + "/" + c.startFailed() + " != model "
                + m.locked + "/" + m.startFailed;
        }
        if (c.clockMs() != m.clock() || c.stoppageMs() != m.stoppageMs()) {
            return "clock/stoppage " + c.clockMs() + "/" + c.stoppageMs() + " != model "
                + m.clock() + "/" + m.stoppageMs();
        }
        if (c.halftimeMs() != m.halftimeMs()) {
            return "halftimeMs " + c.halftimeMs() + " != model " + m.halftimeMs();
        }
        if (c.periodLengthMin() != m.halfLen || c.numPeriods() != m.numPeriods
                || c.minNumPeriods() != m.minNumPeriods()) {
            return "periodLength/numPeriods/min " + c.periodLengthMin() + "/" + c.numPeriods() + "/"
                + c.minNumPeriods() + " != model " + m.halfLen + "/" + m.numPeriods + "/" + m.minNumPeriods();
        }
        // Today: last Period iff p >= n; half due in Playing at Half Length.
        if (c.isLastPeriod() != (m.inSession() && m.period >= m.numPeriods)
                || c.endHalfDue() != (m.state == MatchState.PLAYING && m.clock() >= m.halfLen * 60000)) {
            return "isLastPeriod/endHalfDue " + c.isLastPeriod() + "/" + c.endHalfDue();
        }
        if (c.scoreEnabled() != m.hasScore || c.homeScore() != (m.hasScore ? m.home : null)
                || c.awayScore() != (m.hasScore ? m.away : null)) {
            return "score " + c.scoreEnabled() + " " + c.homeScore() + "-" + c.awayScore() + " != model "
                + m.hasScore + " " + m.home + "-" + m.away;
        }
        if (r.alr.endOfHalfCount != m.alerts || c.alertCount() != m.alerts
                || r.alr.goalTickCount != m.goalTicks) {
            return "alerts/goalTicks " + r.alr.endOfHalfCount + "/" + r.alr.goalTickCount + " != model "
                + m.alerts + "/" + m.goalTicks;
        }
        if (r.alr.shootoutDecidedCount != 0 || c.decidedCount() != 0 || c.etPlayed()
                || c.shootout() != null || c.offersExtraTime()) {
            return "knockout read model not idle: decided " + c.decidedCount() + " etPlayed " + c.etPlayed()
                + " shootout " + (c.shootout() != null) + " offersExtraTime " + c.offersExtraTime();
        }
        var s = r.settings;
        if (s.knockout() || s.halfLength() != m.halfLen || s.etLength() != m.etLen
                || s.position() != m.position || s.scoreEnabled() != m.scoreSetting
                || s.clockDown() != m.clockDown) {
            return "settings differ (knockout " + s.knockout() + ", et " + s.etLength() + " vs " + m.etLen + ")";
        }
        var g = r.gps;
        if (g.enabled != m.gpsOn || g.enableCalls != m.gpsEn || g.disableCalls != m.gpsDis) {
            return "GPS " + g.enabled + " " + g.enableCalls + "/" + g.disableCalls + " != model "
                + m.gpsOn + " " + m.gpsEn + "/" + m.gpsDis;
        }
        // Recorder call log: only the calls added since the last check.
        var rc = r.rec.calls;
        var mc = m.calls;
        var from = r.callIdx;
        var bad = rc.size() != mc.size();
        for (var i = from; !bad && i < rc.size(); i++) {
            bad = !rc[i].equals(mc[i]);
        }
        if (bad) {
            return "recorder log " + tail(rc, from) + " != model " + tail(mc, from);
        }
        r.callIdx = rc.size();
        var rec = r.rec;
        if (rec.lapPeriod != m.lapPeriod || rec.lapStoppageSec != m.lapStop) {
            return "lap fields " + rec.lapPeriod + "/" + rec.lapStoppageSec + " != model "
                + m.lapPeriod + "/" + m.lapStop;
        }
        if (rec.halfLen != m.sHalf || rec.numPeriods != m.sNum || rec.position != m.sPos
                || rec.home != m.sHome || rec.away != m.sAway) {
            return "session fields " + rec.halfLen + "/" + rec.numPeriods + "/" + rec.position + "/"
                + rec.home + "/" + rec.away + " != model " + m.sHalf + "/" + m.sNum + "/" + m.sPos + "/"
                + m.sHome + "/" + m.sAway;
        }
        if (rec.etLen != null || rec.penHome != null || rec.penAway != null) {
            return "knockout fields written: " + rec.etLen + "/" + rec.penHome + "/" + rec.penAway;
        }
        var rl = rec.closedLaps;
        if (rl.size() != m.closedLaps.size()) {
            return "closed laps " + rl.size() + " != model " + m.closedLaps.size();
        }
        for (var j = r.lapIdx; j < rl.size(); j++) {
            if (rl[j][0] != m.closedLaps[j][0] || rl[j][1] != m.closedLaps[j][1]) {
                return "closed lap " + j + ": " + rl[j][0] + "/" + rl[j][1] + " != model "
                    + m.closedLaps[j][0] + "/" + m.closedLaps[j][1];
            }
        }
        r.lapIdx = rl.size();
        return null;
    }

    // Runs one op on controller and model. allowFail: Save/Discard/create may
    // be made to fail. Returns an error, or null.
    function doOp(op as Number, rng as Prng, r as Rig, m as Model, allowFail as Boolean) as String? {
        var c = r.ctl;
        r.op = op;
        r.arg = null;
        var got = false;
        if (op == OP_BUTTON) {
            var kickoff = m.state == MatchState.PRE_MATCH;
            var cf = allowFail && kickoff && rng.intIn(0, 5) == 0;
            r.arg = cf;
            r.rec.failCreate = cf;
            c.onButton();
            r.rec.failCreate = false;
            m.button(cf);
            if (kickoff && !cf) {
                var spec = r.rec.createdFields;
                if (spec == null || spec.knockoutFields || spec.scoreFields != m.hasScore) {
                    return "kickoff FieldSpec wrong (knockoutFields must be false)";
                }
            }
        } else if (op == OP_RESUME_TAP) {
            c.onResumeTapped();
            m.resumeTap();
        } else if (op == OP_STOP_TAP) {
            c.onStopTapped();
            m.stopTap();
        } else if (op == OP_END_HALF) {
            c.onEndHalfConfirmed();
            m.endHalf();
        } else if (op == OP_END_MATCH) {
            c.onEndMatchConfirmed();
            m.endMatch();
        } else if (op == OP_SUMMARY_DONE) {
            c.onSummaryDone();
            m.summaryDone();
        } else if (op == OP_RESUME) {
            c.onResumeChosen();
            m.resumeChosen();
        } else if (op == OP_SAVE) {
            var sf = allowFail && rng.intIn(0, 3) == 0;
            r.arg = sf;
            r.rec.failSave = sf;
            got = c.onSaveChosen();
            r.rec.failSave = false;
            if (got != m.save(sf)) {
                return "onSaveChosen returned " + got;
            }
        } else if (op == OP_DISCARD) {
            var df = allowFail && rng.intIn(0, 3) == 0;
            r.arg = df;
            r.rec.failDiscard = df;
            got = c.onDiscardConfirmed();
            r.rec.failDiscard = false;
            if (got != m.discard(df)) {
                return "onDiscardConfirmed returned " + got;
            }
        } else if (op == OP_GOAL) {
            var h = rng.bool();
            r.arg = h;
            c.onGoal(h);
            m.goal(h);
        } else if (op == OP_UNDO) {
            got = c.onUndoGoal();
            if (got != m.undoGoal()) {
                return "onUndoGoal returned " + got;
            }
        } else if (op == OP_LOCK) {
            var on = rng.intIn(0, 2) != 0;
            r.arg = on;
            c.setLocked(on);
            m.setLocked(on);
        } else if (op == OP_HALF_LEN) {
            var hl = rng.intIn(0, 61);
            r.arg = hl;
            if (c.applyHalfLength(hl) != m.applyHalfLength(hl)) {
                return "applyHalfLength result differs";
            }
        } else if (op == OP_ET_LEN) {
            var el = rng.intIn(-1, m.halfLen + 2);
            r.arg = el;
            if (c.applyEtLength(el) != m.applyEtLength(el)) {
                return "applyEtLength result differs";
            }
        } else if (op == OP_NUM_PERIODS) {
            var np = rng.intIn(0, 5);
            r.arg = np;
            if (c.applyNumPeriods(np) != m.applyNumPeriods(np)) {
                return "applyNumPeriods result differs";
            }
        } else if (op == OP_POSITION) {
            var pos = rng.intIn(-1, 5);
            r.arg = pos;
            if (c.applyPosition(pos) != m.applyPosition(pos)) {
                return "applyPosition result differs";
            }
        } else if (op == OP_SCORE_ON) {
            var so = rng.bool();
            r.arg = so;
            if (!c.applyScoreEnabled(so)) {
                return "applyScoreEnabled rejected";
            }
            m.scoreSetting = so;
        } else if (op == OP_CLOCK_DOWN) {
            var cd = rng.bool();
            r.arg = cd;
            if (!c.applyClockDown(cd)) {
                return "applyClockDown rejected";
            }
            m.clockDown = cd;
        } else if (op == OP_TICK) {
            c.tick();
            m.tick();
        } else if (op == OP_OVERRUN) {
            var over = m.halfLen * 60000 - m.clock() + rng.intIn(0, 5 * 60000);
            if (over < 0) {
                over = rng.intIn(0, 60000);
            }
            r.arg = over;
            r.time.advance(over);
            c.tick();
            m.tick();
        } else if (op == OP_EXIT) {
            c.onAppExit();
            m.appExit();
        // FULL_TIME / SHOOTOUT intents: unreachable with Knockout off, so
        // today's Match never sees them; they must change nothing.
        } else if (op == OP_EXTRA_TIME) {
            c.onExtraTimeChosen();
        } else if (op == OP_PENALTIES) {
            c.onPenaltiesChosen();
        } else if (op == OP_KICK) {
            c.onKick(rng.bool(), rng.bool());
        } else if (op == OP_UNDO_KICK) {
            if (c.onUndoKick()) {
                return "onUndoKick returned true";
            }
        } else if (op == OP_END_SHOOTOUT) {
            c.onEndShootoutConfirmed();
        } else if (op == OP_FT_END_MATCH) {
            c.onFullTimeEndMatch();
        } else {
            var ms = rng.intIn(0, 3) == 0 ? rng.intIn(0, 1000) : rng.intIn(0, 8 * 60000);
            r.arg = ms;
            r.time.advance(ms);
            if (rng.bool()) {
                c.tick();
                m.tick();
            }
        }
        return null;
    }

    // Random op with weights out of 64.
    function randomOp(rng as Prng) as Number {
        var k = rng.intIn(0, 63);
        if (k < 7) { return OP_BUTTON; }
        if (k < 9) { return OP_RESUME_TAP; }
        if (k < 10) { return OP_STOP_TAP; }
        if (k < 15) { return OP_END_HALF; }
        if (k < 17) { return OP_END_MATCH; }
        if (k < 18) { return OP_SUMMARY_DONE; }
        if (k < 20) { return OP_RESUME; }
        if (k < 22) { return OP_SAVE; }
        if (k < 23) { return OP_DISCARD; }
        if (k < 26) { return OP_GOAL; }
        if (k < 27) { return OP_UNDO; }
        if (k < 29) { return OP_LOCK; }
        if (k < 30) { return OP_HALF_LEN; }
        if (k < 32) { return OP_ET_LEN; }
        if (k < 33) { return OP_NUM_PERIODS; }
        if (k < 34) { return OP_POSITION; }
        if (k < 35) { return OP_SCORE_ON; }
        if (k < 36) { return OP_CLOCK_DOWN; }
        if (k < 38) { return OP_TICK; }
        if (k < 43) { return OP_OVERRUN; }
        if (k < 44) { return rng.intIn(0, 2) == 0 ? OP_EXIT : OP_TICK; }
        if (k < 50) { return OP_EXTRA_TIME + (k - 44); }   // 21..26
        return OP_ADVANCE;
    }

    // Op that moves the Match towards its end: exit, or Save / Discard
    // through Summary and the Save menu.
    function finalOp(m as Model, mode as Number) as Number {
        if (mode == 0) {
            return OP_EXIT;
        }
        switch (m.state) {
            case MatchState.PLAYING:
            case MatchState.PAUSED:
                return OP_END_HALF;
            case MatchState.HALFTIME:
                return OP_END_MATCH;
            case MatchState.SUMMARY:
                return OP_SUMMARY_DONE;
        }
        return mode == 1 ? OP_SAVE : OP_DISCARD;
    }

    function fail(logger as Test.Logger, seed as Number, step as Number, r as Rig, msg as String) as Boolean {
        logger.error("Property 9 failed: seed " + seed + ", step " + step + " (" + opName(r.op)
            + (r.arg != null ? " " + r.arg : "") + "): " + msg);
        return false;
    }

    // Iterations [from, from + count): kickoff, random steps, then exit, Save
    // or Discard.
    function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
        var kickoffs = 0;
        var halftimes = 0;
        var finishes = 0;
        var ended = 0;
        var alerts = 0;
        for (var it = from; it < from + count; it++) {
            var seed = SEED + it;
            var rng = new Prng(seed);
            var r = new Rig(rng.intIn(0, 1000000));
            var m = new Model(r.time);
            if (r.settings.knockout()) {
                return fail(logger, seed, 0, r, "Knockout is on at start");
            }
            var err = doOp(OP_BUTTON, rng, r, m, false);
            if (err == null) {
                err = check(r, m);
            }
            if (err != null) {
                return fail(logger, seed, 0, r, err);
            }
            var step;
            for (step = 1; step <= RANDOM_STEPS; step++) {
                err = doOp(randomOp(rng), rng, r, m, true);
                if (err == null) {
                    err = check(r, m);
                }
                if (err != null) {
                    return fail(logger, seed, step, r, err);
                }
            }
            var mode = rng.intIn(0, 2);
            for (var f = 0; f < FINAL_STEPS && m.state != MatchState.PRE_MATCH; f++) {
                err = doOp(finalOp(m, mode), rng, r, m, false);
                if (err == null) {
                    err = check(r, m);
                }
                if (err != null) {
                    return fail(logger, seed, step + f, r, err);
                }
            }
            if (m.state != MatchState.PRE_MATCH) {
                return fail(logger, seed, step + FINAL_STEPS, r, "Match did not end (state " + m.state + ")");
            }
            if (r.rec.count("setKnockoutFields") != 0) {
                return fail(logger, seed, step + FINAL_STEPS, r, "setKnockoutFields called");
            }
            kickoffs += m.kickoffs;
            halftimes += m.halftimes;
            finishes += m.finishes;
            ended += m.sessionsEnded;
            alerts += m.alerts;
        }
        if (kickoffs == 0 || halftimes == 0 || finishes == 0 || alerts == 0 || ended < count) {
            logger.error("Property 9: vacuous run in seeds " + (SEED + from) + ".." + (SEED + from + count - 1)
                + " (kickoffs " + kickoffs + ", halftimes " + halftimes + ", finishes " + finishes
                + ", alerts " + alerts + ", ended " + ended + ")");
            return false;
        }
        logger.debug("Property 9: " + kickoffs + " kickoffs, " + halftimes + " halftimes, " + finishes
            + " finishes, " + alerts + " alerts, " + ended + " sessions ended");
        return true;
    }

    // Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
    (:test)
    function knockoutOffPreservationSeeds0(logger as Test.Logger) as Boolean {
        return run(logger, 0, ITERATIONS_PER_TEST);
    }

    // Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
    (:test)
    function knockoutOffPreservationSeeds1(logger as Test.Logger) as Boolean {
        return run(logger, ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    // Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
    (:test)
    function knockoutOffPreservationSeeds2(logger as Test.Logger) as Boolean {
        return run(logger, 2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    // Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
    (:test)
    function knockoutOffPreservationSeeds3(logger as Test.Logger) as Boolean {
        return run(logger, 3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    // Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
    (:test)
    function knockoutOffPreservationSeeds4(logger as Test.Logger) as Boolean {
        return run(logger, 4 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    // Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
    (:test)
    function knockoutOffPreservationSeeds5(logger as Test.Logger) as Boolean {
        return run(logger, 5 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }
}
