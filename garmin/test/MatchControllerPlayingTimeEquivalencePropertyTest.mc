// in-match-focus-loss-hardening task 2: preservation property tests (design
// "Preservation Checking", Properties 9 and 10), written and run on the
// UNFIXED controller before the fix.
//
// The unfixed controller derives Playing Time from the Session timer, which
// runs exactly while the state is PLAYING: started at kickoff, the button out
// of Paused, the Resume tap, the next kickoff and Resume(STOPPED / FINISHED);
// stopped at the press into Paused, End half from Playing, Save, Discard and
// exit. Playing Time per Period is the timer time inside the Period, clamped
// to the Match Clock.
//
// The fixed controller keeps the Session timer running for the whole Match,
// so the expected values cannot come from the recorder. They come from a
// test-only LegacyTimer stopwatch on the same FakeTime, started and stopped
// by this test at today's start() / stop() points, chosen by the intent and
// the model state (never by reading rec.calls), with per-Period baselines:
//   Playing Time = min(clock, timer(now) - timer(beginPeriod)).
// The same check therefore holds for F now and for F' after the fix.
//
// Each trace drives a MatchController through random intents (Sideline
// switches, taps, goals, lock, End half from either state, Halftime, Extra
// time, Full time, Shootout kicks and undo, every Summary entry and Resume,
// Save, Discard, exit, Knockout on or off, new Matches). After every step it
// checks against an independent reference model:
//   - the MatchState, Period, Match Clock and lock follow the intents;
//   - periodPlayingMs(), totalPlayingMs() and every periodStats()[k].playingMs
//     equal the legacy values;
//   - average HR, max HR and max speed per Period equal the values sampled
//     on ticks in PLAYING;
//   - distance variant: FakeMetrics.distanceM changes only while the legacy
//     timer runs, and periodStats()[k].distanceM equals d(end) - d(begin);
//   - rec.closedLaps equals [period, stoppageSec] read from the controller
//     just before each lap boundary (next kickoff, Save, exit);
//   - endOfHalfCount, goalTickCount and shootoutDecidedCount equal the counts
//     the trace produces.
//
// Each trace uses Prng(SEED_BASE + index), so a logged seed replays exactly.
// Traces are split across several (:test) functions to stay under the
// simulator watchdog. Strings are built only on failure.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerPlayingTimeEquivalencePropertyTests {
    const SEED_BASE = 63000;
    const TRACE_STEPS = 50;
    const TRACES_PER_TEST = 20;
    const MAX_KICKS = 30;

    // Stopwatch on the shared FakeTime. Used for the legacy Session timer and
    // for the model Match Clock (same semantics as MatchClock: start() and
    // stop() are idempotent).
    (:test)
    class LegacyTimer {
        var running as Boolean = false;
        private var _time as FakeTime;
        private var _accMs as Number = 0;
        private var _fromMs as Number = 0;
        function initialize(time as FakeTime) {
            _time = time;
        }
        function start() as Void {
            if (!running) {
                _fromMs = _time.nowMs();
                running = true;
            }
        }
        function stop() as Void {
            if (running) {
                _accMs += _time.nowMs() - _fromMs;
                running = false;
            }
        }
        function reset() as Void {
            _accMs = 0;
            running = false;
        }
        function valueMs() as Number {
            return running ? _accMs + (_time.nowMs() - _fromMs) : _accMs;
        }
    }

    // One Period of the reference model: legacy timer baseline, frozen end
    // values once closed, and the HR / speed samples taken in PLAYING.
    (:test)
    class LegacyPeriod {
        var period as Number;
        var open as Boolean = true;
        var baseTimerMs as Number;
        var beginDist as Float?;
        var endTimerMs as Number = 0;
        var endClockMs as Number = 0;
        var endDist as Float? = null;
        var hrSum as Number = 0;
        var hrCount as Number = 0;
        var maxHr as Number? = null;
        var maxSpeed as Float? = null;
        function initialize(p as Number, baseMs as Number, d as Float?) {
            period = p;
            baseTimerMs = baseMs;
            beginDist = d;
        }
    }

    (:test)
    class EqTrace {
        // Rig.
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;

        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var distVariant as Boolean;
        var verbose as Boolean = true;

        // Reference model.
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var period as Number = 0;
        var numPeriods as Number;
        var halfLen as Number;
        var etLen as Number;
        var ko as Boolean;
        var scoreSetting as Boolean;
        var scoreOn as Boolean = false;          // score tracking of this Match
        var locked as Boolean = false;
        var endReason as MatchState.EndReason? = null;
        var alertFired as Boolean = false;
        var timer as LegacyTimer;                // today's Session timer
        var clock as LegacyTimer;                // Match Clock
        var recs as Array<LegacyPeriod>;
        var kicks as Array<Boolean>;             // home flag per Kick
        var expLaps as Array<Array<Number?>>;
        var expEndOfHalf as Number = 0;
        var expGoalTick as Number = 0;
        var expDecided as Number = 0;

        function initialize(s as Number, lg as Test.Logger, dist as Boolean) {
            seed = s;
            logger = lg;
            distVariant = dist;
            rng = new Prng(s);
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
            timer = new LegacyTimer(time);
            clock = new LegacyTimer(time);
            recs = [] as Array<LegacyPeriod>;
            kicks = [] as Array<Boolean>;
            expLaps = [] as Array<Array<Number?>>;

            numPeriods = rng.intIn(1, 2);
            ctl.applyNumPeriods(numPeriods);
            halfLen = rng.intIn(1, 10);
            ctl.applyHalfLength(halfLen);
            etLen = rng.intIn(1, halfLen < 8 ? halfLen : 8);   // ET Length is 1..Half Length
            ctl.applyEtLength(etLen);
            ko = rng.bool();
            ctl.applyKnockout(ko);
            scoreSetting = rng.bool();
            ctl.applyScoreEnabled(scoreSetting);
            // Distance variant: always a distance; otherwise sometimes none.
            met.distanceM = (!dist && rng.intIn(0, 3) == 0) ? null : 0.0;
        }

        function fail(msg as String) as Boolean {
            if (verbose) {
                logger.error("seed " + seed + " step " + step + " dist " + distVariant
                    + " ko " + ko + " n " + numPeriods + " state " + ctl.getState()
                    + " model " + state + " period " + ctl.getPeriod() + ": " + msg);
            }
            return false;
        }

        // ---- Reference values ----------------------------------------------

        function legacyPlaying(r as LegacyPeriod) as Number {
            var t = r.open ? timer.valueMs() : r.endTimerMs;
            var c = r.open ? clock.valueMs() : r.endClockMs;
            if (c < 0) {
                c = 0;
            }
            var p = t - r.baseTimerMs;
            if (p < 0) {
                p = 0;
            }
            return p > c ? c : p;
        }

        function lenMs() as Number {
            return (period > numPeriods ? etLen : halfLen) * 60000;
        }

        function homeKicks(home as Boolean) as Number {
            var n = 0;
            for (var i = 0; i < kicks.size(); i++) {
                if (kicks[i] == home) {
                    n++;
                }
            }
            return n;
        }

        // ---- Model transitions (today's start() / stop() points) -----------

        function beginPeriod() as Void {
            recs.add(new LegacyPeriod(period, timer.valueMs(), met.distanceM));
        }

        function closePeriod() as Void {
            var r = recs[recs.size() - 1];
            r.open = false;
            r.endTimerMs = timer.valueMs();
            r.endClockMs = clock.valueMs();
            r.endDist = met.distanceM;
        }

        function endMatch() as Void {
            timer.stop();   // save(), discard() and exit stop the timer
            state = MatchState.PRE_MATCH;
            period = 0;
            clock.reset();
            recs = [] as Array<LegacyPeriod>;
            kicks = [] as Array<Boolean>;
            locked = false;
            endReason = null;
        }

        function recordLapBoundary() as Void {
            expLaps.add([ctl.getPeriod(), FitSchema.stoppageSec(ctl.stoppageMs())]
                as Array<Number?>);
        }

        // ---- Intents ---------------------------------------------------------

        function advance() as Void {
            var ms = 1000 * rng.intIn(1, 180);
            if (!distVariant || timer.running) {
                var d = met.distanceM;
                if (d != null) {
                    met.distanceM = d + rng.intIn(0, 400).toFloat();
                }
            }
            time.advance(ms);
            met.hr = rng.intIn(0, 9) == 0 ? null : rng.intIn(80, 190);
            met.speedMps = rng.intIn(0, 9) == 0 ? null : rng.intIn(0, 90).toFloat() / 10.0;
            // Model tick: end-of-half alert, then PLAYING samples.
            if (clock.running && !alertFired && clock.valueMs() >= lenMs()) {
                alertFired = true;
                expEndOfHalf++;
            }
            if (state == MatchState.PLAYING && recs.size() > 0) {
                var r = recs[recs.size() - 1];
                var hr = met.hr;
                if (hr != null) {
                    r.hrSum += hr;
                    r.hrCount++;
                    var mx = r.maxHr;
                    if (mx == null || hr > mx) {
                        r.maxHr = hr;
                    }
                }
                var sp = met.speedMps;
                if (sp != null) {
                    var ms2 = r.maxSpeed;
                    if (ms2 == null || sp > ms2) {
                        r.maxSpeed = sp;
                    }
                }
            }
            ctl.tick();
        }

        function kickoff() as Void {
            ctl.onButton();
            timer.start();
            scoreOn = scoreSetting;
            period = 1;
            clock.reset();
            clock.start();
            alertFired = false;
            locked = false;
            endReason = null;
            kicks = [] as Array<Boolean>;
            beginPeriod();
            state = MatchState.PLAYING;
        }

        function sideline() as Void {
            ctl.onButton();
            timer.stop();
            state = MatchState.PAUSED;
        }

        function onPitch(byTap as Boolean) as Void {
            if (byTap) {
                ctl.onResumeTapped();
                if (locked) {
                    return;
                }
            } else {
                ctl.onButton();
            }
            timer.start();
            state = MatchState.PLAYING;
        }

        function stopTap() as Void {
            ctl.onStopTapped();
            if (!locked) {
                endReason = MatchState.STOPPED;
                state = MatchState.SUMMARY;
            }
        }

        function endHalf() as Void {
            ctl.onEndHalfConfirmed();
            clock.stop();
            timer.stop();
            closePeriod();
            if (period == numPeriods + 2 || (period == numPeriods && ko)) {
                state = MatchState.FULL_TIME;
            } else if (period == numPeriods) {
                endReason = MatchState.FINISHED;
                locked = false;
                state = MatchState.SUMMARY;
            } else {
                state = MatchState.HALFTIME;
            }
        }

        function goal() as Void {
            ctl.onGoal(rng.bool());
            if (scoreOn && !locked) {
                expGoalTick++;
            }
        }

        function toggleLock() as Void {
            var on = !locked;
            ctl.setLocked(on);
            if (!on || state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.HALFTIME || state == MatchState.SHOOTOUT) {
                locked = on;
            }
        }

        function toggleKnockout() as Void {
            ko = !ko;
            ctl.applyKnockout(ko);
        }

        function nextKickoff() as Void {
            recordLapBoundary();
            ctl.onButton();
            period++;
            clock.reset();
            clock.start();
            alertFired = false;
            timer.start();
            beginPeriod();
            state = MatchState.PLAYING;
        }

        function endMatchInBreak() as Void {
            ctl.onEndMatchConfirmed();
            endReason = state == MatchState.FULL_TIME ? MatchState.FINISHED
                : MatchState.ENDED_AT_HALFTIME;
            locked = false;
            state = MatchState.SUMMARY;
        }

        function extraTime() as Void {
            ctl.onExtraTimeChosen();
            if (period == numPeriods) {
                state = MatchState.HALFTIME;
            }
        }

        function penalties() as Void {
            ctl.onPenaltiesChosen();
            kicks = [] as Array<Boolean>;
            state = MatchState.SHOOTOUT;
        }

        function decided() as Boolean {
            var sh = ctl.shootout();
            return sh != null && sh.isDecided();
        }

        function kick() as Void {
            var home = rng.bool();
            var was = decided();
            ctl.onKick(home, rng.bool());
            if (!locked && homeKicks(home) < MAX_KICKS) {
                kicks.add(home);
                expGoalTick++;
            }
            if (!was && decided()) {
                expDecided++;
            }
        }

        function undoKick() as Void {
            var was = decided();
            ctl.onUndoKick();
            if (kicks.size() > 0) {
                kicks = kicks.slice(0, kicks.size() - 1);
            }
            if (!was && decided()) {
                expDecided++;
            }
        }

        function endShootout() as Void {
            ctl.onEndShootoutConfirmed();
            endReason = MatchState.ENDED_AT_SHOOTOUT;
            locked = false;
            state = MatchState.SUMMARY;
        }

        function leaveSummary(byButton as Boolean) as Void {
            if (byButton) {
                ctl.onButton();
            } else {
                ctl.onSummaryDone();
            }
            state = MatchState.SAVE_MENU;
        }

        function resume() as Void {
            ctl.onResumeChosen();
            var why = endReason;
            endReason = null;
            if (why == MatchState.ENDED_AT_HALFTIME) {
                state = MatchState.HALFTIME;
            } else if (why == MatchState.ENDED_AT_SHOOTOUT) {
                state = MatchState.SHOOTOUT;
            } else {
                if (why == MatchState.FINISHED) {
                    clock.start();
                    recs[recs.size() - 1].open = true;   // reopen, baselines kept
                }
                timer.start();
                state = MatchState.PLAYING;
            }
        }

        function save() as Void {
            recordLapBoundary();
            ctl.onSaveChosen();
            endMatch();
        }

        function discard() as Void {
            ctl.onDiscardConfirmed();
            endMatch();
        }

        function appExit() as Void {
            recordLapBoundary();
            ctl.onAppExit();
            endMatch();
        }

        function act() as Void {
            var a = rng.intIn(0, 9);
            switch (state) {
                case MatchState.PRE_MATCH:
                    if (a <= 5) { kickoff(); }
                    else if (a == 6) { toggleKnockout(); }
                    else if (a == 7) {
                        scoreSetting = !scoreSetting;
                        ctl.applyScoreEnabled(scoreSetting);
                    } else if (a == 8) {
                        halfLen = rng.intIn(1, 10);
                        ctl.applyHalfLength(halfLen);
                        if (etLen > halfLen) {
                            etLen = halfLen;   // a lower Half Length lowers the ET Length
                        }
                    } else { advance(); }
                    break;
                case MatchState.PLAYING:
                    if (a <= 3) { advance(); }
                    else if (a <= 5) { sideline(); }
                    else if (a == 6) { goal(); }
                    else if (a == 7) { toggleLock(); }
                    else if (a == 8 || rng.intIn(0, 5) != 0) { endHalf(); }
                    else { appExit(); }
                    break;
                case MatchState.PAUSED:
                    if (a <= 2) { advance(); }
                    else if (a == 3) { onPitch(false); }
                    else if (a == 4) { onPitch(true); }
                    else if (a == 5) {
                        if (rng.intIn(0, 2) == 0) { stopTap(); } else { onPitch(false); }
                    } else if (a <= 7) { endHalf(); }
                    else if (a == 8) { goal(); }
                    else {
                        var b = rng.intIn(0, 5);
                        if (b == 0) { appExit(); }
                        else if (b <= 2) { toggleKnockout(); }
                        else { toggleLock(); }
                    }
                    break;
                case MatchState.HALFTIME:
                    if (a <= 3) { advance(); }
                    else if (a <= 7) { nextKickoff(); }
                    else if (a == 8) { endMatchInBreak(); }
                    else if (rng.intIn(0, 3) == 0) { appExit(); }
                    else { toggleLock(); }
                    break;
                case MatchState.FULL_TIME:
                    if (a <= 1) { advance(); }
                    else if (a <= 4) { extraTime(); }
                    else if (a <= 7) { penalties(); }
                    else if (a == 8) { endMatchInBreak(); }
                    else { appExit(); }
                    break;
                case MatchState.SHOOTOUT:
                    if (a == 0) { advance(); }
                    else if (a <= 6) { kick(); }
                    else if (a == 7) { undoKick(); }
                    else if (a == 8) { toggleLock(); }
                    else { endShootout(); }
                    break;
                case MatchState.SUMMARY:
                    if (a <= 3) { advance(); }
                    else if (a <= 6) { leaveSummary(true); }
                    else if (a <= 8) { leaveSummary(false); }
                    else { appExit(); }
                    break;
                case MatchState.SAVE_MENU:
                    if (a <= 1) { advance(); }
                    else if (a <= 5) { resume(); }
                    else if (a <= 7) { save(); }
                    else if (a == 8) { discard(); }
                    else { appExit(); }
                    break;
                default:
                    advance();
                    break;
            }
        }

        // ---- Checks ----------------------------------------------------------

        function checkStats() as Boolean {
            var all = ctl.periodStats();
            if (all.size() != recs.size()) {
                return fail("periodStats size " + all.size() + ", model " + recs.size());
            }
            var sum = 0;
            for (var k = 0; k < recs.size(); k++) {
                var r = recs[k];
                var s = all[k];
                var play = legacyPlaying(r);
                sum += play;
                if (s.period != r.period) {
                    return fail("periodStats[" + k + "].period " + s.period + ", model " + r.period);
                }
                if (s.playingMs != play) {
                    return fail("periodStats[" + k + "].playingMs " + s.playingMs
                        + ", legacy " + play);
                }
                var avg = (play > 0 && r.hrCount > 0)
                    ? (2 * r.hrSum + r.hrCount) / (2 * r.hrCount) : null;
                if (s.avgHr != avg) {
                    return fail("periodStats[" + k + "].avgHr " + s.avgHr + ", model " + avg);
                }
                var mx = play > 0 ? r.maxHr : null;
                if (s.maxHr != mx) {
                    return fail("periodStats[" + k + "].maxHr " + s.maxHr + ", model " + mx);
                }
                var msp = play > 0 ? r.maxSpeed : null;
                if (s.maxSpeedMps != msp) {
                    return fail("periodStats[" + k + "].maxSpeedMps " + s.maxSpeedMps
                        + ", model " + msp);
                }
                if (distVariant) {
                    var e = r.open ? met.distanceM : r.endDist;
                    var b = r.beginDist;
                    var dist = (play > 0 && e != null && b != null) ? e - b : null;
                    if (s.distanceM != dist) {
                        return fail("periodStats[" + k + "].distanceM " + s.distanceM
                            + ", d(end) - d(begin) " + dist);
                    }
                }
            }
            var cur = recs.size() > 0 ? legacyPlaying(recs[recs.size() - 1]) : 0;
            if (ctl.periodPlayingMs() != cur) {
                return fail("periodPlayingMs " + ctl.periodPlayingMs() + ", legacy " + cur);
            }
            var tot = ctl.totalPlayingMs();
            if (state == MatchState.PRE_MATCH) {
                if (tot != null) {
                    return fail("totalPlayingMs " + tot + " in PreMatch, expected null");
                }
            } else if (tot == null || tot != sum) {
                return fail("totalPlayingMs " + tot + ", legacy " + sum);
            }
            return true;
        }

        function checkLaps() as Boolean {
            var got = rec.closedLaps;
            if (got.size() != expLaps.size()) {
                return fail("closedLaps " + got + ", expected " + expLaps);
            }
            for (var i = 0; i < got.size(); i++) {
                if (got[i][0] != expLaps[i][0] || got[i][1] != expLaps[i][1]) {
                    return fail("closedLaps " + got + ", expected " + expLaps);
                }
            }
            return true;
        }

        function verify() as Boolean {
            if (ctl.getState() != state) {
                return fail("state differs from the intents");
            }
            if (ctl.getPeriod() != period) {
                return fail("period, model " + period);
            }
            if (ctl.clockMs() != clock.valueMs()) {
                return fail("clockMs " + ctl.clockMs() + ", model " + clock.valueMs());
            }
            if (ctl.isLocked() != locked) {
                return fail("locked " + ctl.isLocked() + ", model " + locked);
            }
            if (alr.endOfHalfCount != expEndOfHalf || alr.goalTickCount != expGoalTick
                    || alr.shootoutDecidedCount != expDecided) {
                return fail("alerts endOfHalf/goalTick/decided " + alr.endOfHalfCount + "/"
                    + alr.goalTickCount + "/" + alr.shootoutDecidedCount + ", expected "
                    + expEndOfHalf + "/" + expGoalTick + "/" + expDecided);
            }
            return checkStats() && checkLaps();
        }

        function run() as Boolean {
            if (!verify()) {
                return false;
            }
            for (step = 1; step <= TRACE_STEPS; step++) {
                act();
                if (!verify()) {
                    return false;
                }
            }
            return true;
        }
    }

    function runRange(logger as Test.Logger, dist as Boolean, from as Number) as Boolean {
        var failed = 0;
        var to = from + TRACES_PER_TEST;
        for (var i = from; i < to; i++) {
            var t = new EqTrace(SEED_BASE + i, logger, dist);
            t.verbose = failed < 3;   // detail for the first few counterexamples
            if (!t.run()) {
                failed++;
            }
        }
        if (failed > 0) {
            logger.error("seeds " + (SEED_BASE + from) + ".." + (SEED_BASE + to - 1)
                + " dist " + dist + ": " + failed + " failing traces");
        }
        return failed == 0;
    }

    // ---- Playing Time, HR, speed, states, laps, alerts (distance free) -------

    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    // Feature: in-match-focus-loss-hardening, Property 10: Preservation - Existing match behaviour
    // **Validates: Requirements 3.1, 3.2, 3.4, 3.6, 3.9, 3.11, 3.12**
    (:test)
    function playingTimeEquivalenceA(logger as Test.Logger) as Boolean {
        return runRange(logger, false, 0);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeEquivalenceB(logger as Test.Logger) as Boolean {
        return runRange(logger, false, TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeEquivalenceC(logger as Test.Logger) as Boolean {
        return runRange(logger, false, 2 * TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeEquivalenceD(logger as Test.Logger) as Boolean {
        return runRange(logger, false, 3 * TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeEquivalenceE(logger as Test.Logger) as Boolean {
        return runRange(logger, false, 4 * TRACES_PER_TEST);
    }

    // ---- Distance variant: distance moves only while the legacy timer runs ---

    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    // Feature: in-match-focus-loss-hardening, Property 10: Preservation - Existing match behaviour
    // **Validates: Requirements 3.5, 3.12**
    (:test)
    function playingTimeDistanceEquivalenceA(logger as Test.Logger) as Boolean {
        return runRange(logger, true, 5 * TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeDistanceEquivalenceB(logger as Test.Logger) as Boolean {
        return runRange(logger, true, 6 * TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeDistanceEquivalenceC(logger as Test.Logger) as Boolean {
        return runRange(logger, true, 7 * TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeDistanceEquivalenceD(logger as Test.Logger) as Boolean {
        return runRange(logger, true, 8 * TRACES_PER_TEST);
    }
    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    (:test)
    function playingTimeDistanceEquivalenceE(logger as Test.Logger) as Boolean {
        return runRange(logger, true, 9 * TRACES_PER_TEST);
    }
}
