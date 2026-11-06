import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerSidelinePropertyTests {
    // in-match-focus-loss-hardening task 1: bug condition exploration
    // (design "Exploratory Bug Condition Checking", C_timer, C_cue, C_time,
    // C_lap; Properties 1 to 4). These tests encode the fixed behaviour and
    // are expected to FAIL on the unfixed controller.
    const SEED_BASE = 61000;
    const TRACE_STEPS = 80;

    (:test)
    class SlRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        function initialize() {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }
        // n 1 Hz ticks.
        function ticks(n as Number) as Void {
            for (var i = 0; i < n; i++) {
                time.advance(1000);
                ctl.tick();
            }
        }
    }

    (:test)
    module SlCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
    }

    // ---- Concrete cases ------------------------------------------------------

    // Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
    // Case 1: the timer keeps running on the Sideline.
    (:test)
    function timerRunsOnSideline(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        r.ctl.onButton();   // kickoff
        r.ctl.onButton();   // Sideline
        r.ticks(600);
        return SlCheck.check(logger, r.rec.started,
            "Sideline 600 s: rec.started false, calls " + r.rec.calls
            + " timerMs " + r.rec.timerMs());
    }

    // Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
    // Case 2: the timer keeps running in Halftime.
    (:test)
    function timerRunsInHalftime(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        r.ctl.onButton();   // kickoff
        r.ctl.onEndHalfConfirmed();
        if (!SlCheck.check(logger, r.ctl.getState() == MatchState.HALFTIME,
                "state " + r.ctl.getState() + " after End half")) {
            return false;
        }
        r.ticks(900);
        return SlCheck.check(logger, r.rec.started && r.rec.count("stop") == 0,
            "Halftime 900 s: rec.started " + r.rec.started + " stops " + r.rec.count("stop")
            + " calls " + r.rec.calls);
    }

    // Feature: in-match-focus-loss-hardening, Property 2: Sideline switch cue and wording
    // Case 3: one Sideline buzz at the switch.
    (:test)
    function sidelineCueAtSwitch(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        r.ctl.onButton();   // kickoff
        r.ctl.onButton();   // Sideline
        return SlCheck.check(logger, r.alr.sidelineOnCount == 1 && r.alr.sidelineOffCount == 0,
            "after the switch: sidelineOnCount " + r.alr.sidelineOnCount
            + " sidelineOffCount " + r.alr.sidelineOffCount);
    }

    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    // Case 4: the session-end lap carries its Period under the H-latch model.
    (:test)
    function sessionEndLapHasPeriod(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        r.ctl.onButton();   // kickoff
        r.ticks(600);
        r.ctl.onButton();   // Sideline
        r.ticks(60);
        r.ctl.onAppExit();
        var dl = r.rec.deviceLaps;
        return SlCheck.check(logger, dl.size() == 1 && dl[0][0] == 1,
            "onAppExit from the Sideline: deviceLaps " + dl + " closedLaps " + r.rec.closedLaps);
    }

    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    // Case 5: a device auto-lap in Period 1 carries period 1.
    (:test)
    function deviceAutoLapHasPeriod(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        r.ctl.onButton();   // kickoff
        r.ticks(300);
        r.rec.externalLapClose();
        var dl = r.rec.deviceLaps;
        return SlCheck.check(logger, dl.size() == 1 && dl[0][0] == 1,
            "auto-lap at 5:00 in Period 1: deviceLaps " + dl);
    }

    // Feature: in-match-focus-loss-hardening, Property 3: Sideline time and the new FIT time fields
    // Case 6: fields 10 to 13 exist and the live lap values are set after a tick.
    // Ids are literals: the FitSchema constants for 10 to 13 do not exist yet.
    (:test)
    function timeFieldsAndLiveValues(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = SlCheck.check(logger, FitSchema.FIELD_COUNT == 14,
            "FitSchema.FIELD_COUNT " + FitSchema.FIELD_COUNT + ", expected 14") && ok;
        for (var id = 10; id <= 13; id++) {
            ok = SlCheck.check(logger, FitSchema.inSpec(id, false, false),
                "FitSchema.inSpec(" + id + ", false, false) false") && ok;
        }
        var r = new SlRig();
        r.ctl.onButton();   // kickoff
        r.ticks(1);
        ok = SlCheck.check(logger, r.rec.liveLapPlaySec != null,
            "after kickoff + 1 tick: liveLapPlaySec null, refreshCount " + r.rec.refreshCount) && ok;
        return ok;
    }

    // Task 3.1 unit test (Property 11 read model): 30 s on the Sideline in
    // Period 1 and 45 s in Period 2 give 30000 / 45000 per Period and 75000
    // in total. Halftime ticks do not change Period 1's value.
    (:test)
    function sidelineTimePerPeriodAndTotal(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        var c = r.ctl;
        c.onButton();       // kickoff
        r.ticks(10);
        c.onButton();       // Sideline
        r.ticks(30);
        c.onEndHalfConfirmed();   // End half from the Sideline -> Halftime
        r.ticks(120);
        var ok = SlCheck.check(logger, c.getState() == MatchState.HALFTIME,
            "state " + c.getState() + " after End half");
        var st = c.periodStats();
        ok = SlCheck.check(logger, st.size() == 1 && st[0].sidelineMs == 30000
                && st[0].playingMs == 10000,
            "Halftime: periodStats size " + st.size()
            + (st.size() > 0 ? " sidelineMs " + st[0].sidelineMs + " playingMs " + st[0].playingMs : "")) && ok;
        c.onButton();       // next kickoff
        r.ticks(20);
        c.onButton();       // Sideline
        r.ticks(45);
        c.onButton();       // On pitch
        r.ticks(5);
        st = c.periodStats();
        ok = SlCheck.check(logger, st.size() == 2 && st[0].sidelineMs == 30000
                && st[1].sidelineMs == 45000,
            "Period 2: periodStats size " + st.size()
            + (st.size() == 2 ? " sidelineMs " + st[0].sidelineMs + ", " + st[1].sidelineMs : "")) && ok;
        ok = SlCheck.check(logger, c.periodSidelineMs() == 45000,
            "periodSidelineMs " + c.periodSidelineMs()) && ok;
        ok = SlCheck.check(logger, c.totalSidelineMs() == 75000,
            "totalSidelineMs " + c.totalSidelineMs()) && ok;
        ok = SlCheck.check(logger, c.periodPlayingMs() == 25000 && c.totalPlayingMs() == 35000,
            "periodPlayingMs " + c.periodPlayingMs() + " totalPlayingMs " + c.totalPlayingMs()) && ok;
        return ok;
    }

    // ---- Live refresh unit tests (task 3.6) ----------------------------------

    (:test)
    module SlLive {
        // Live values as one string, for messages and comparisons.
        function str(rec as FakeRecorder) as String {
            return "(" + rec.livePeriod + ", " + rec.liveStopSec + ", " + rec.liveLapPlaySec
                + ", " + rec.liveLapSideSec + ", " + rec.liveTotalPlaySec + ", "
                + rec.liveTotalSideSec + ")";
        }
        function check(logger as Test.Logger, rec as FakeRecorder, exp as Array<Number>,
                       what as String) as Boolean {
            var got = [rec.livePeriod, rec.liveStopSec, rec.liveLapPlaySec, rec.liveLapSideSec,
                       rec.liveTotalPlaySec, rec.liveTotalSideSec] as Array<Number?>;
            for (var i = 0; i < exp.size(); i++) {
                if (got[i] != exp[i]) {
                    logger.error(what + ": live " + str(rec) + ", expected " + exp);
                    return false;
                }
            }
            return true;
        }
    }

    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    // Kickoff, stoppage, Halftime freeze, next kickoff and the closed lap times.
    (:test)
    function liveValuesAcrossPeriods(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        var c = r.ctl;
        c.applyHalfLength(1);
        c.onButton();       // kickoff
        var ok = SlLive.check(logger, r.rec, [1, 0, 0, 0, 0, 0], "after kickoff");
        r.ticks(50);
        c.onButton();       // Sideline
        r.ticks(10);
        c.onButton();       // On pitch
        r.ticks(20);        // clock 80 s: 20 s of stoppage
        ok = SlLive.check(logger, r.rec, [1, 20, 70, 10, 70, 10], "in stoppage") && ok;
        c.onEndHalfConfirmed();   // Halftime after Period 1
        r.ticks(120);
        ok = SlLive.check(logger, r.rec, [1, 20, 70, 10, 70, 10], "Halftime") && ok;
        c.onButton();       // next kickoff
        ok = SlLive.check(logger, r.rec, [2, 0, 0, 0, 70, 10], "after the next kickoff") && ok;
        ok = SlCheck.check(logger, r.rec.closedLapTimes.size() == 1
                && r.rec.closedLapTimes[0][0] == 70 && r.rec.closedLapTimes[0][1] == 10,
            "closedLapTimes at addLap " + r.rec.closedLapTimes) && ok;
        r.ticks(30);
        c.onButton();       // Sideline
        r.ticks(5);
        ok = SlLive.check(logger, r.rec, [2, 0, 30, 5, 100, 15], "Period 2") && ok;
        return ok;
    }

    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    // Summary entry sets the final values while the timer runs; Save closes
    // the lap with them; no refresh after Save.
    (:test)
    function liveValuesAtSummaryAndSave(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        var c = r.ctl;
        c.onButton();       // kickoff
        r.ticks(100);
        c.onButton();       // Sideline
        r.ticks(20);
        c.onStopTapped();   // Summary(STOPPED)
        var ok = SlLive.check(logger, r.rec, [1, 0, 100, 20, 100, 20], "Summary entry");
        r.ticks(30);
        ok = SlLive.check(logger, r.rec, [1, 0, 100, 20, 100, 20], "Summary + 30 s") && ok;
        c.onSummaryDone();
        if (!c.onSaveChosen()) {
            logger.error("save failed");
            return false;
        }
        var dl = r.rec.deviceLaps;
        ok = SlCheck.check(logger, dl.size() == 1 && dl[0][0] == 1 && dl[0][2] == 100
                && dl[0][3] == 20,
            "deviceLaps " + dl + " (values not taken at Summary entry before stop)") && ok;
        var lt = r.rec.closedLapTimes;
        ok = SlCheck.check(logger, lt.size() == 1 && lt[0][0] == 100 && lt[0][1] == 20,
            "closedLapTimes at save " + lt) && ok;
        var n = r.rec.refreshCount;
        r.ticks(10);
        ok = SlCheck.check(logger, r.rec.refreshCount == n,
            "refreshCount " + n + " -> " + r.rec.refreshCount + " after Save") && ok;
        return ok;
    }

    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    // No refresh after Discard.
    (:test)
    function noLiveRefreshAfterDiscard(logger as Test.Logger) as Boolean {
        var r = new SlRig();
        var c = r.ctl;
        c.onButton();       // kickoff
        r.ticks(10);
        c.onButton();       // Sideline
        c.onStopTapped();
        c.onSummaryDone();
        if (!c.onDiscardConfirmed()) {
            logger.error("discard failed");
            return false;
        }
        var n = r.rec.refreshCount;
        r.ticks(10);
        return SlCheck.check(logger, r.rec.refreshCount == n,
            "refreshCount " + n + " -> " + r.rec.refreshCount + " after Discard");
    }

    // ---- Scoped property (C_timer) ------------------------------------------

    // One random trace from kickoff up to the first Summary entry: Sideline
    // switches, ticks, goals, End half from either state, next kickoff,
    // Extra time, Penalties, kicks, End shootout, End match, Stop. After every
    // step before Summary the Session timer runs and the call log holds
    // exactly the kickoff start() and no stop().
    (:test)
    class TimerTrace {
        var r as SlRig;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var ko as Boolean;
        var verbose as Boolean = true;
        function initialize(s as Number, lg as Test.Logger) {
            seed = s;
            logger = lg;
            rng = new Prng(s);
            r = new SlRig();
            ko = rng.bool();
            r.ctl.applyKnockout(ko);
            r.ctl.applyScoreEnabled(rng.bool());
            r.ctl.applyHalfLength(rng.intIn(1, 10));
        }
        function fail(msg as String) as Boolean {
            if (!verbose) {
                return false;
            }
            logger.error("seed " + seed + " step " + step + " ko " + ko
                + " state " + r.ctl.getState() + " period " + r.ctl.getPeriod() + ": " + msg
                + " calls " + r.rec.calls);
            return false;
        }
        function advance() as Void {
            r.time.advance(1000 * rng.intIn(1, 180));
            r.ctl.tick();
        }
        function act() as Void {
            var c = r.ctl;
            var a = rng.intIn(0, 9);
            switch (c.getState()) {
                case MatchState.PLAYING:
                    if (a <= 3) { advance(); }
                    else if (a <= 6) { c.onButton(); }
                    else if (a == 7) { c.onGoal(rng.bool()); }
                    else { c.onEndHalfConfirmed(); }
                    break;
                case MatchState.PAUSED:
                    if (a <= 3) { advance(); }
                    else if (a <= 5) { c.onButton(); }
                    else if (a == 6) { c.onResumeTapped(); }
                    else if (a <= 8) { c.onEndHalfConfirmed(); }
                    else if (rng.intIn(0, 3) == 0) { c.onStopTapped(); }
                    else { advance(); }
                    break;
                case MatchState.HALFTIME:
                    if (a <= 4) { advance(); }
                    else if (a <= 8) { c.onButton(); }
                    else { c.onEndMatchConfirmed(); }
                    break;
                case MatchState.FULL_TIME:
                    if (a <= 2) { advance(); }
                    else if (a <= 5) { c.onExtraTimeChosen(); }
                    else if (a <= 8) { c.onPenaltiesChosen(); }
                    else { c.onFullTimeEndMatch(); }
                    break;
                case MatchState.SHOOTOUT:
                    if (a <= 1) { advance(); }
                    else if (a <= 8) { c.onKick(rng.bool(), rng.bool()); }
                    else { c.onEndShootoutConfirmed(); }
                    break;
                default:
                    advance();
                    break;
            }
        }
        function run() as Boolean {
            r.ctl.onButton();   // kickoff
            if (r.ctl.getState() != MatchState.PLAYING) {
                return fail("kickoff failed");
            }
            for (step = 1; step <= TRACE_STEPS; step++) {
                act();
                if (r.ctl.getState() == MatchState.SUMMARY) {
                    return true;
                }
                if (!r.rec.started) {
                    return fail("Session timer stopped before Summary");
                }
                if (r.rec.count("start") != 1 || r.rec.count("stop") != 0) {
                    return fail("start " + r.rec.count("start") + " stop " + r.rec.count("stop")
                        + " before Summary");
                }
            }
            return true;
        }
    }

    function runTimerRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var failed = 0;
        for (var i = from; i < to; i++) {
            var t = new TimerTrace(SEED_BASE + i, logger);
            t.verbose = failed < 3;   // detail for the first few counterexamples
            if (!t.run()) {
                failed++;
            }
        }
        if (failed > 0) {
            logger.error("seeds " + (SEED_BASE + from) + ".." + (SEED_BASE + to - 1)
                + ": " + failed + " failing traces");
        }
        return failed == 0;
    }

    // Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
    (:test)
    function timerRunsUntilSummaryA(logger as Test.Logger) as Boolean {
        return runTimerRange(logger, 0, 25);
    }
    // Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
    (:test)
    function timerRunsUntilSummaryB(logger as Test.Logger) as Boolean {
        return runTimerRange(logger, 25, 50);
    }
    // Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
    (:test)
    function timerRunsUntilSummaryC(logger as Test.Logger) as Boolean {
        return runTimerRange(logger, 50, 75);
    }
    // Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
    (:test)
    function timerRunsUntilSummaryD(logger as Test.Logger) as Boolean {
        return runTimerRange(logger, 75, 100);
    }

    // ---- Properties 2, 3 and 11 (task 3.12) ----------------------------------

    const P2_SEED_BASE = 65000;
    const P3_SEED_BASE = 66000;
    const P11_SEED_BASE = 67000;
    const SL_STEPS = 80;

    // One random trace from kickoff through Sideline switches (button, Resume
    // tap), ticks, goals, End half from either state, next kickoff, Extra
    // time, Penalties, kicks, every Summary entry, Resume from the Save menu
    // and Save or Discard, with random out-of-state intents and lock toggles
    // mixed in. The test model is a sideline stopwatch per Period: every tick
    // advance spent in PAUSED is added to the current Period (state changes
    // take no time). prop selects the property checked after every step.
    (:test)
    class SlTrace {
        var r as SlRig;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var prop as Number;
        var step as Number = 0;
        var verbose as Boolean = true;
        var action as String = "";           // literal only; no string built per step
        var actArg as Number = 0;            // tick length or noise intent
        var side as Array<Number>;            // model PAUSED ms per Period (index k - 1)
        var expOn as Number = 0;              // model sideline(true) count
        var expOff as Number = 0;             // model sideline(false) count
        var expLap as Array<Number>? = null;  // [play s, side s] expected for a lap closed by this step
        var lapsBefore as Number = 0;
        var breakSide as Number? = null;      // last record's sidelineMs at Break entry
        var summarySide as Number? = null;    // totalSidelineMs() at Summary entry
        var done as Boolean = false;
        var prevPeriod as Number = 0;         // Period before the step (Property 4)
        var devBefore as Number = 0;          // deviceLaps size before the step (Property 4)

        function initialize(s as Number, p as Number, lg as Test.Logger) {
            seed = s;
            prop = p;
            logger = lg;
            rng = new Prng(s);
            r = new SlRig();
            side = [0, 0, 0, 0] as Array<Number>;
            r.ctl.applyKnockout(rng.bool());
            r.ctl.applyScoreEnabled(rng.bool());
            r.ctl.applyHalfLength(rng.intIn(1, 10));
            r.ctl.applyNumPeriods(rng.intIn(1, 2));   // at most 4 Periods with Extra time
        }

        function fail(msg as String) as Boolean {
            if (verbose) {
                logger.error("Property " + prop + " seed " + seed + " step " + step
                    + " action " + action + " " + actArg + " state " + r.ctl.getState() + " period "
                    + r.ctl.getPeriod() + ": " + msg + " model side " + side);
            }
            return false;
        }

        function inSession() as Boolean {
            return r.ctl.getState() != MatchState.PRE_MATCH;
        }

        function isBreak(s as MatchState.Id) as Boolean {
            return s == MatchState.HALFTIME || s == MatchState.FULL_TIME
                || s == MatchState.SHOOTOUT;
        }

        function advance() as Void {
            var dt = 1000 * rng.intIn(1, 180);
            if (r.ctl.getState() == MatchState.PAUSED) {
                var p = r.ctl.getPeriod();
                side[p - 1] = side[p - 1] + dt;
            }
            action = "tick";
            actArg = dt;
            r.time.advance(dt);
            r.ctl.tick();
        }

        // Model of the cue: the button from PLAYING goes to the Sideline, the
        // button or an unlocked Resume tap from PAUSED comes back. Nothing
        // else calls sideline.
        function button() as Void {
            var s = r.ctl.getState();
            if (s == MatchState.PLAYING) {
                expOn++;
            } else if (s == MatchState.PAUSED) {
                expOff++;
            }
            action = "button";
            r.ctl.onButton();
        }
        function resumeTap() as Void {
            if (r.ctl.getState() == MatchState.PAUSED && !r.ctl.isLocked()) {
                expOff++;
            }
            action = "resumeTap";
            r.ctl.onResumeTapped();
        }

        // Any intent, whatever the state (the controller ignores the ones
        // not allowed). No Save, Discard or exit here.
        function noise() as Void {
            var c = r.ctl;
            var a = rng.intIn(0, 13);
            action = "noise";
            actArg = a;
            switch (a) {
                case 0: resumeTap(); break;
                case 1: c.onStopTapped(); break;
                case 2: c.onEndHalfConfirmed(); break;
                case 3: c.onGoal(rng.bool()); break;
                case 4: c.onUndoGoal(); break;
                case 5: c.onKick(rng.bool(), rng.bool()); break;
                case 6: c.onUndoKick(); break;
                case 7: c.onExtraTimeChosen(); break;
                case 8: c.onPenaltiesChosen(); break;
                case 9: c.onEndMatchConfirmed(); break;
                case 10: c.onSummaryDone(); break;
                case 11: c.setLocked(rng.bool()); break;
                case 12: c.onResumeChosen(); break;
                default: button(); break;
            }
        }

        function act() as Void {
            var c = r.ctl;
            if (rng.intIn(0, 9) == 0) {
                noise();
                return;
            }
            var a = rng.intIn(0, 9);
            switch (c.getState()) {
                case MatchState.PLAYING:
                    if (a <= 3) { advance(); }
                    else if (a <= 6) { button(); }
                    else if (a == 7) { action = "goal"; c.onGoal(rng.bool()); }
                    else { action = "endHalf"; c.onEndHalfConfirmed(); }
                    break;
                case MatchState.PAUSED:
                    if (a <= 3 || a == 9) { advance(); }
                    else if (a <= 5) { button(); }
                    else if (a == 6) { resumeTap(); }
                    else if (a == 7) { action = "endHalf"; c.onEndHalfConfirmed(); }
                    else { action = "stop"; c.onStopTapped(); }
                    break;
                case MatchState.HALFTIME:
                    if (a <= 4) { advance(); }
                    else if (a <= 8) { button(); }
                    else { action = "endMatch"; c.onEndMatchConfirmed(); }
                    break;
                case MatchState.FULL_TIME:
                    if (a <= 2) { advance(); }
                    else if (a <= 5) { action = "extraTime"; c.onExtraTimeChosen(); }
                    else if (a <= 8) { action = "penalties"; c.onPenaltiesChosen(); }
                    else { action = "fullTimeEnd"; c.onFullTimeEndMatch(); }
                    break;
                case MatchState.SHOOTOUT:
                    if (a <= 1) { advance(); }
                    else if (a <= 8) { action = "kick"; c.onKick(rng.bool(), rng.bool()); }
                    else { action = "endShootout"; c.onEndShootoutConfirmed(); }
                    break;
                case MatchState.SUMMARY:
                    if (a <= 3) { advance(); }
                    else if (a <= 6) { action = "summaryDone"; c.onSummaryDone(); }
                    else { button(); }
                    break;
                case MatchState.SAVE_MENU:
                    if (a <= 5) { action = "resume"; c.onResumeChosen(); }
                    else if (a == 6) { advance(); }
                    else if (a <= 8) { action = "save"; c.onSaveChosen(); }
                    else { action = "discard"; c.onDiscardConfirmed(); }
                    break;
                default:
                    advance();
                    break;
            }
        }

        // Before each step: in a Break or the Save menu the next lap close
        // (next kickoff, Save) must carry the last record's times.
        function beforeStep() as Void {
            lapsBefore = r.rec.closedLapTimes.size();
            devBefore = r.rec.deviceLaps.size();
            prevPeriod = r.ctl.getPeriod();
            expLap = null;
            var s = r.ctl.getState();
            if (s == MatchState.HALFTIME || s == MatchState.SAVE_MENU) {
                var st = r.ctl.periodStats();
                if (st.size() > 0) {
                    var last = st[st.size() - 1];
                    expLap = [FitSchema.secU16(last.playingMs),
                              FitSchema.secU16(last.sidelineMs)] as Array<Number>;
                }
            }
        }

        // Shared: periodStats() has one record per Period begun and each
        // record's sidelineMs equals the model.
        function checkPeriods() as Boolean {
            var st = r.ctl.periodStats();
            var n = r.ctl.getPeriod();
            if (n < 1 || n > 4 || st.size() != n) {
                return fail("periodStats size " + st.size() + " for period " + n);
            }
            for (var k = 0; k < n; k++) {
                if (st[k].sidelineMs != side[k]) {
                    return fail("periodStats()[" + k + "].sidelineMs " + st[k].sidelineMs
                        + ", model " + side[k]);
                }
            }
            return true;
        }

        function modelTotal() as Number {
            var t = 0;
            for (var k = 0; k < side.size(); k++) {
                t += side[k];
            }
            return t;
        }

        // Property 2: cue counts equal the switches in each direction.
        function check2() as Boolean {
            if (r.alr.sidelineOnCount != expOn || r.alr.sidelineOffCount != expOff) {
                return fail("sidelineOnCount " + r.alr.sidelineOnCount + " sidelineOffCount "
                    + r.alr.sidelineOffCount + ", model " + expOn + " / " + expOff);
            }
            return true;
        }

        // Property 3: per-Period sidelineMs, live time values and closed lap
        // times.
        function check3() as Boolean {
            var lt = r.rec.closedLapTimes;
            if (lt.size() != lapsBefore) {
                var e = expLap;
                if (e == null || lt.size() != lapsBefore + 1) {
                    return fail("closedLapTimes " + lapsBefore + " -> " + lt.size()
                        + " entries, expected " + expLap);
                }
                var got = lt[lt.size() - 1];
                if (got[0] != e[0] || got[1] != e[1]) {
                    return fail("closedLapTimes last " + got + ", expected " + e);
                }
            }
            if (!inSession()) {
                return true;
            }
            if (!checkPeriods()) {
                return false;
            }
            var c = r.ctl;
            var rec = r.rec;
            var tp = c.totalPlayingMs();
            var ts = c.totalSidelineMs();
            if (tp == null || ts == null) {
                return fail("totals null in a Session");
            }
            if (c.periodSidelineMs() != side[c.getPeriod() - 1]) {
                return fail("periodSidelineMs " + c.periodSidelineMs());
            }
            if (rec.liveLapPlaySec != FitSchema.secU16(c.periodPlayingMs())
                    || rec.liveLapSideSec != FitSchema.secU16(c.periodSidelineMs())
                    || rec.liveTotalPlaySec != FitSchema.secU16(tp)
                    || rec.liveTotalSideSec != FitSchema.secU16(ts)) {
                return fail("live " + SlLive.str(rec) + ", read model play "
                    + c.periodPlayingMs() + " side " + c.periodSidelineMs()
                    + " totals " + tp + " / " + ts);
            }
            return true;
        }

        // Property 11: totals, Break freeze, Summary freeze and continuation.
        function check11(prev as MatchState.Id) as Boolean {
            if (!inSession()) {
                return true;
            }
            if (!checkPeriods()) {
                return false;
            }
            var c = r.ctl;
            var ts = c.totalSidelineMs();
            var st = c.periodStats();
            var sum = 0;
            for (var k = 0; k < st.size(); k++) {
                sum += st[k].sidelineMs;
            }
            var mt = modelTotal();
            if (ts == null || ts != sum || ts != mt) {
                return fail("totalSidelineMs " + ts + ", sum of Periods " + sum
                    + ", model " + mt);
            }
            var s = c.getState();
            if (isBreak(s)) {
                var last = st[st.size() - 1].sidelineMs;
                if (last != side[c.getPeriod() - 1]) {
                    return fail("Break: last record sidelineMs " + last + ", model "
                        + side[c.getPeriod() - 1]);
                }
                var b = breakSide;
                if (b == null) {
                    breakSide = last;
                } else if (last != b) {
                    return fail("Break: sidelineMs changed " + b + " -> " + last);
                }
            } else {
                breakSide = null;
            }
            var inSummary = s == MatchState.SUMMARY || s == MatchState.SAVE_MENU;
            var f = summarySide;
            if (inSummary) {
                if (f == null) {
                    summarySide = ts;
                } else if (ts != f) {
                    return fail("Summary: totalSidelineMs changed " + f + " -> " + ts);
                }
            } else {
                if (f != null && (prev == MatchState.SUMMARY || prev == MatchState.SAVE_MENU)
                        && ts != f) {
                    return fail("Resume: totalSidelineMs " + ts + ", frozen value " + f);
                }
                summarySide = null;
            }
            return true;
        }

        // Property 4: every lap the device closed in this step (addLap at the
        // next kickoff, save, externalLapClose) carries the Period that was
        // current when its values were last taken up, which is the Period
        // before the step (no step both changes the Period and stops the
        // timer; in Summary and the Save menu the Period is frozen). In a
        // Session the live lap values equal the read model.
        function check4() as Boolean {
            var dl = r.rec.deviceLaps;
            for (var i = devBefore; i < dl.size(); i++) {
                var p = dl[i][0];
                if (p == null || p != prevPeriod) {
                    return fail("deviceLaps[" + i + "] " + dl[i] + ", expected period "
                        + prevPeriod);
                }
            }
            if (!inSession()) {
                return true;
            }
            var c = r.ctl;
            var rec = r.rec;
            if (rec.livePeriod != c.getPeriod()
                    || rec.liveStopSec != FitSchema.stoppageSec(c.stoppageMs())
                    || rec.liveLapPlaySec != FitSchema.secU16(c.periodPlayingMs())
                    || rec.liveLapSideSec != FitSchema.secU16(c.periodSidelineMs())) {
                return fail("live " + SlLive.str(rec) + ", read model period " + c.getPeriod()
                    + " stoppageMs " + c.stoppageMs() + " play " + c.periodPlayingMs()
                    + " side " + c.periodSidelineMs());
            }
            return true;
        }

        function check(prev as MatchState.Id) as Boolean {
            if (prop == 2) {
                return check2();
            }
            if (prop == 3) {
                return check3();
            }
            if (prop == 4) {
                return check4();
            }
            return check11(prev);
        }

        // Property 4 steps: a device lap close (Run auto-lap or firmware
        // save) in about one step in six, otherwise the shared actions. The
        // extra draw happens only for Property 4, so the traces of
        // Properties 2, 3 and 11 are unchanged.
        function doStep() as Void {
            if (prop == 4 && rng.intIn(0, 5) == 0) {
                action = "extLap";
                r.rec.externalLapClose();
                return;
            }
            act();
        }

        function run() as Boolean {
            button();   // kickoff
            if (r.ctl.getState() != MatchState.PLAYING) {
                return fail("kickoff failed");
            }
            if (!check(MatchState.PRE_MATCH)) {
                return false;
            }
            for (step = 1; step <= SL_STEPS; step++) {
                var prev = r.ctl.getState();
                beforeStep();
                doStep();
                if (!check(prev)) {
                    return false;
                }
                if (!inSession()) {
                    return true;   // saved or discarded
                }
            }
            return true;
        }
    }

    function runSlRange(logger as Test.Logger, prop as Number, base as Number,
                        from as Number, to as Number) as Boolean {
        var failed = 0;
        for (var i = from; i < to; i++) {
            var t = new SlTrace(base + i, prop, logger);
            t.verbose = failed < 3;   // detail for the first few counterexamples
            if (!t.run()) {
                failed++;
            }
        }
        if (failed > 0) {
            logger.error("Property " + prop + " seeds " + (base + from) + ".." + (base + to - 1)
                + ": " + failed + " failing traces");
        }
        return failed == 0;
    }

    // Feature: in-match-focus-loss-hardening, Property 2: Sideline switch cue and wording
    (:test)
    function sidelineCueCountsA(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 2, P2_SEED_BASE, 0, 25);
    }
    // Feature: in-match-focus-loss-hardening, Property 2: Sideline switch cue and wording
    (:test)
    function sidelineCueCountsB(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 2, P2_SEED_BASE, 25, 50);
    }
    // Feature: in-match-focus-loss-hardening, Property 2: Sideline switch cue and wording
    (:test)
    function sidelineCueCountsC(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 2, P2_SEED_BASE, 50, 75);
    }
    // Feature: in-match-focus-loss-hardening, Property 2: Sideline switch cue and wording
    (:test)
    function sidelineCueCountsD(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 2, P2_SEED_BASE, 75, 100);
    }

    // Feature: in-match-focus-loss-hardening, Property 3: Sideline time and the new FIT time fields
    (:test)
    function sidelineTimeFieldsA(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 3, P3_SEED_BASE, 0, 25);
    }
    // Feature: in-match-focus-loss-hardening, Property 3: Sideline time and the new FIT time fields
    (:test)
    function sidelineTimeFieldsB(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 3, P3_SEED_BASE, 25, 50);
    }
    // Feature: in-match-focus-loss-hardening, Property 3: Sideline time and the new FIT time fields
    (:test)
    function sidelineTimeFieldsC(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 3, P3_SEED_BASE, 50, 75);
    }
    // Feature: in-match-focus-loss-hardening, Property 3: Sideline time and the new FIT time fields
    (:test)
    function sidelineTimeFieldsD(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 3, P3_SEED_BASE, 75, 100);
    }

    // Feature: in-match-focus-loss-hardening, Property 11: Sideline time shown equals the sideline stopwatch
    (:test)
    function sidelineShownA(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 11, P11_SEED_BASE, 0, 25);
    }
    // Feature: in-match-focus-loss-hardening, Property 11: Sideline time shown equals the sideline stopwatch
    (:test)
    function sidelineShownB(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 11, P11_SEED_BASE, 25, 50);
    }
    // Feature: in-match-focus-loss-hardening, Property 11: Sideline time shown equals the sideline stopwatch
    (:test)
    function sidelineShownC(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 11, P11_SEED_BASE, 50, 75);
    }
    // Feature: in-match-focus-loss-hardening, Property 11: Sideline time shown equals the sideline stopwatch
    (:test)
    function sidelineShownD(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 11, P11_SEED_BASE, 75, 100);
    }

    // ---- Properties 4 and 8 (task 3.13) --------------------------------------

    const P4_SEED_BASE = 68000;
    const P8_SEED_BASE = 69000;
    const BOUND_MAX_STEPS = 600;

    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    (:test)
    function liveLapValuesA(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 4, P4_SEED_BASE, 0, 25);
    }
    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    (:test)
    function liveLapValuesB(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 4, P4_SEED_BASE, 25, 50);
    }
    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    (:test)
    function liveLapValuesC(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 4, P4_SEED_BASE, 50, 75);
    }
    // Feature: in-match-focus-loss-hardening, Property 4: Lap values current while the timer runs
    (:test)
    function liveLapValuesD(logger as Test.Logger) as Boolean {
        return runSlRange(logger, 4, P4_SEED_BASE, 75, 100);
    }

    // One long Match: kickoff, Periods played to their length plus random
    // stoppage with Sideline switches, goals and undos, Breaks, Extra time
    // or Penalties (Knockout on in three traces of four), up to 70 Kick
    // attempts (the Shootout caps at 30 per team), Summary and Save. The
    // in-match time budget is 10 to 120 min. Every tick is counted: at most
    // one metrics read, one live refresh and one vibration. After every step
    // the controller's structures are bounded by Periods, goals and kicks.
    (:test)
    class BoundTrace {
        var r as SlRig;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var ticks as Number = 0;
        var budgetMs as Number;
        var kickoffAt as Number = 0;
        var stopTarget as Number = 0;     // stoppage played before End half
        var breakTicks as Number = 0;     // ticks left in the current Break
        var goalCalls as Number = 0;
        var kickTries as Number = 0;
        var kickTarget as Number;

        function initialize(s as Number, lg as Test.Logger) {
            seed = s;
            logger = lg;
            rng = new Prng(s);
            r = new SlRig();
            r.ctl.applyKnockout(rng.intIn(0, 3) != 0);
            r.ctl.applyScoreEnabled(rng.intIn(0, 3) != 0);
            var half = rng.intIn(1, 45);
            r.ctl.applyHalfLength(half);
            r.ctl.applyNumPeriods(rng.intIn(1, 2));
            r.ctl.applyEtLength(rng.intIn(1, half < 15 ? half : 15));   // 1..Half Length
            budgetMs = 60000 * rng.intIn(10, 120);
            kickTarget = rng.intIn(0, 70);
        }

        function fail(msg as String) as Boolean {
            logger.error("Property 8 seed " + seed + " step " + step + " tick " + ticks
                + " state " + r.ctl.getState() + " period " + r.ctl.getPeriod() + ": " + msg);
            return false;
        }

        function vibrations() as Number {
            var a = r.alr;
            return a.endOfHalfCount + a.goalTickCount + a.shootoutDecidedCount
                + a.sidelineOnCount + a.sidelineOffCount;
        }

        // One tick of 1 s to 2 min, with the per-tick work counted.
        function tick() as Boolean {
            var reads = r.met.readCount;
            var refreshes = r.rec.refreshCount;
            var vib = vibrations();
            r.time.advance(1000 * rng.intIn(1, 120));
            r.ctl.tick();
            ticks++;
            var dr = r.met.readCount - reads;
            var df = r.rec.refreshCount - refreshes;
            var dv = vibrations() - vib;
            if (dr > 1 || df > 1 || dv > 1) {
                return fail("one tick: " + dr + " metrics reads, " + df + " live refreshes, "
                    + dv + " vibrations");
            }
            return true;
        }

        function over() as Boolean {
            return r.time.nowMs() - kickoffAt >= budgetMs;
        }

        // PLAYING or PAUSED: End half once the Period length plus the drawn
        // stoppage is played or the budget is used; otherwise mostly ticks.
        function inPeriod() as Boolean {
            var c = r.ctl;
            if (over() || c.clockMs() >= c.periodLengthMs() + stopTarget) {
                c.onEndHalfConfirmed();
                stopTarget = 60000 * rng.intIn(0, 5);
                breakTicks = rng.intIn(0, 3);
                return true;
            }
            var a = rng.intIn(0, 9);
            if (a <= 6) {
                return tick();
            }
            if (a == 7) {
                c.onButton();
            } else if (a == 8) {
                goalCalls++;
                c.onGoal(rng.bool());
            } else {
                c.onUndoGoal();
            }
            return true;
        }

        // Returns false on a failed per-tick check.
        function act() as Boolean {
            var c = r.ctl;
            switch (c.getState()) {
                case MatchState.PLAYING:
                case MatchState.PAUSED:
                    return inPeriod();
                case MatchState.HALFTIME:
                    if (over()) {
                        c.onEndMatchConfirmed();
                    } else if (breakTicks > 0) {
                        breakTicks--;
                        return tick();
                    } else {
                        c.onButton();   // next kickoff
                    }
                    return true;
                case MatchState.FULL_TIME:
                    if (!over() && rng.bool()) {
                        c.onExtraTimeChosen();
                        breakTicks = rng.intIn(0, 3);
                    }
                    if (c.getState() == MatchState.FULL_TIME) {
                        c.onPenaltiesChosen();
                    }
                    if (c.getState() == MatchState.FULL_TIME) {
                        c.onFullTimeEndMatch();
                    }
                    return true;
                case MatchState.SHOOTOUT:
                    if (kickTries >= kickTarget) {
                        c.onEndShootoutConfirmed();
                        return true;
                    }
                    if (rng.intIn(0, 4) == 0) {
                        return tick();
                    }
                    c.onKick(kickTries % 2 == 0, rng.bool());
                    kickTries++;
                    return true;
                case MatchState.SUMMARY:
                    if (!tick()) {
                        return false;
                    }
                    c.onSummaryDone();
                    return true;
                case MatchState.SAVE_MENU:
                    c.onSaveChosen();
                    return true;
                default:
                    return tick();
            }
        }

        // Structures bounded by Periods, goals and kicks, not by ticks.
        function checkBounds() as Boolean {
            var c = r.ctl;
            var n = c.getPeriod();
            var maxP = c.numPeriods() + 2;
            if (n > maxP) {
                return fail("period " + n + " above " + maxP);
            }
            if (r.rec.closedLaps.size() > n && c.getState() != MatchState.PRE_MATCH) {
                return fail("closedLaps " + r.rec.closedLaps.size() + " for period " + n);
            }
            if (c.getState() == MatchState.PRE_MATCH) {
                return true;
            }
            var st = c.periodStats();
            if (st.size() > n) {
                return fail("periodStats size " + st.size() + " for period " + n);
            }
            var sc = c.score();
            if (sc != null && sc.home() + sc.away() > goalCalls) {
                return fail("score " + sc.home() + "-" + sc.away() + " above " + goalCalls
                    + " goals");
            }
            var sh = c.shootout();
            if (sh != null && (sh.size() > kickTries || sh.size() > 2 * Shootout.MAX_KICKS)) {
                return fail("shootout size " + sh.size() + " after " + kickTries + " kicks");
            }
            return true;
        }

        function run() as Boolean {
            kickoffAt = r.time.nowMs();
            r.ctl.onButton();   // kickoff
            if (r.ctl.getState() != MatchState.PLAYING) {
                return fail("kickoff failed");
            }
            stopTarget = 60000 * rng.intIn(0, 5);
            for (step = 1; step <= BOUND_MAX_STEPS; step++) {
                if (!act() || !checkBounds()) {
                    return false;
                }
                if (r.ctl.getState() == MatchState.PRE_MATCH) {
                    return true;   // saved
                }
            }
            return fail("no Save after " + BOUND_MAX_STEPS + " steps");
        }
    }

    function runBoundRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var failed = 0;
        for (var i = from; i < to; i++) {
            var t = new BoundTrace(P8_SEED_BASE + i, logger);
            if (!t.run()) {
                failed++;
                if (failed >= 3) {
                    break;   // the first counterexamples are logged
                }
            }
        }
        return failed == 0;
    }

    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkA(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 0, 10);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkB(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 10, 20);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkC(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 20, 30);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkD(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 30, 40);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkE(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 40, 50);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkF(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 50, 60);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkG(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 60, 70);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkH(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 70, 80);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkI(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 80, 90);
    }
    // Feature: in-match-focus-loss-hardening, Property 8: Bounded work per tick
    (:test)
    function boundedWorkJ(logger as Test.Logger) as Boolean {
        return runBoundRange(logger, 90, 100);
    }
}
