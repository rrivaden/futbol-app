import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerFlowTests {
    // Example tests for MatchController task 7.2: End Half (non-last and last),
    // Halftime -> next Period, Resume from STOPPED and FINISHED, Save/Discard
    // success and failure, tick (end-of-half alert, stats sampling), lock,
    // minNumPeriods and the settings wrappers, and onAppExit.

    // GPS fake that also records how many recorder calls had happened when it was
    // disabled, so tests can check GPS-off ordering against the recorder log.
    (:test)
    class FlowGps extends FakeGps {
        var recCallsAtDisable as Number? = null;
        private var _rec as FakeRecorder;

        function initialize(rec as FakeRecorder) {
            FakeGps.initialize();
            _rec = rec;
        }

        function disable() as Void {
            recCallsAtDisable = _rec.calls.size();
            FakeGps.disable();
        }
    }

    // Controller wired to fakes (mirrors LifecycleRig, with FlowGps).
    (:test)
    class FlowRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FlowGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        var updates as Number = 0;
        var stateChanges as Number = 0;

        function initialize() {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FlowGps(rec);
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
            ctl.setOnUpdate(method(:onUpdate));
            ctl.setOnStateChange(method(:onStateChange));
        }

        function onUpdate() as Void {
            updates++;
        }

        function onStateChange() as Void {
            stateChanges++;
        }

        // Kickoff, play `ms`, End Half (non-last) -> Halftime.
        function toHalftime(ms as Number) as Boolean {
            ctl.onButton();
            time.advance(ms);
            ctl.onEndHalfConfirmed();
            return ctl.getState() == MatchState.HALFTIME;
        }

        // From Playing: End Half in the last Period -> Summary -> SaveMenu.
        function finishToSaveMenu() as Boolean {
            ctl.onEndHalfConfirmed();
            ctl.onSummaryDone();
            return ctl.getState() == MatchState.SAVE_MENU && ctl.endReason() == MatchState.FINISHED;
        }

        // From Playing: pause, Stop tap, leave Summary -> SaveMenu(STOPPED).
        function stopToSaveMenu() as Boolean {
            ctl.onButton();
            ctl.onStopTapped();
            ctl.onSummaryDone();
            return ctl.getState() == MatchState.SAVE_MENU && ctl.endReason() == MatchState.STOPPED;
        }

        // Recorder calls after the first `from` entries.
        function callsFrom(from as Number) as Array<String> {
            return rec.calls.slice(from, null);
        }
    }

    (:test)
    module FlowCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }

        function same(logger as Test.Logger, got as Array<String>, expected as Array<String>) as Boolean {
            var ok = got.size() == expected.size();
            for (var i = 0; ok && i < got.size(); i++) {
                ok = got[i].equals(expected[i]);
            }
            if (!ok) {
                logger.error("recorder calls " + got + ", expected " + expected);
            }
            return ok;
        }
    }

    // End Half in Period 1 of 2 from Playing (Req 4.4, 5.1, 5.3, 4.6, 10.6, 2.13):
    // lap fields, then GPS off, no stop() (the Session timer runs through
    // Halftime) and no addLap (lap 1 stays open); clock frozen in Halftime;
    // then the button closes lap 1 (lap fields for Period 1 from the frozen
    // clock, addLap) and starts Period 2 (Req 4.7) with a reset running clock
    // and GPS on, no start() (the timer is already running).
    (:test)
    function matchControllerEndHalfToHalftimeThenNextPeriod(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        var ok = r.toHalftime(46 * 60000);
        ok = FlowCheck.check(logger, ok, "not Halftime") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(3), ["setLapFields"] as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.rec.lapPeriod == 1 && r.rec.lapStoppageSec == 60, "lap fields not 1/60") && ok;
        ok = FlowCheck.check(logger, r.rec.closedLaps.size() == 0, "lap closed at End Half") && ok;
        ok = FlowCheck.check(logger, r.rec.started && !r.gps.enabled, "recorder stopped or GPS on") && ok;
        ok = FlowCheck.check(logger, r.gps.recCallsAtDisable == 4, "GPS off not after lap fields") && ok;
        r.time.advance(300000);
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 46 * 60000, "clock moved in Halftime") && ok;
        ok = FlowCheck.check(logger, r.ctl.halftimeMs() == 300000, "halftimeMs " + r.ctl.halftimeMs()) && ok;
        ok = FlowCheck.check(logger, r.ctl.periodPlayingMs() == 46 * 60000, "period 1 playing time") && ok;
        var ps = r.ctl.periodStats();
        ok = FlowCheck.check(logger, ps.size() == 1 && ps[0].period == 1 && ps[0].stoppageMs == 60000,
            "period 1 record wrong") && ok;
        r.ctl.onEndHalfConfirmed();   // not allowed in Halftime
        ok = FlowCheck.check(logger, r.rec.calls.size() == 4 && r.ctl.getState() == MatchState.HALFTIME,
            "End Half acted in Halftime") && ok;

        r.ctl.onButton();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.getPeriod() == 2,
            "not Playing Period 2") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(4), ["setLapFields", "addLap"] as Array<String>) && ok;
        var laps = r.rec.closedLaps;
        ok = FlowCheck.check(logger, laps.size() == 1 && laps[0][0] == 1 && laps[0][1] == 60,
            "kickoff closed laps " + laps) && ok;
        ok = FlowCheck.check(logger, r.gps.enabled && r.rec.started && r.ctl.clockMs() == 0,
            "kickoff resets wrong") && ok;
        ok = FlowCheck.check(logger, r.ctl.halftimeMs() == 0, "halftimeMs outside Halftime") && ok;
        r.time.advance(10000);
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 10000 && r.ctl.periodPlayingMs() == 10000,
            "Period 2 clock/playing time") && ok;
        ok = FlowCheck.check(logger, r.ctl.periodStats().size() == 2, "periodStats not 2") && ok;
        ok = FlowCheck.check(logger, r.ctl.totalPlayingMs() == 46 * 60000 + 10000, "totalPlayingMs") && ok;
        return ok;
    }

    // End Half from Paused (not last): no pause stop() and no End half stop()
    // (the Session timer runs from kickoff to Summary), and no addLap (the lap
    // is closed at the next kickoff).
    (:test)
    function matchControllerEndHalfFromPaused(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.onButton();
        r.time.advance(60000);
        r.ctl.onButton();             // Paused
        r.time.advance(30000);
        r.ctl.onEndHalfConfirmed();
        var ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.HALFTIME, "not Halftime");
        ok = FlowCheck.same(logger, r.callsFrom(3), ["setLapFields"] as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 90000 && r.ctl.periodPlayingMs() == 60000,
            "clock/playing time wrong") && ok;
        ok = FlowCheck.check(logger, !r.gps.enabled, "GPS on in Halftime") && ok;
        return ok;
    }

    // End Half in the last Period (Req 4.8, 2.13): clock stop, lap fields while
    // the Session timer runs, then stop() at Summary entry, no addLap ->
    // Summary(FINISHED); lock cleared; GPS stays on until Save/Discard.
    (:test)
    function matchControllerEndHalfLastToSummary(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        var ok = FlowCheck.check(logger, r.ctl.applyNumPeriods(1), "numPeriods 1 rejected in PreMatch");
        r.ctl.onButton();
        r.time.advance(47 * 60000);
        r.ctl.setLocked(true);
        r.ctl.onEndHalfConfirmed();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY
            && r.ctl.endReason() == MatchState.FINISHED, "not Summary(FINISHED)") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(3), ["setLapFields", "stop"] as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.rec.lapPeriod == 1 && r.rec.lapStoppageSec == 120, "lap fields") && ok;
        ok = FlowCheck.check(logger, !r.ctl.isLocked(), "lock not cleared on Summary") && ok;
        ok = FlowCheck.check(logger, r.gps.enabled, "GPS off in Summary") && ok;
        r.time.advance(60000);
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 47 * 60000, "clock moved after last End Half") && ok;
        r.ctl.setLocked(true);
        ok = FlowCheck.check(logger, !r.ctl.isLocked(), "lock accepted in Summary") && ok;
        return ok;
    }

    // Resume after the last End Half (Req 6.8): clock continues from its frozen
    // value, same Period, start(), no new lap, stats continue the same record.
    // Save afterwards closes exactly one lap.
    (:test)
    function matchControllerResumeFromFinished(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.applyNumPeriods(1);
        r.ctl.onButton();
        r.time.advance(45 * 60000);
        var ok = r.finishToSaveMenu();
        r.time.advance(120000);
        var n = r.rec.calls.size();
        r.ctl.onResumeChosen();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.endReason() == null
            && r.ctl.getPeriod() == 1, "not Playing Period 1") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(n), ["start"] as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 45 * 60000, "clock not continued from frozen value") && ok;
        r.time.advance(30000);
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 45 * 60000 + 30000, "clock not running") && ok;
        var ps = r.ctl.periodStats();
        ok = FlowCheck.check(logger, ps.size() == 1 && ps[0].playingMs == 45 * 60000 + 30000,
            "reopened record wrong") && ok;
        ok = FlowCheck.check(logger, r.ctl.totalPlayingMs() == 45 * 60000 + 30000, "total counts record twice") && ok;
        ok = r.finishToSaveMenu() && ok;
        ok = FlowCheck.check(logger, r.ctl.onSaveChosen(), "save failed") && ok;
        ok = FlowCheck.check(logger, r.rec.count("addLap") == 0 && r.rec.closedLaps.size() == 1,
            "laps: " + r.rec.closedLaps) && ok;
        return ok;
    }

    // Resume after Stop (Req 6.7): start(), the clock kept running throughout.
    (:test)
    function matchControllerResumeFromStopped(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.onButton();
        r.time.advance(60000);
        var ok = r.stopToSaveMenu();
        r.time.advance(40000);
        var n = r.rec.calls.size();
        r.ctl.onResumeChosen();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.endReason() == null,
            "not Playing") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(n), ["start"] as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.ctl.clockMs() == 100000 && r.ctl.periodPlayingMs() == 60000,
            "clock or playing time wrong") && ok;
        ok = FlowCheck.check(logger, r.rec.started && r.gps.enabled, "recorder/GPS") && ok;
        return ok;
    }

    // Save after a full 2-Period match (Req 6.5, 5.1, 9.3): final lap and session
    // fields, save(), GPS off, PreMatch with everything reset.
    (:test)
    function matchControllerSaveSuccess(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        var ok = r.toHalftime(46 * 60000);
        r.ctl.onButton();
        r.time.advance(48 * 60000);
        ok = r.finishToSaveMenu() && ok;
        ok = FlowCheck.check(logger, r.ctl.totalPlayingMs() == 94 * 60000, "total " + r.ctl.totalPlayingMs()) && ok;
        var n = r.rec.calls.size();
        var changes = r.stateChanges;
        ok = FlowCheck.check(logger, r.ctl.onSaveChosen(), "save returned false") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(n), ["setLapFields", "setSessionFields", "save"] as Array<String>) && ok;
        var laps = r.rec.closedLaps;
        ok = FlowCheck.check(logger, laps.size() == 2 && laps[0][0] == 1 && laps[0][1] == 60
            && laps[1][0] == 2 && laps[1][1] == 180, "laps " + laps) && ok;
        ok = FlowCheck.check(logger, !r.gps.enabled && r.gps.recCallsAtDisable == r.rec.calls.size(),
            "GPS not off after save") && ok;
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PRE_MATCH && r.stateChanges == changes + 1,
            "not PreMatch") && ok;
        ok = FlowCheck.check(logger, r.ctl.getPeriod() == 0 && r.ctl.clockMs() == 0 && r.ctl.endReason() == null
            && r.ctl.totalPlayingMs() == null && r.ctl.periodStats().size() == 0, "match not reset") && ok;
        // A second match starts clean.
        r.ctl.onButton();
        ok = FlowCheck.check(logger, r.ctl.getPeriod() == 1 && r.ctl.periodStats().size() == 1,
            "second match not clean") && ok;
        return ok;
    }

    // Save failure: false, stays in SAVE_MENU, GPS on; a retry succeeds.
    (:test)
    function matchControllerSaveFailure(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.onButton();
        r.time.advance(60000);
        var ok = r.stopToSaveMenu();
        r.rec.failSave = true;
        ok = FlowCheck.check(logger, !r.ctl.onSaveChosen(), "save failure returned true") && ok;
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU
            && r.ctl.endReason() == MatchState.STOPPED, "left SAVE_MENU") && ok;
        ok = FlowCheck.check(logger, r.gps.enabled && r.gps.disableCalls == 0, "GPS turned off") && ok;
        r.rec.failSave = false;
        ok = FlowCheck.check(logger, r.ctl.onSaveChosen() && r.ctl.getState() == MatchState.PRE_MATCH,
            "retry failed") && ok;
        ok = FlowCheck.check(logger, r.rec.saved && r.rec.closedLaps.size() == 1, "not saved once") && ok;
        return ok;
    }

    // Discard (Req 6.6): success -> PreMatch, GPS off, no save; failure stays.
    (:test)
    function matchControllerDiscard(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.onButton();
        r.time.advance(60000);
        var ok = r.stopToSaveMenu();
        r.rec.failDiscard = true;
        ok = FlowCheck.check(logger, !r.ctl.onDiscardConfirmed(), "discard failure returned true") && ok;
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU && r.gps.enabled,
            "left SAVE_MENU or GPS off on failure") && ok;
        r.rec.failDiscard = false;
        ok = FlowCheck.check(logger, r.ctl.onDiscardConfirmed(), "discard returned false") && ok;
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PRE_MATCH && !r.gps.enabled
            && r.rec.discarded && r.rec.count("save") == 0, "discard success wrong") && ok;
        ok = FlowCheck.check(logger, !r.ctl.onDiscardConfirmed() && !r.ctl.onSaveChosen(),
            "save/discard allowed in PreMatch") && ok;
        return ok;
    }

    // End-of-half alert (Req 4.2, 8.5): once per crossing, also while paused;
    // raising Half Length above the clock re-arms it; lowering below does not.
    (:test)
    function matchControllerTickAlert(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.applyHalfLength(1);
        r.ctl.onButton();
        r.time.advance(59000);
        r.ctl.tick();
        var ok = FlowCheck.check(logger, r.alr.endOfHalfCount == 0, "alert before Half Length");
        r.ctl.onButton();             // Paused: the alert still fires
        r.time.advance(1000);
        r.ctl.tick();
        ok = FlowCheck.check(logger, r.alr.endOfHalfCount == 1, "alert not fired at 60 s while paused") && ok;
        r.time.advance(10000);
        r.ctl.tick();
        r.ctl.tick();
        ok = FlowCheck.check(logger, r.alr.endOfHalfCount == 1, "alert fired twice") && ok;
        var n = r.rec.calls.size();
        ok = FlowCheck.check(logger, r.ctl.applyHalfLength(2), "half length 2 rejected") && ok;
        ok = FlowCheck.same(logger, r.callsFrom(n), ["setSessionFields"] as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.rec.halfLen == 2, "session half_length not pushed") && ok;
        r.time.advance(49000);        // 119 s
        r.ctl.tick();
        ok = FlowCheck.check(logger, r.alr.endOfHalfCount == 1, "re-armed alert fired early") && ok;
        r.time.advance(1000);         // 120 s
        r.ctl.tick();
        ok = FlowCheck.check(logger, r.alr.endOfHalfCount == 2, "re-armed alert did not fire") && ok;
        r.ctl.applyHalfLength(1);     // below the clock: no re-arm
        r.ctl.tick();
        ok = FlowCheck.check(logger, r.alr.endOfHalfCount == 2, "alert re-armed below the clock") && ok;
        ok = FlowCheck.check(logger, !r.ctl.applyHalfLength(61) && r.settings.halfLength() == 1,
            "invalid half length accepted") && ok;
        return ok;
    }

    // tick samples stats only while the Session timer runs (Req 2.3, 5.2) and
    // keeps the snapshot and update callback live.
    (:test)
    function matchControllerTickSamplesOnlyWhilePlaying(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.onButton();
        r.time.advance(10000);
        r.met.hr = 150;
        r.ctl.tick();
        r.ctl.onButton();             // Paused
        r.met.hr = 200;
        r.time.advance(10000);
        r.ctl.tick();
        var ok = FlowCheck.check(logger, r.ctl.snapshot().hr == 200, "snapshot not from last tick");
        r.ctl.onButton();             // Playing
        r.met.hr = 100;
        r.time.advance(10000);
        var updates = r.updates;
        r.ctl.tick();
        ok = FlowCheck.check(logger, r.updates == updates + 1, "tick did not call update") && ok;
        var ps = r.ctl.periodStats();
        ok = FlowCheck.check(logger, ps.size() == 1 && ps[0].avgHr == 125 && ps[0].maxHr == 150,
            "paused sample counted: avg " + ps[0].avgHr + " max " + ps[0].maxHr) && ok;
        ok = FlowCheck.check(logger, ps[0].playingMs == 20000 && ps[0].durationMs == 30000, "times wrong") && ok;
        return ok;
    }

    // minNumPeriods per state and applyNumPeriods (Req 8.5, design Assumption 8).
    (:test)
    function matchControllerMinNumPeriods(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        var ok = FlowCheck.check(logger, r.ctl.minNumPeriods() == 1, "PreMatch min not 1");
        r.ctl.onButton();
        ok = FlowCheck.check(logger, r.ctl.minNumPeriods() == 1, "Playing P1 min not 1") && ok;
        r.ctl.onButton();
        ok = FlowCheck.check(logger, r.ctl.minNumPeriods() == 1, "Paused P1 min not 1") && ok;
        r.time.advance(60000);
        r.ctl.onEndHalfConfirmed();
        ok = FlowCheck.check(logger, r.ctl.minNumPeriods() == 2, "Halftime min not 2") && ok;
        ok = FlowCheck.check(logger, !r.ctl.applyNumPeriods(1) && r.settings.numPeriods() == 2,
            "numPeriods 1 accepted in Halftime") && ok;
        r.ctl.onButton();
        ok = FlowCheck.check(logger, r.ctl.minNumPeriods() == 2, "Playing P2 min not 2") && ok;
        ok = FlowCheck.check(logger, !r.ctl.applyNumPeriods(1) && r.settings.numPeriods() == 2,
            "numPeriods below Period accepted") && ok;
        ok = FlowCheck.check(logger, r.ctl.applyNumPeriods(3) && r.rec.numPeriods == 3,
            "numPeriods 3 not applied/pushed") && ok;
        // Period 2 is no longer last: End Half goes to Halftime.
        r.ctl.onEndHalfConfirmed();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.HALFTIME && r.ctl.minNumPeriods() == 3,
            "not Halftime after P2 of 3") && ok;
        r.ctl.onButton();
        r.ctl.onEndHalfConfirmed();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY && r.ctl.minNumPeriods() == 3,
            "Summary min not 3") && ok;
        return ok;
    }

    // App stopped mid-match (design: Error Handling): fields, stop, save, GPS off.
    // In PreMatch only GPS is turned off.
    (:test)
    function matchControllerAppExitSaves(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.onAppExit();
        var ok = FlowCheck.check(logger, r.rec.calls.size() == 0 && r.gps.disableCalls == 1,
            "PreMatch exit touched recorder");
        r.ctl.onButton();
        r.time.advance(50 * 60000);
        var n = r.rec.calls.size();
        r.ctl.onAppExit();
        ok = FlowCheck.same(logger, r.callsFrom(n), ["setLapFields", "setSessionFields", "stop", "save"]
            as Array<String>) && ok;
        ok = FlowCheck.check(logger, r.rec.saved && r.rec.lapPeriod == 1 && r.rec.lapStoppageSec == 300,
            "not saved with final lap fields") && ok;
        ok = FlowCheck.check(logger, !r.gps.enabled && r.gps.recCallsAtDisable == r.rec.calls.size(),
            "GPS not off after save") && ok;
        return ok;
    }

    // Lock (Req 7.4): valid in Playing/Paused/Halftime, ignored in PreMatch and
    // Summary; the button still works while locked; cleared on Summary/PreMatch.
    (:test)
    function matchControllerLockStates(logger as Test.Logger) as Boolean {
        var r = new FlowRig();
        r.ctl.setLocked(true);
        var ok = FlowCheck.check(logger, !r.ctl.isLocked(), "locked in PreMatch");
        r.ctl.onButton();
        r.ctl.setLocked(true);
        ok = FlowCheck.check(logger, r.ctl.isLocked(), "lock refused in Playing") && ok;
        r.time.advance(60000);
        r.ctl.onEndHalfConfirmed();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.HALFTIME && r.ctl.isLocked(),
            "lock lost in Halftime") && ok;
        r.ctl.onButton();             // next Period while locked
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.isLocked(),
            "button blocked by lock in Halftime") && ok;
        r.ctl.onButton();             // pause while locked
        r.ctl.onStopTapped();         // tap ignored while locked
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PAUSED, "Stop tap acted while locked") && ok;
        r.ctl.setLocked(false);
        ok = FlowCheck.check(logger, !r.ctl.isLocked(), "unlock failed") && ok;
        r.ctl.setLocked(true);
        r.ctl.onEndHalfConfirmed();   // last Period -> Summary clears the lock
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY && !r.ctl.isLocked(),
            "lock not cleared on Summary") && ok;
        r.ctl.onSummaryDone();
        r.ctl.onResumeChosen();       // FINISHED -> Playing, lock it, then exit to PreMatch
        r.ctl.setLocked(true);
        r.ctl.onAppExit();
        ok = FlowCheck.check(logger, r.ctl.getState() == MatchState.PRE_MATCH && !r.ctl.isLocked(),
            "lock not cleared on PreMatch") && ok;
        return ok;
    }
}
