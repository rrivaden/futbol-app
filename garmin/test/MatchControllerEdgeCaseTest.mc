import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerEdgeCaseTests {
    // Example tests for MatchController edge cases (task 7.16; Req 1.6, 6.5, 6.6,
    // 12.4; design: Error Handling). Some cases overlap the 7.1-7.3 example tests
    // (Lifecycle, Flow, Score); these add the remaining edge paths: retries after
    // failures, exit in every in-match state, and a table-driven check that every
    // intent MatchState.allows rejects is a no-op.
    // The long state-machine property tests (P1-P4) are already split across seed
    // ranges, so nothing here loops over seeds.

    // Controller wired to fakes, score tracking on, plus callback counters.
    (:test)
    class EdgeRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        var updates as Number = 0;
        var stateChanges as Number = 0;

        function initialize() {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            settings.setScoreEnabled(true);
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

        // Drives the controller to setup `k` (see EdgeCheck.SETUP_STATES):
        // 0 PreMatch, 1 Playing, 2 Paused, 3 Halftime, 4 Summary(STOPPED),
        // 5 SaveMenu(STOPPED), 6 Summary(FINISHED), 7 SaveMenu(FINISHED).
        function toSetup(k as Number) as Void {
            if (k == 0) {
                return;
            }
            if (k >= 6) {
                ctl.applyNumPeriods(1);
            }
            ctl.onButton();
            time.advance(60000);
            if (k == 2 || k == 4 || k == 5) {
                ctl.onButton();
            }
            if (k == 3 || k >= 6) {
                ctl.onEndHalfConfirmed();
            }
            if (k == 4 || k == 5) {
                ctl.onStopTapped();
            }
            if (k == 5 || k == 7) {
                ctl.onSummaryDone();
            }
        }

        // Calls the controller method behind intent i (return values ignored).
        function apply(i as MatchState.Intent) as Void {
            switch (i) {
                case MatchState.BUTTON:
                    ctl.onButton();
                    break;
                case MatchState.RESUME_TAP:
                    ctl.onResumeTapped();
                    break;
                case MatchState.STOP_TAP:
                    ctl.onStopTapped();
                    break;
                case MatchState.END_HALF:
                    ctl.onEndHalfConfirmed();
                    break;
                case MatchState.SUMMARY_DONE:
                    ctl.onSummaryDone();
                    break;
                case MatchState.SAVE:
                    ctl.onSaveChosen();
                    break;
                case MatchState.DISCARD:
                    ctl.onDiscardConfirmed();
                    break;
                case MatchState.RESUME:
                    ctl.onResumeChosen();
                    break;
                case MatchState.GOAL:
                    ctl.onGoal(true);
                    break;
                case MatchState.UNDO:
                    ctl.onUndoGoal();
                    break;
                case MatchState.END_MATCH:
                    ctl.onEndMatchConfirmed();
                    break;
            }
        }

        // Kickoff, a home goal, play, Stop -> SaveMenu(STOPPED).
        function toSaveMenuStopped() as Boolean {
            ctl.onButton();
            ctl.onGoal(true);
            time.advance(60000);
            ctl.onButton();
            ctl.onStopTapped();
            ctl.onSummaryDone();
            return ctl.getState() == MatchState.SAVE_MENU && ctl.endReason() == MatchState.STOPPED;
        }

        function callsFrom(from as Number) as Array<String> {
            return rec.calls.slice(from, null);
        }
    }

    // Everything an intent could change, for "no-op" comparisons.
    (:test)
    class EdgeSnap {
        var state as MatchState.Id;
        var period as Number;
        var clockMs as Number;
        var endReason as MatchState.EndReason?;
        var locked as Boolean;
        var home as Number?;
        var recCalls as Number;
        var gpsCalls as Number;
        var alerts as Number;
        var updates as Number;
        var stateChanges as Number;

        function initialize(r as EdgeRig) {
            state = r.ctl.getState();
            period = r.ctl.getPeriod();
            clockMs = r.ctl.clockMs();
            endReason = r.ctl.endReason();
            locked = r.ctl.isLocked();
            home = r.ctl.homeScore();
            recCalls = r.rec.calls.size();
            gpsCalls = r.gps.enableCalls + r.gps.disableCalls;
            alerts = r.alr.endOfHalfCount + r.alr.goalTickCount;
            updates = r.updates;
            stateChanges = r.stateChanges;
        }

        function same(o as EdgeSnap) as Boolean {
            return state == o.state && period == o.period && clockMs == o.clockMs
                && endReason == o.endReason && locked == o.locked && home == o.home
                && recCalls == o.recCalls && gpsCalls == o.gpsCalls && alerts == o.alerts
                && updates == o.updates && stateChanges == o.stateChanges;
        }
    }

    (:test)
    module EdgeCheck {
        const SETUP_STATES = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
            MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU, MatchState.SUMMARY,
            MatchState.SAVE_MENU] as Array<MatchState.Id>;

        const ALL_INTENTS = [MatchState.BUTTON, MatchState.RESUME_TAP, MatchState.STOP_TAP,
            MatchState.END_HALF, MatchState.SUMMARY_DONE, MatchState.SAVE, MatchState.DISCARD,
            MatchState.RESUME, MatchState.GOAL, MatchState.UNDO, MatchState.END_MATCH] as Array<MatchState.Intent>;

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

        // True if the controller is back in a clean PreMatch with GPS off.
        function cleanPreMatch(r as EdgeRig) as Boolean {
            return r.ctl.getState() == MatchState.PRE_MATCH && r.ctl.getPeriod() == 0
                && r.ctl.clockMs() == 0 && r.ctl.endReason() == null && !r.ctl.isLocked()
                && r.ctl.totalPlayingMs() == null && r.ctl.periodStats().size() == 0
                && r.ctl.score() == null && !r.gps.enabled;
        }
    }

    // Create failure stays in PreMatch (Req 1.6; design: Error Handling "Can't
    // start"): only create() is called (no session fields, no start), GPS is not
    // touched, no Match exists; a second failure behaves the same; the retry with
    // failCreate cleared starts Period 1 cleanly with the clock from 0.
    (:test)
    function matchControllerEdgeCreateFailureThenRetry(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.rec.failCreate = true;
        r.ctl.onButton();
        r.time.advance(30000);
        r.ctl.onButton();
        var ok = EdgeCheck.same(logger, r.rec.calls, ["create", "create"] as Array<String>);
        ok = EdgeCheck.check(logger, r.ctl.startFailed() && EdgeCheck.cleanPreMatch(r), "not clean PreMatch") && ok;
        ok = EdgeCheck.check(logger, r.gps.enableCalls == 0 && r.gps.disableCalls == 0, "GPS touched") && ok;
        ok = EdgeCheck.check(logger, r.rec.halfLen == null && r.rec.home == null, "session fields written") && ok;
        ok = EdgeCheck.check(logger, r.stateChanges == 0, "state change callback fired") && ok;

        r.rec.failCreate = false;
        r.time.advance(30000);
        r.ctl.onButton();
        ok = EdgeCheck.same(logger, r.callsFrom(2), ["create", "setSessionFields", "start"] as Array<String>) && ok;
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.getPeriod() == 1
            && !r.ctl.startFailed(), "retry not Playing Period 1") && ok;
        ok = EdgeCheck.check(logger, r.ctl.clockMs() == 0 && r.gps.enabled && r.rec.started, "retry kickoff") && ok;
        ok = EdgeCheck.check(logger, r.ctl.periodStats().size() == 1 && r.ctl.homeScore() == 0,
            "retry stats/score not fresh") && ok;
        r.time.advance(5000);
        ok = EdgeCheck.check(logger, r.ctl.clockMs() == 5000 && r.ctl.periodPlayingMs() == 5000,
            "retry clock/playing time") && ok;
        return ok;
    }

    // Save failure stays in SAVE_MENU (Req 6.5; design: Error Handling "Save
    // failed"): returns false, Match kept (period, score, endReason), GPS on, no
    // state change; then Discard succeeds and nothing is saved.
    (:test)
    function matchControllerEdgeSaveFailureThenDiscard(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        var ok = r.toSaveMenuStopped();
        r.rec.failSave = true;
        var changes = r.stateChanges;
        ok = EdgeCheck.check(logger, !r.ctl.onSaveChosen(), "save failure returned true") && ok;
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU && r.stateChanges == changes
            && r.ctl.endReason() == MatchState.STOPPED && r.ctl.getPeriod() == 1 && r.ctl.homeScore() == 1,
            "match not kept after save failure") && ok;
        ok = EdgeCheck.check(logger, r.gps.enabled && r.gps.disableCalls == 0 && r.rec.isRecording(),
            "GPS off or Session gone") && ok;
        var n = r.rec.calls.size();
        ok = EdgeCheck.check(logger, r.ctl.onDiscardConfirmed(), "discard after save failure failed") && ok;
        ok = EdgeCheck.same(logger, r.callsFrom(n), ["discard"] as Array<String>) && ok;
        ok = EdgeCheck.check(logger, EdgeCheck.cleanPreMatch(r) && r.rec.discarded && !r.rec.saved
            && r.rec.closedLaps.size() == 0, "discard after save failure wrong") && ok;
        return ok;
    }

    // Discard failure (Req 6.6): stays in SAVE_MENU with GPS on; Save then succeeds
    // and closes exactly one lap.
    (:test)
    function matchControllerEdgeDiscardFailureThenSave(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        var ok = r.toSaveMenuStopped();
        r.rec.failDiscard = true;
        ok = EdgeCheck.check(logger, !r.ctl.onDiscardConfirmed(), "discard failure returned true") && ok;
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU && r.gps.enabled
            && r.rec.isRecording() && !r.rec.discarded, "left SAVE_MENU on discard failure") && ok;
        var n = r.rec.calls.size();
        ok = EdgeCheck.check(logger, r.ctl.onSaveChosen(), "save after discard failure failed") && ok;
        ok = EdgeCheck.same(logger, r.callsFrom(n), ["setLapFields", "setSessionFields", "save"] as Array<String>) && ok;
        ok = EdgeCheck.check(logger, EdgeCheck.cleanPreMatch(r) && r.rec.saved && r.rec.closedLaps.size() == 1
            && r.rec.home == 1, "save after discard failure wrong") && ok;
        return ok;
    }

    // Resume after a save failure (Req 6.5, 6.8): the failed save's lap/session
    // field writes leave no lap behind; Resume continues the FINISHED Period and a
    // later Save closes exactly one lap.
    (:test)
    function matchControllerEdgeResumeAfterSaveFailure(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.ctl.applyNumPeriods(1);
        r.ctl.onButton();
        r.time.advance(45 * 60000);
        r.ctl.onEndHalfConfirmed();
        r.ctl.onSummaryDone();
        var ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU
            && r.ctl.endReason() == MatchState.FINISHED, "not SaveMenu(FINISHED)");
        r.rec.failSave = true;
        ok = EdgeCheck.check(logger, !r.ctl.onSaveChosen(), "save failure returned true") && ok;
        r.rec.failSave = false;
        var n = r.rec.calls.size();
        r.ctl.onResumeChosen();
        ok = EdgeCheck.same(logger, r.callsFrom(n), ["start"] as Array<String>) && ok;
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.getPeriod() == 1
            && r.ctl.endReason() == null && r.ctl.clockMs() == 45 * 60000, "resume after save failure") && ok;
        r.time.advance(60000);
        r.ctl.onEndHalfConfirmed();
        r.ctl.onSummaryDone();
        ok = EdgeCheck.check(logger, r.ctl.onSaveChosen(), "final save failed") && ok;
        var laps = r.rec.closedLaps;
        ok = EdgeCheck.check(logger, laps.size() == 1 && laps[0][0] == 1 && laps[0][1] == 60, "laps " + laps) && ok;
        ok = EdgeCheck.check(logger, EdgeCheck.cleanPreMatch(r), "not clean PreMatch") && ok;
        return ok;
    }

    // "No goals" when undo is empty (Req 12.4): onUndoGoal returns false and
    // changes nothing, in Playing and Paused, before any goal and after undoing
    // the last one. Undo is not gated by the lock (only taps/swipes/back are; the
    // Match Menu is reachable only unlocked), so a locked undo still succeeds.
    (:test)
    function matchControllerEdgeUndoEmptyNoGoals(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.ctl.onButton();
        var s = new EdgeSnap(r);
        var ok = EdgeCheck.check(logger, !r.ctl.onUndoGoal() && s.same(new EdgeSnap(r)), "empty undo in Playing");
        r.ctl.onButton();
        s = new EdgeSnap(r);
        ok = EdgeCheck.check(logger, !r.ctl.onUndoGoal() && s.same(new EdgeSnap(r)), "empty undo in Paused") && ok;
        r.ctl.onButton();
        r.ctl.onGoal(false);
        r.ctl.setLocked(true);
        ok = EdgeCheck.check(logger, r.ctl.onUndoGoal() && r.ctl.awayScore() == 0, "locked undo refused") && ok;
        s = new EdgeSnap(r);
        ok = EdgeCheck.check(logger, !r.ctl.onUndoGoal() && s.same(new EdgeSnap(r)), "undo past last goal") && ok;
        ok = EdgeCheck.check(logger, r.rec.home == 0 && r.rec.away == 0, "fields not 0-0") && ok;
        return ok;
    }

    // End Half is a no-op in Halftime (Req 1.6, 4.9): unlocked and locked, no
    // recorder/GPS call, Period, clock, halftime timer and records unchanged.
    (:test)
    function matchControllerEdgeEndHalfNoOpInHalftime(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.toSetup(3);
        r.time.advance(120000);
        var s = new EdgeSnap(r);
        r.ctl.onEndHalfConfirmed();
        var ok = EdgeCheck.check(logger, s.same(new EdgeSnap(r)), "End Half acted in Halftime");
        r.ctl.setLocked(true);
        s = new EdgeSnap(r);
        r.ctl.onEndHalfConfirmed();
        r.ctl.onEndHalfConfirmed();
        ok = EdgeCheck.check(logger, s.same(new EdgeSnap(r)), "End Half acted in locked Halftime") && ok;
        ok = EdgeCheck.check(logger, r.ctl.halftimeMs() == 120000 && r.ctl.periodStats().size() == 1
            && r.rec.closedLaps.size() == 0 && r.rec.count("addLap") == 0, "halftime/records changed") && ok;
        return ok;
    }

    // onAppExit mid-match saves (design: Error Handling, onStop) from Paused,
    // Summary(STOPPED) and SaveMenu(FINISHED): final fields, stop, save, GPS off,
    // clean PreMatch. (Playing is covered in MatchControllerFlowTest.)
    (:test)
    function matchControllerEdgeAppExitSavesFromEveryMatchState(logger as Test.Logger) as Boolean {
        var ok = true;
        var setups = [2, 4, 7] as Array<Number>;
        for (var i = 0; i < setups.size(); i++) {
            var r = new EdgeRig();
            r.toSetup(setups[i]);
            var n = r.rec.calls.size();
            r.ctl.onAppExit();
            ok = EdgeCheck.same(logger, r.callsFrom(n), ["setLapFields", "setSessionFields", "stop", "save"]
                as Array<String>) && ok;
            ok = EdgeCheck.check(logger, r.rec.saved && r.rec.closedLaps.size() == 1 && r.rec.lapPeriod == 1,
                "setup " + setups[i] + ": not saved with one lap") && ok;
            ok = EdgeCheck.check(logger, EdgeCheck.cleanPreMatch(r), "setup " + setups[i] + ": not clean PreMatch") && ok;
        }
        return ok;
    }

    // onAppExit in Halftime after Period 1 of 2: End Half wrote no lap boundary,
    // so the exit save closes Period 1's lap and the FIT file has exactly one
    // lap, period 1 with its Stoppage Time (46 min - 45 min = 60 s). The
    // Session timer runs through Halftime (it stops only at Summary entry and
    // exit), so Halftime adds timer time until the exit stop().
    (:test)
    function matchControllerEdgeAppExitInHalftimeSavesOneLap(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.ctl.onButton();
        r.time.advance(46 * 60000);
        r.ctl.onEndHalfConfirmed();
        var timerAtEndHalf = r.rec.timerMs();
        r.time.advance(300000);
        var timer = r.rec.timerMs();
        var n = r.rec.calls.size();
        r.ctl.onAppExit();
        var ok = EdgeCheck.same(logger, r.callsFrom(n), ["setLapFields", "setSessionFields", "stop", "save"]
            as Array<String>);
        var laps = r.rec.closedLaps;
        ok = EdgeCheck.check(logger, laps.size() == 1 && laps[0][0] == 1 && laps[0][1] == 60, "laps " + laps) && ok;
        ok = EdgeCheck.check(logger, r.rec.count("addLap") == 0, "addLap called") && ok;
        ok = EdgeCheck.check(logger, timer == timerAtEndHalf + 300000,
            "Halftime added " + (timer - timerAtEndHalf) + " ms of timer time, expected 300000") && ok;
        r.time.advance(60000);
        ok = EdgeCheck.check(logger, r.rec.timerMs() == timer, "timer ran after the exit stop()") && ok;
        ok = EdgeCheck.check(logger, r.rec.saved && EdgeCheck.cleanPreMatch(r), "not saved/clean PreMatch") && ok;
        return ok;
    }

    // onAppExit with a save failure: logged, but the controller still resets to
    // PreMatch with GPS off (the app is going away), and a new Match can start.
    (:test)
    function matchControllerEdgeAppExitSaveFailure(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.ctl.onButton();
        r.time.advance(60000);
        r.rec.failSave = true;
        r.ctl.onAppExit();
        var ok = EdgeCheck.check(logger, !r.rec.saved && r.rec.count("save") == 1, "save not attempted once");
        ok = EdgeCheck.check(logger, EdgeCheck.cleanPreMatch(r) && r.gps.disableCalls == 1,
            "not clean PreMatch with GPS off") && ok;
        r.rec.failSave = false;
        r.ctl.onButton();
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.getPeriod() == 1,
            "new Match did not start") && ok;
        return ok;
    }

    // onAppExit twice is harmless: the second call makes no recorder call, keeps
    // PreMatch and only repeats the (idempotent) GPS off.
    (:test)
    function matchControllerEdgeAppExitTwice(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.ctl.onButton();
        r.time.advance(60000);
        r.ctl.onAppExit();
        var n = r.rec.calls.size();
        var updates = r.updates;
        r.ctl.onAppExit();
        var ok = EdgeCheck.check(logger, r.rec.calls.size() == n && r.rec.count("save") == 1, "second exit saved again");
        ok = EdgeCheck.check(logger, EdgeCheck.cleanPreMatch(r) && r.gps.disableCalls == 2 && r.updates == updates,
            "second exit changed state") && ok;
        return ok;
    }

    // Every intent MatchState.allows rejects is a no-op (Req 1.6: the only ways to
    // end a Match are Stop and the last End Half): in each of the eight setups
    // (both Summary/SaveMenu end reasons), each rejected intent leaves state,
    // period, clock, endReason, lock, score, port calls and callbacks unchanged.
    (:test)
    function matchControllerEdgeDisallowedIntentTable(logger as Test.Logger) as Boolean {
        var ok = true;
        var states = EdgeCheck.SETUP_STATES;
        var intents = EdgeCheck.ALL_INTENTS;
        for (var k = 0; k < states.size(); k++) {
            var r = new EdgeRig();
            r.toSetup(k);
            ok = EdgeCheck.check(logger, r.ctl.getState() == states[k], "setup " + k + " not reached") && ok;
            var s = new EdgeSnap(r);
            var rejected = 0;
            for (var j = 0; j < intents.size(); j++) {
                if (MatchState.allows(states[k], intents[j])) {
                    continue;
                }
                rejected++;
                r.apply(intents[j]);
                ok = EdgeCheck.check(logger, s.same(new EdgeSnap(r)),
                    "setup " + k + ": intent " + intents[j] + " acted") && ok;
            }
            ok = EdgeCheck.check(logger, rejected > 0, "setup " + k + ": nothing rejected") && ok;
        }
        return ok;
    }

    // Paused taps while locked (Req 2.9, 7.4): Resume and Stop taps are ignored,
    // the button still resumes (lock kept) with no recorder call (the Session
    // timer runs from kickoff to Summary); after unlocking the taps work again.
    (:test)
    function matchControllerEdgePausedTapsWhileLocked(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.toSetup(2);
        r.ctl.setLocked(true);
        var s = new EdgeSnap(r);
        r.ctl.onResumeTapped();
        r.ctl.onStopTapped();
        var ok = EdgeCheck.check(logger, s.same(new EdgeSnap(r)), "tap acted while locked");
        var n = r.rec.calls.size();
        r.ctl.onButton();
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.ctl.isLocked(),
            "button blocked by lock") && ok;
        ok = EdgeCheck.same(logger, r.callsFrom(n), [] as Array<String>) && ok;
        r.ctl.onButton();
        r.ctl.setLocked(false);
        r.ctl.onResumeTapped();
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.PLAYING, "Resume tap failed unlocked") && ok;
        r.ctl.onButton();
        r.ctl.onStopTapped();
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY
            && r.ctl.endReason() == MatchState.STOPPED, "Stop tap failed unlocked") && ok;
        return ok;
    }

    // End Half from Paused while locked. End Half is a Match Menu action, and the
    // design makes the Match Menu reachable only unlocked (hold while locked
    // unlocks), so the UI never sends it locked. The controller does not gate it
    // by the lock: not last -> Halftime with the lock kept (valid in Halftime);
    // last -> Summary(FINISHED) with the lock cleared.
    (:test)
    function matchControllerEdgeEndHalfFromPausedWhileLocked(logger as Test.Logger) as Boolean {
        var r = new EdgeRig();
        r.toSetup(2);
        r.ctl.setLocked(true);
        var n = r.rec.calls.size();
        r.ctl.onEndHalfConfirmed();
        var ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.HALFTIME && r.ctl.isLocked(),
            "not locked Halftime");
        ok = EdgeCheck.same(logger, r.callsFrom(n), ["setLapFields"] as Array<String>) && ok;
        ok = EdgeCheck.check(logger, !r.gps.enabled, "GPS on in Halftime") && ok;
        r.ctl.onButton();             // Period 2 (last), still locked
        r.ctl.onButton();             // Paused
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.PAUSED && r.ctl.isLocked(),
            "not locked Paused in Period 2") && ok;
        r.ctl.onEndHalfConfirmed();
        ok = EdgeCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY
            && r.ctl.endReason() == MatchState.FINISHED && !r.ctl.isLocked(), "not unlocked Summary(FINISHED)") && ok;
        return ok;
    }
}
