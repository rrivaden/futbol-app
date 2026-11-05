import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerEndMatchTests {
    // Example tests for the button prompt guard endHalfDue() (Req 7.7) and End
    // Match from Halftime (Req 1.6, 6.10, 7.8): Summary after Period k, Save
    // closes exactly k laps, Resume returns to Halftime with the halftime
    // timer continuing, END_MATCH is a no-op outside Halftime, GPS stays off.
    (:test)
    class EmRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var gps as FakeGps;
        var settings as SettingsModel;
        var ctl as MatchController;
        function initialize(numPeriods as Number, halfLen as Number) {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            gps = new FakeGps();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), gps, new FakeAlerts(), time, settings);
            ctl.applyNumPeriods(numPeriods);
            ctl.applyHalfLength(halfLen);
        }
        // Plays `n` Periods of `ms` each from PreMatch, ending each with End
        // Half, so the rig ends in Halftime after Period n (n < numPeriods).
        function playToHalftime(n as Number, ms as Number) as Void {
            for (var p = 1; p <= n; p++) {
                ctl.onButton();   // kickoff or next Period
                time.advance(ms);
                ctl.onEndHalfConfirmed();
                if (p < n) {
                    time.advance(60000);   // Halftime
                }
            }
        }
    }
    (:test)
    module EmCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
        // closedLaps equals `want` ([period, stoppageSec] per lap, in order).
        function laps(logger as Test.Logger, r as EmRig, want as Array<Array<Number>>) as Boolean {
            var got = r.rec.closedLaps;
            var ok = got.size() == want.size();
            for (var i = 0; ok && i < got.size(); i++) {
                ok = got[i][0] == want[i][0] && got[i][1] == want[i][1];
            }
            if (!ok) {
                logger.error("closedLaps " + got + ", expected " + want);
            }
            return ok;
        }
    }

    // endHalfDue: false below Half Length, true from it, only in Playing.
    (:test)
    function endHalfDueAroundBoundary(logger as Test.Logger) as Boolean {
        var r = new EmRig(2, 1);
        var c = r.ctl;
        var ok = EmCheck.check(logger, !c.endHalfDue(), "due in PreMatch");
        c.onButton();
        r.time.advance(59999);
        ok = EmCheck.check(logger, !c.endHalfDue(), "due at 59999 ms") && ok;
        r.time.advance(1);
        ok = EmCheck.check(logger, c.endHalfDue(), "not due at 60000 ms") && ok;
        c.setLocked(true);
        ok = EmCheck.check(logger, c.endHalfDue(), "lock changes endHalfDue") && ok;
        c.setLocked(false);
        c.onButton();   // pause (the controller's button still pauses)
        ok = EmCheck.check(logger, c.getState() == MatchState.PAUSED && !c.endHalfDue(), "due in Paused") && ok;
        c.onButton();
        ok = EmCheck.check(logger, c.endHalfDue(), "not due after resume") && ok;
        c.applyHalfLength(2);   // above the clock again
        ok = EmCheck.check(logger, !c.endHalfDue(), "due after Half Length raised") && ok;
        r.time.advance(60000);
        ok = EmCheck.check(logger, c.endHalfDue(), "not due at new Half Length") && ok;
        c.onEndHalfConfirmed();
        ok = EmCheck.check(logger, c.getState() == MatchState.HALFTIME && !c.endHalfDue(), "due in Halftime") && ok;
        return ok;
    }

    // End Match after Period 1: Summary(ENDED_AT_HALFTIME), exactly one
    // recorder call (stop() at Summary entry), no GPS call, GPS off, lock cleared, only Period 1 in periodStats; Save closes 1 lap.
    (:test)
    function endMatchAfterOnePeriodSavesOneLap(logger as Test.Logger) as Boolean {
        var r = new EmRig(2, 1);
        var c = r.ctl;
        r.playToHalftime(1, 90000);   // stoppage 30 s
        r.time.advance(120000);
        c.setLocked(true);
        var calls = r.rec.calls.size();
        var gpsCalls = r.gps.enableCalls + r.gps.disableCalls;
        c.onEndMatchConfirmed();
        var ok = EmCheck.check(logger, c.getState() == MatchState.SUMMARY, "state " + c.getState());
        ok = EmCheck.check(logger, c.endReason() == MatchState.ENDED_AT_HALFTIME, "endReason " + c.endReason()) && ok;
        ok = EmCheck.check(logger, c.getPeriod() == 1 && c.clockMs() == 90000,
            "period/clock " + c.getPeriod() + "/" + c.clockMs()) && ok;
        ok = EmCheck.check(logger, !c.isLocked(), "lock not cleared") && ok;
        ok = EmCheck.check(logger, r.rec.calls.size() == calls + 1 && r.rec.calls[calls].equals("stop")
            && !r.rec.started, "recorder calls on End Match " + r.rec.calls.slice(calls, null)) && ok;
        ok = EmCheck.check(logger, !r.gps.enabled && r.gps.enableCalls + r.gps.disableCalls == gpsCalls,
            "GPS touched on End Match") && ok;
        ok = EmCheck.check(logger, c.halftimeMs() == 0, "halftimeMs in Summary " + c.halftimeMs()) && ok;
        var ps = c.periodStats();
        ok = EmCheck.check(logger, ps.size() == 1 && ps[0].period == 1, "periodStats " + ps.size()) && ok;
        ok = EmCheck.check(logger, c.minNumPeriods() == 1, "minNumPeriods in Summary " + c.minNumPeriods()) && ok;
        r.time.advance(30000);
        ok = EmCheck.check(logger, c.clockMs() == 90000, "clock moved in Summary") && ok;
        c.onSummaryDone();
        ok = EmCheck.check(logger, c.getState() == MatchState.SAVE_MENU && c.minNumPeriods() == 1,
            "SaveMenu / minNumPeriods " + c.minNumPeriods()) && ok;
        ok = EmCheck.check(logger, c.onSaveChosen(), "save failed") && ok;
        ok = EmCheck.laps(logger, r, [[1, 30]] as Array<Array<Number>>) && ok;
        ok = EmCheck.check(logger, r.rec.count("addLap") == 0, "addLap " + r.rec.count("addLap")) && ok;
        ok = EmCheck.check(logger, c.getState() == MatchState.PRE_MATCH && !r.gps.enabled, "not clean PreMatch") && ok;
        return ok;
    }

    // End Match after Period 2 of 3: exactly 2 laps with their own Stoppage Time.
    (:test)
    function endMatchAfterTwoPeriodsSavesTwoLaps(logger as Test.Logger) as Boolean {
        var r = new EmRig(3, 1);
        var c = r.ctl;
        r.playToHalftime(2, 75000);   // stoppage 15 s each
        c.onEndMatchConfirmed();
        var ok = EmCheck.check(logger, c.getState() == MatchState.SUMMARY && c.getPeriod() == 2,
            "state/period " + c.getState() + "/" + c.getPeriod());
        ok = EmCheck.check(logger, c.periodStats().size() == 2, "periodStats " + c.periodStats().size()) && ok;
        c.onButton();   // Summary -> SaveMenu
        ok = EmCheck.check(logger, c.onSaveChosen(), "save failed") && ok;
        ok = EmCheck.laps(logger, r, [[1, 15], [2, 15]] as Array<Array<Number>>) && ok;
        ok = EmCheck.check(logger, r.rec.count("addLap") == 1, "addLap " + r.rec.count("addLap")) && ok;
        return ok;
    }

    // Resume after End Match: back to Halftime, halftime timer continues from
    // its value at End Match, exactly one recorder call (start(): the Session
    // timer runs in every Break) and no GPS call; the next kickoff then closes
    // lap 1 as usual.
    (:test)
    function resumeAfterEndMatchReturnsToHalftime(logger as Test.Logger) as Boolean {
        var r = new EmRig(2, 1);
        var c = r.ctl;
        r.playToHalftime(1, 70000);   // stoppage 10 s
        r.time.advance(120000);
        c.onEndMatchConfirmed();
        r.time.advance(300000);
        c.onSummaryDone();
        r.time.advance(5000);
        var calls = r.rec.calls.size();
        c.onResumeChosen();
        var ok = EmCheck.check(logger, c.getState() == MatchState.HALFTIME, "state " + c.getState());
        ok = EmCheck.check(logger, c.getPeriod() == 1 && c.clockMs() == 70000 && c.endReason() == null,
            "period/clock/endReason " + c.getPeriod() + "/" + c.clockMs() + "/" + c.endReason()) && ok;
        ok = EmCheck.check(logger, c.halftimeMs() == 120000, "halftimeMs " + c.halftimeMs()) && ok;
        ok = EmCheck.check(logger, r.rec.calls.size() == calls + 1 && r.rec.calls[calls].equals("start")
            && r.rec.started, "recorder calls on Resume " + r.rec.calls.slice(calls, null)) && ok;
        ok = EmCheck.check(logger, !r.gps.enabled, "GPS on after Resume") && ok;
        ok = EmCheck.check(logger, c.minNumPeriods() == 2, "minNumPeriods " + c.minNumPeriods()) && ok;
        r.time.advance(10000);
        ok = EmCheck.check(logger, c.halftimeMs() == 130000 && c.clockMs() == 70000,
            "halftime/clock after +10 s " + c.halftimeMs() + "/" + c.clockMs()) && ok;
        c.onButton();   // next Period
        ok = EmCheck.check(logger, c.getState() == MatchState.PLAYING && c.getPeriod() == 2 && c.clockMs() == 0,
            "kickoff after Resume") && ok;
        ok = EmCheck.check(logger, r.gps.enabled && r.rec.started, "GPS/recorder not started at kickoff") && ok;
        ok = EmCheck.laps(logger, r, [[1, 10]] as Array<Array<Number>>) && ok;
        return ok;
    }

    // Number of Periods lowered to k in SaveMenu after End Match: Resume raises
    // it to k + 1 so Halftime's minimum still holds.
    (:test)
    function resumeAfterEndMatchRaisesNumPeriods(logger as Test.Logger) as Boolean {
        var r = new EmRig(2, 1);
        var c = r.ctl;
        r.playToHalftime(1, 30000);
        c.onEndMatchConfirmed();
        c.onSummaryDone();
        var ok = EmCheck.check(logger, c.applyNumPeriods(1), "numPeriods 1 rejected in SaveMenu (min k)");
        c.onResumeChosen();
        ok = EmCheck.check(logger, c.getState() == MatchState.HALFTIME, "state " + c.getState()) && ok;
        ok = EmCheck.check(logger, r.settings.numPeriods() == 2, "numPeriods " + r.settings.numPeriods()) && ok;
        ok = EmCheck.check(logger, r.rec.numPeriods == 2, "session field numPeriods " + r.rec.numPeriods) && ok;
        return ok;
    }

    // END_MATCH outside Halftime is a no-op: same state, no recorder calls.
    (:test)
    function endMatchIgnoredOutsideHalftime(logger as Test.Logger) as Boolean {
        var r = new EmRig(1, 1);
        var c = r.ctl;
        var ok = true;
        // PreMatch, Playing, Paused, Summary(FINISHED), SaveMenu.
        for (var k = 0; k < 5; k++) {
            if (k == 1) {
                c.onButton();
            } else if (k == 2) {
                c.onButton();
            } else if (k == 3) {
                c.onEndHalfConfirmed();
            } else if (k == 4) {
                c.onSummaryDone();
            }
            var st = c.getState();
            var calls = r.rec.calls.size();
            var reason = c.endReason();
            c.onEndMatchConfirmed();
            ok = EmCheck.check(logger, c.getState() == st && c.endReason() == reason
                && r.rec.calls.size() == calls, "End Match acted in state " + st) && ok;
        }
        return ok;
    }

    // App exit in Summary after End Match keeps the Match with exactly k laps.
    (:test)
    function appExitAfterEndMatchSavesKLaps(logger as Test.Logger) as Boolean {
        var r = new EmRig(3, 1);
        var c = r.ctl;
        r.playToHalftime(2, 60000);
        c.onEndMatchConfirmed();
        c.onAppExit();
        var ok = EmCheck.check(logger, c.getState() == MatchState.PRE_MATCH && !r.gps.enabled, "not PreMatch / GPS");
        ok = EmCheck.check(logger, r.rec.count("save") == 1, "save count " + r.rec.count("save")) && ok;
        ok = EmCheck.laps(logger, r, [[1, 0], [2, 0]] as Array<Array<Number>>) && ok;
        return ok;
    }
}
