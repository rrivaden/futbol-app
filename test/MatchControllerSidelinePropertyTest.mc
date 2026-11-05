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
}
