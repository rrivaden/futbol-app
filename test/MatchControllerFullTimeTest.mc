import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerFullTimeTests {
    // Example tests for FULL_TIME, Extra time and the knockout fields
    // (extra-time-and-penalties task 5.3; Req 1.1, 1.3, 1.4, 1.9, 1.10, 1.11,
    // 2.3, 7.6, 7.7, 8.2, 8.3, 8.4, 11.8).
    (:test)
    class FtRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var gps as FakeGps;
        var settings as SettingsModel;
        var ctl as MatchController;
        function initialize(knockout as Boolean) {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            gps = new FakeGps();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), gps, new FakeAlerts(), time, settings);
            ctl.applyHalfLength(6);   // ET Length is 1..Half Length
            ctl.applyEtLength(5);
            ctl.applyKnockout(knockout);
        }
        // Button (kickoff or next Period), play `ms`, End half.
        function playPeriod(ms as Number) as Void {
            ctl.onButton();
            time.advance(ms);
            ctl.onEndHalfConfirmed();
            time.advance(30000);
        }
    }
    (:test)
    module FtCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
        // knockoutFields of the FieldSpec passed to create (false if none).
        function specKo(r as FtRig) as Boolean {
            var f = r.rec.createdFields;
            return f != null && f.knockoutFields;
        }
        function ko(logger as Test.Logger, r as FtRig, et as Number, ph as Number, pa as Number) as Boolean {
            var ok = r.rec.etLen == et && r.rec.penHome == ph && r.rec.penAway == pa;
            if (!ok) {
                logger.error("knockout fields " + r.rec.etLen + "," + r.rec.penHome + "," + r.rec.penAway
                    + ", expected " + et + "," + ph + "," + pa);
            }
            return ok;
        }
    }

    // Knockout on: P2 -> FULL_TIME, Extra time, ET1 -> ET Halftime, ET2 ->
    // FULL_TIME (no Extra time offered), Penalties, Save: 4 laps.
    (:test)
    function knockoutOnFullMatchToShootout(logger as Test.Logger) as Boolean {
        var r = new FtRig(true);
        var c = r.ctl;
        r.playPeriod(60000);   // P1 -> Halftime
        var ok = FtCheck.check(logger, c.getState() == MatchState.HALFTIME, "P1 not Halftime");
        ok = ok && FtCheck.check(logger, FtCheck.specKo(r), "spec knockout off");
        ok = ok && FtCheck.ko(logger, r, 0, 255, 255);
        r.playPeriod(60000);   // P2 -> FULL_TIME
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.FULL_TIME, "P2 not FULL_TIME");
        ok = ok && FtCheck.check(logger, !r.gps.enabled && r.rec.started, "GPS on or timer off in FULL_TIME");
        ok = ok && FtCheck.check(logger, r.rec.count("addLap") == 1, "addLap in FULL_TIME");
        ok = ok && FtCheck.check(logger, c.offersExtraTime(), "no Extra time after P2");
        ok = ok && FtCheck.check(logger, c.breakKind() == Periods.BREAK_FULL_TIME, "break kind FT");
        ok = ok && FtCheck.check(logger, !c.applyNumPeriods(3), "numPeriods change in FULL_TIME");
        c.onExtraTimeChosen();
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.HALFTIME && c.etPlayed(), "no ET Break");
        ok = ok && FtCheck.check(logger, c.breakKind() == Periods.BREAK_ET, "break kind ET");
        ok = ok && FtCheck.ko(logger, r, 5, 255, 255);
        ok = ok && FtCheck.check(logger, !c.applyNumPeriods(3), "numPeriods change after ET");
        c.applyEtLength(6);
        ok = ok && FtCheck.ko(logger, r, 6, 255, 255);
        r.playPeriod(400000);   // P3 (ET1) -> ET Halftime, 40 s stoppage
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.HALFTIME, "ET1 not Halftime");
        ok = ok && FtCheck.check(logger, c.breakKind() == Periods.BREAK_ET_HALF_TIME, "break kind ET HT");
        r.playPeriod(360000);   // P4 (ET2) -> FULL_TIME
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.FULL_TIME, "ET2 not FULL_TIME");
        ok = ok && FtCheck.check(logger, !c.offersExtraTime(), "Extra time after ET2");
        c.onExtraTimeChosen();
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.FULL_TIME, "Extra time accepted after ET2");
        c.onPenaltiesChosen();
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.SHOOTOUT && c.shootout() != null,
            "no Shootout");
        ok = ok && FtCheck.check(logger, !r.gps.enabled && r.rec.started, "GPS on or timer off in SHOOTOUT");
        // Save is reachable only via Summary; exit saves from SHOOTOUT.
        c.onAppExit();
        ok = ok && FtCheck.check(logger, r.rec.saved && r.rec.closedLaps.size() == 4, "laps " + r.rec.closedLaps);
        ok = ok && FtCheck.check(logger, r.rec.closedLaps[2][0] == 3 && r.rec.closedLaps[2][1] == 40,
            "ET1 lap " + r.rec.closedLaps[2]);
        ok = ok && FtCheck.ko(logger, r, 6, 0, 0);
        ok = ok && FtCheck.check(logger, r.rec.numPeriods == 2, "num_periods " + r.rec.numPeriods);
        return ok;
    }

    // Knockout read at End half (Req 1.11): off at kickoff then on gives
    // FULL_TIME but no knockout fields; End match then Resume reopens P2 with
    // GPS back on and no new lap (Req 7.6).
    (:test)
    function knockoutTurnedOnLaterEndMatchResume(logger as Test.Logger) as Boolean {
        var r = new FtRig(false);
        var c = r.ctl;
        r.playPeriod(60000);
        c.applyKnockout(true);
        r.playPeriod(60000);
        var ok = FtCheck.check(logger, c.getState() == MatchState.FULL_TIME, "P2 not FULL_TIME");
        ok = ok && FtCheck.check(logger, !FtCheck.specKo(r), "spec knockout on");
        c.onEndMatchConfirmed();
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.SUMMARY
            && c.endReason() == MatchState.FINISHED, "End match not FINISHED");
        var frozen = c.summaryElapsedMs();
        r.time.advance(60000);
        c.tick();
        ok = ok && FtCheck.check(logger, c.summaryElapsedMs() == frozen, "Elapsed not frozen");
        c.onSummaryDone();
        var enables = r.gps.enableCalls;
        var clock = c.clockMs();
        c.onResumeChosen();
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.PLAYING && c.getPeriod() == 2, "not P2");
        ok = ok && FtCheck.check(logger, r.gps.enabled && r.gps.enableCalls == enables + 1, "GPS not on");
        ok = ok && FtCheck.check(logger, r.rec.started && r.rec.count("addLap") == 1, "timer/lap");
        r.time.advance(1000);
        ok = ok && FtCheck.check(logger, c.clockMs() == clock + 1000, "clock not continuing");
        c.onButton();
        c.onEndHalfConfirmed();
        c.onPenaltiesChosen();
        c.onAppExit();
        ok = ok && FtCheck.check(logger, r.rec.count("setKnockoutFields") == 0, "knockout fields written");
        return ok;
    }

    // Knockout on at kickoff, off at End half: today's FINISHED path, with the
    // (0, 255, 255) knockout fields from kickoff and at save (Req 1.10, 11.2).
    (:test)
    function knockoutOffAtEndHalfFinishes(logger as Test.Logger) as Boolean {
        var r = new FtRig(true);
        var c = r.ctl;
        r.playPeriod(60000);
        c.applyKnockout(false);
        r.playPeriod(60000);
        var ok = FtCheck.check(logger, c.getState() == MatchState.SUMMARY
            && c.endReason() == MatchState.FINISHED, "P2 not Summary(FINISHED)");
        var disables = r.gps.disableCalls;
        c.onSummaryDone();
        c.onResumeChosen();
        ok = ok && FtCheck.check(logger, r.gps.enableCalls == 2 && r.gps.disableCalls == disables,
            "GPS calls changed on Resume");
        c.onButton();
        c.onEndHalfConfirmed();
        c.onSummaryDone();
        ok = ok && FtCheck.check(logger, c.onSaveChosen(), "save failed");
        ok = ok && FtCheck.check(logger, r.rec.count("setKnockoutFields") == 2, "knockout calls "
            + r.rec.count("setKnockoutFields"));
        ok = ok && FtCheck.ko(logger, r, 0, 255, 255);
        return ok;
    }

    // End match in the ET Break, Resume: back to the ET Break, Number of
    // Periods not raised (Req 7.7, 11.8).
    (:test)
    function resumeInEtBreakKeepsNumPeriods(logger as Test.Logger) as Boolean {
        var r = new FtRig(true);
        var c = r.ctl;
        r.playPeriod(60000);
        r.playPeriod(60000);
        c.onExtraTimeChosen();
        r.time.advance(20000);
        c.onEndMatchConfirmed();
        var ok = FtCheck.check(logger, c.endReason() == MatchState.ENDED_AT_HALFTIME, "not ENDED_AT_HALFTIME");
        c.onSummaryDone();
        var calls = r.rec.calls.size();
        c.onResumeChosen();
        ok = ok && FtCheck.check(logger, c.getState() == MatchState.HALFTIME
            && c.breakKind() == Periods.BREAK_ET, "not back in ET Break");
        ok = ok && FtCheck.check(logger, c.numPeriods() == 2, "numPeriods " + c.numPeriods());
        // Resume restarts the Session timer (it runs in every Break): one start.
        ok = ok && FtCheck.check(logger, r.rec.calls.size() == calls + 1 && r.rec.calls[calls].equals("start")
            && r.rec.started && !r.gps.enabled, "port calls on Resume");
        ok = ok && FtCheck.check(logger, c.halftimeMs() == 20000, "break " + c.halftimeMs());
        return ok;
    }
}
