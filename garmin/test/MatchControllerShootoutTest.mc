import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerShootoutTests {
    // Example tests for the Shootout intents (extra-time-and-penalties task
    // 5.5; Req 5.4, 5.5, 5.6, 5.7, 5.10, 6.1, 6.3, 6.5, 7.8, 8.5, 10.3).
    (:test)
    class SoRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        function initialize(knockout as Boolean) {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), gps, alr, time, settings);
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
        // Two regulation halves, then Penalties: SHOOTOUT.
        function toShootout() as Void {
            playPeriod(60000);
            playPeriod(60000);
            ctl.onPenaltiesChosen();
        }
        function kicks(home as Boolean) as Number {
            var sh = ctl.shootout();
            return sh != null ? sh.kicks(home) : -1;
        }
    }
    (:test)
    module SoCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
        function ko(logger as Test.Logger, r as SoRig, et as Number, ph as Number, pa as Number) as Boolean {
            var ok = r.rec.etLen == et && r.rec.penHome == ph && r.rec.penAway == pa;
            if (!ok) {
                logger.error("knockout fields " + r.rec.etLen + "," + r.rec.penHome + "," + r.rec.penAway
                    + ", expected " + et + "," + ph + "," + pa);
            }
            return ok;
        }
    }

    // One vibration per Kick, pens written live, shootoutDecided once at the
    // undecided-to-decided change (home 3-0 after 3 Kicks each). Undo out of
    // the Decided Shootout and a Kick back into it fires a second time.
    (:test)
    function kicksDecidedAndUndo(logger as Test.Logger) as Boolean {
        var r = new SoRig(true);
        var c = r.ctl;
        r.toShootout();
        var a = r.alr;
        var base = c.decidedCount();
        c.onKick(true, true);
        var ok = SoCheck.ko(logger, r, 0, 1, 0);
        c.onKick(false, false);
        c.onKick(true, true);
        c.onKick(false, false);
        c.onKick(true, true);
        ok = ok && SoCheck.check(logger, a.shootoutDecidedCount == 0, "decided after 5 Kicks");
        c.onKick(false, false);   // 3-0 after 3 each: decided
        ok = ok && SoCheck.check(logger, a.goalTickCount == 6, "goalTick " + a.goalTickCount);
        ok = ok && SoCheck.check(logger, a.shootoutDecidedCount == 1 && c.decidedCount() == base + 1,
            "decided count " + a.shootoutDecidedCount);
        ok = ok && SoCheck.ko(logger, r, 0, 3, 0);
        c.onKick(true, false);    // still decided: no second alert
        ok = ok && SoCheck.check(logger, a.shootoutDecidedCount == 1, "alert while decided");
        ok = ok && SoCheck.check(logger, c.onUndoKick() && c.onUndoKick(), "undo failed");
        ok = ok && SoCheck.check(logger, a.shootoutDecidedCount == 1, "alert on undo out");
        ok = ok && SoCheck.ko(logger, r, 0, 3, 0);
        c.onKick(false, false);   // back into decided
        ok = ok && SoCheck.check(logger, a.shootoutDecidedCount == 2 && c.decidedCount() == base + 2,
            "second decided " + a.shootoutDecidedCount);
        ok = ok && SoCheck.check(logger, a.goalTickCount == 8, "goalTick on undo " + a.goalTickCount);
        ok = ok && SoCheck.check(logger, c.getState() == MatchState.SHOOTOUT, "state changed");
        // The Session timer runs in the Shootout; GPS stays off.
        ok = ok && SoCheck.check(logger, !r.gps.enabled && r.rec.started, "GPS on or timer off");
        return ok;
    }

    // Undo with no Kick returns false; the 31st Kick for a team is ignored
    // (no vibration, no field write).
    (:test)
    function undoEmptyAndKickCap(logger as Test.Logger) as Boolean {
        var r = new SoRig(true);
        var c = r.ctl;
        r.toShootout();
        var writes = r.rec.count("setKnockoutFields");
        var ok = SoCheck.check(logger, !c.onUndoKick(), "undo on empty Shootout");
        ok = ok && SoCheck.check(logger, r.rec.count("setKnockoutFields") == writes, "write on empty undo");
        for (var i = 0; i < 30; i++) {
            c.onKick(true, false);
        }
        writes = r.rec.count("setKnockoutFields");
        c.onKick(true, true);
        ok = ok && SoCheck.check(logger, r.kicks(true) == 30, "home kicks " + r.kicks(true));
        ok = ok && SoCheck.check(logger, r.alr.goalTickCount == 30, "goalTick " + r.alr.goalTickCount);
        ok = ok && SoCheck.check(logger, r.rec.count("setKnockoutFields") == writes, "write on 31st Kick");
        c.onKick(false, true);    // the other team is not capped
        ok = ok && SoCheck.check(logger, r.kicks(false) == 1, "away kick ignored");
        return ok;
    }

    // Lock accepted in SHOOTOUT; locked Kicks change nothing.
    (:test)
    function lockedKicksIgnored(logger as Test.Logger) as Boolean {
        var r = new SoRig(true);
        var c = r.ctl;
        r.toShootout();
        c.setLocked(true);
        var ok = SoCheck.check(logger, c.isLocked(), "lock rejected in SHOOTOUT");
        var calls = r.rec.calls.size();
        c.onKick(true, true);
        ok = ok && SoCheck.check(logger, r.kicks(true) == 0 && r.alr.goalTickCount == 0, "locked Kick");
        ok = ok && SoCheck.check(logger, r.rec.calls.size() == calls, "port call while locked");
        c.setLocked(false);
        c.onKick(true, true);
        ok = ok && SoCheck.check(logger, r.kicks(true) == 1, "unlocked Kick ignored");
        return ok;
    }

    // End shootout (also when locked): Elapsed frozen, final pens written,
    // Summary(ENDED_AT_SHOOTOUT), unlocked. Resume returns to SHOOTOUT with
    // the Kicks kept and no port call; Save writes the pens.
    (:test)
    function endShootoutSummaryResume(logger as Test.Logger) as Boolean {
        var r = new SoRig(true);
        var c = r.ctl;
        r.toShootout();
        c.onKick(true, true);
        c.onKick(false, false);
        c.setLocked(true);
        c.onEndShootoutConfirmed();
        var ok = SoCheck.check(logger, c.getState() == MatchState.SUMMARY
            && c.endReason() == MatchState.ENDED_AT_SHOOTOUT, "not Summary(ENDED_AT_SHOOTOUT)");
        ok = ok && SoCheck.check(logger, !c.isLocked(), "still locked");
        ok = ok && SoCheck.ko(logger, r, 0, 1, 0);
        var frozen = c.summaryElapsedMs();
        r.time.advance(60000);
        c.tick();
        ok = ok && SoCheck.check(logger, c.summaryElapsedMs() == frozen, "Elapsed not frozen");
        c.onSummaryDone();
        r.time.advance(5000);
        c.tick();
        ok = ok && SoCheck.check(logger, c.summaryElapsedMs() == frozen, "Elapsed not frozen in Save menu");
        var calls = r.rec.calls.size();
        var gpsCalls = r.gps.enableCalls + r.gps.disableCalls;
        c.onResumeChosen();
        ok = ok && SoCheck.check(logger, c.getState() == MatchState.SHOOTOUT && c.endReason() == null,
            "Resume not SHOOTOUT");
        ok = ok && SoCheck.check(logger, r.kicks(true) == 1 && r.kicks(false) == 1, "Kicks lost");
        // Resume restarts the Session timer: exactly one start, no GPS call.
        ok = ok && SoCheck.check(logger, r.rec.calls.size() == calls + 1 && r.rec.calls[calls].equals("start")
            && r.gps.enableCalls + r.gps.disableCalls == gpsCalls, "port call on Resume");
        c.onKick(true, true);
        c.onEndShootoutConfirmed();
        c.onSummaryDone();
        ok = ok && SoCheck.check(logger, c.onSaveChosen(), "save failed");
        ok = ok && SoCheck.ko(logger, r, 0, 2, 0);
        ok = ok && SoCheck.check(logger, r.rec.closedLaps.size() == 2, "laps " + r.rec.closedLaps);
        return ok;
    }

    // A 0-0 Shootout after Extra time is written as (et, 0, 0), distinct from
    // "not played" (255).
    (:test)
    function zeroZeroShootoutAfterEt(logger as Test.Logger) as Boolean {
        var r = new SoRig(true);
        var c = r.ctl;
        r.playPeriod(60000);
        r.playPeriod(60000);
        c.onExtraTimeChosen();
        r.playPeriod(300000);
        r.playPeriod(300000);
        c.onPenaltiesChosen();
        var ok = SoCheck.check(logger, c.getState() == MatchState.SHOOTOUT, "no Shootout after ET2");
        c.onEndShootoutConfirmed();
        ok = ok && SoCheck.ko(logger, r, 5, 0, 0);
        c.onSummaryDone();
        ok = ok && SoCheck.check(logger, c.onSaveChosen(), "save failed");
        ok = ok && SoCheck.ko(logger, r, 5, 0, 0);
        ok = ok && SoCheck.check(logger, r.rec.closedLaps.size() == 4, "laps " + r.rec.closedLaps);
        return ok;
    }

    // Knockout off at kickoff, on at End half: Kicks and End shootout work
    // but no knockout field is ever written (Req 8.3).
    (:test)
    function knockoutOffAtKickoffNoPenFields(logger as Test.Logger) as Boolean {
        var r = new SoRig(false);
        var c = r.ctl;
        r.playPeriod(60000);
        c.applyKnockout(true);
        r.playPeriod(60000);
        c.onPenaltiesChosen();
        c.onKick(true, true);
        c.onUndoKick();
        c.onKick(false, true);
        c.onEndShootoutConfirmed();
        c.onSummaryDone();
        var ok = SoCheck.check(logger, c.onSaveChosen(), "save failed");
        ok = ok && SoCheck.check(logger, r.rec.count("setKnockoutFields") == 0, "knockout fields written");
        ok = ok && SoCheck.check(logger, r.alr.goalTickCount == 2, "goalTick " + r.alr.goalTickCount);
        return ok;
    }
}
