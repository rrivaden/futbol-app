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
