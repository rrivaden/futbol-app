import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerSummaryElapsedTests {
    // Example tests for summaryElapsedMs() (Req 6.11): the Summary "Elapsed"
    // value is frozen when the Match ends (last End Half, End Match), live
    // again after Resume and frozen anew at the next end; Summary(STOPPED) is
    // frozen at the Stop too (bugfix Req 2.8), although its Match Clock still
    // runs.
    (:test)
    class SeRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var ctl as MatchController;
        function initialize() {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(), time, settings);
            ctl.applyNumPeriods(2);
            ctl.applyHalfLength(1);
        }
        // Advance and tick, so snapshot() is fresh.
        function wait(ms as Number) as Void {
            time.advance(ms);
            ctl.tick();
        }
        // Kickoff, Period 1, halftime, Period 2 (60 s each), ending in Halftime
        // when toHalftime, else in Summary(FINISHED).
        function play(toHalftime as Boolean) as Void {
            ctl.onButton();
            wait(60000);
            ctl.onEndHalfConfirmed();
            wait(60000);
            if (toHalftime) {
                return;
            }
            ctl.onButton();
            wait(60000);
            ctl.onEndHalfConfirmed();
        }
    }
    (:test)
    module SeCheck {
        function ok(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
        function eq(logger as Test.Logger, got as Number?, want as Number?, msg as String) as Boolean {
            var ok = (got == null && want == null) || (got != null && want != null && got == want);
            if (!ok) {
                logger.error(msg + ": got " + got + ", expected " + want);
            }
            return ok;
        }
    }
    // Last End Half: Summary and SaveMenu show the value at the end, while the
    // Session's own elapsed time keeps growing.
    (:test)
    function summaryElapsedFrozenAfterLastEndHalf(logger as Test.Logger) as Boolean {
        var r = new SeRig();
        r.play(false);
        var atEnd = r.rec.elapsedMs();
        var ok = SeCheck.ok(logger, r.ctl.getState() == MatchState.SUMMARY, "state");
        ok = SeCheck.eq(logger, atEnd, 180000, "session elapsed at end") && ok;
        r.wait(5000);
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), atEnd, "Summary elapsed after 5 s") && ok;
        ok = SeCheck.eq(logger, r.ctl.snapshot().elapsedTimeMs, 185000, "snapshot keeps counting") && ok;
        r.ctl.onSummaryDone();
        r.wait(7000);
        ok = SeCheck.ok(logger, r.ctl.getState() == MatchState.SAVE_MENU, "state after done") && ok;
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), atEnd, "SaveMenu elapsed") && ok;
        return ok;
    }
    // End Match from Halftime freezes it too.
    (:test)
    function summaryElapsedFrozenAfterEndMatch(logger as Test.Logger) as Boolean {
        var r = new SeRig();
        r.play(true);
        r.ctl.onEndMatchConfirmed();
        var atEnd = r.rec.elapsedMs();
        var ok = SeCheck.ok(logger, r.ctl.endReason() == MatchState.ENDED_AT_HALFTIME, "end reason");
        r.wait(9000);
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), atEnd, "Summary elapsed after 9 s") && ok;
        // Resume -> Halftime: live again.
        r.ctl.onSummaryDone();
        r.ctl.onResumeChosen();
        r.wait(1000);
        ok = SeCheck.ok(logger, r.ctl.getState() == MatchState.HALFTIME, "state after resume") && ok;
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), r.rec.elapsedMs(), "live after resume") && ok;
        return ok;
    }
    // Resume from FINISHED: live while playing on, frozen again at the next end.
    (:test)
    function summaryElapsedResumeThenFreezesAgain(logger as Test.Logger) as Boolean {
        var r = new SeRig();
        r.play(false);
        var first = r.rec.elapsedMs();
        r.wait(4000);
        r.ctl.onSummaryDone();
        r.ctl.onResumeChosen();
        r.wait(20000);
        var ok = SeCheck.ok(logger, r.ctl.getState() == MatchState.PLAYING, "state after resume");
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), r.rec.elapsedMs(), "live while playing") && ok;
        r.ctl.onEndHalfConfirmed();
        var second = r.rec.elapsedMs();
        ok = SeCheck.eq(logger, second, (first as Number) + 24000, "second end elapsed") && ok;
        r.wait(6000);
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), second, "frozen at the second end") && ok;
        return ok;
    }
    // Summary(STOPPED): Elapsed is frozen at the Stop (bugfix Req 2.8).
    (:test)
    function summaryElapsedStoppedFrozen(logger as Test.Logger) as Boolean {
        var r = new SeRig();
        r.ctl.onButton();
        r.wait(30000);
        r.ctl.onButton();          // Paused
        r.ctl.onStopTapped();      // Summary(STOPPED)
        r.wait(1000);
        var e1 = r.ctl.summaryElapsedMs();
        var ok = SeCheck.ok(logger, r.ctl.endReason() == MatchState.STOPPED, "end reason");
        ok = SeCheck.eq(logger, e1, 30000, "elapsed in Summary(STOPPED), frozen at the Stop") && ok;
        r.wait(5000);
        ok = SeCheck.eq(logger, r.ctl.summaryElapsedMs(), 30000, "elapsed frozen 5 s later") && ok;
        return ok;
    }
}
