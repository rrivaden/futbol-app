import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerLifecycleTests {
    // Example tests for MatchController lifecycle intents (task 7.1): start,
    // create failure, pause/resume by button and tap, Stop -> Summary(STOPPED),
    // leaving Summary, and disallowed intents being no-ops. The Halftime -> Playing
    // transition is tested in MatchControllerFlowTest.mc (it needs End Half).

    // Controller wired to fakes, plus callback counters.
    (:test)
    class LifecycleRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var store as MemoryStore;
        var settings as SettingsModel;
        var ctl as MatchController;
        var updates as Number = 0;
        var stateChanges as Number = 0;

        function initialize(scoreOn as Boolean) {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            store = new MemoryStore();
            settings = new SettingsModel(store);
            settings.load();
            settings.setScoreEnabled(scoreOn);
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

        // Starts the match and checks it reached Playing.
        function kickoff() as Boolean {
            ctl.onButton();
            return ctl.getState() == MatchState.PLAYING;
        }
    }

    (:test)
    module LifecycleCheck {
        // True if the recorder call log equals `expected`; logs both otherwise.
        function calls(logger as Test.Logger, rec as FakeRecorder, expected as Array<String>) as Boolean {
            var got = rec.calls;
            var same = got.size() == expected.size();
            for (var i = 0; same && i < got.size(); i++) {
                same = got[i].equals(expected[i]);
            }
            if (!same) {
                logger.error("recorder calls " + got + ", expected " + expected);
            }
            return same;
        }

        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
    }

    // PreMatch -> Playing (Req 1.2, 9.1): create with score fields, session fields,
    // start, Period 1, clock from 0 and running, GPS on.
    (:test)
    function matchControllerStartFromPreMatch(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        var ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PRE_MATCH && r.ctl.getPeriod() == 0,
            "initial state not PreMatch/0");
        r.ctl.onButton();
        ok = LifecycleCheck.calls(logger, r.rec, ["create", "setSessionFields", "start"] as Array<String>) && ok;
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PLAYING, "not Playing") && ok;
        ok = LifecycleCheck.check(logger, r.ctl.getPeriod() == 1, "period not 1") && ok;
        var spec = r.rec.createdFields;
        ok = LifecycleCheck.check(logger, spec != null && spec.scoreFields, "score fields not requested") && ok;
        ok = LifecycleCheck.check(logger, r.rec.halfLen == 45 && r.rec.numPeriods == 2 && r.rec.position == 0,
            "session fields not 45/2/0") && ok;
        ok = LifecycleCheck.check(logger, r.rec.home == 0 && r.rec.away == 0, "score fields not 0-0") && ok;
        ok = LifecycleCheck.check(logger, r.rec.started && r.gps.enabled, "recorder not started or GPS off") && ok;
        ok = LifecycleCheck.check(logger, r.ctl.clockMs() == 0, "clock not 0 at kickoff") && ok;
        ok = LifecycleCheck.check(logger, r.ctl.endReason() == null && !r.ctl.startFailed(), "stale flags") && ok;
        ok = LifecycleCheck.check(logger, r.stateChanges == 1 && r.updates >= 1, "callbacks not fired") && ok;
        r.time.advance(5000);
        ok = LifecycleCheck.check(logger, r.ctl.clockMs() == 5000, "clock not running") && ok;
        return ok;
    }

    // Score tracking off at start: no score fields, null scores in the session fields.
    (:test)
    function matchControllerStartWithoutScore(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(false);
        var ok = r.kickoff();
        var spec = r.rec.createdFields;
        ok = LifecycleCheck.check(logger, spec != null && !spec.scoreFields, "score fields requested") && ok;
        ok = LifecycleCheck.check(logger, r.rec.home == null && r.rec.away == null, "scores not null") && ok;
        return ok;
    }

    // create() failure: only "create" is called, state stays PreMatch, GPS
    // untouched, startFailed() reports "Can't start". A retry then succeeds.
    (:test)
    function matchControllerCreateFailureStaysInPreMatch(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        r.rec.failCreate = true;
        r.ctl.onButton();
        var ok = LifecycleCheck.calls(logger, r.rec, ["create"] as Array<String>);
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PRE_MATCH && r.ctl.getPeriod() == 0,
            "left PreMatch after create failure") && ok;
        ok = LifecycleCheck.check(logger, r.ctl.startFailed(), "startFailed not set") && ok;
        ok = LifecycleCheck.check(logger, r.gps.enableCalls == 0 && r.gps.disableCalls == 0, "GPS touched") && ok;
        ok = LifecycleCheck.check(logger, r.stateChanges == 0 && r.updates == 1, "callbacks wrong on failure") && ok;
        r.rec.failCreate = false;
        r.ctl.onButton();
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && !r.ctl.startFailed(),
            "retry did not start") && ok;
        return ok;
    }

    // Playing <-> Paused by button, repeated (Req 2.1, 2.6, 2.8, 9.2, 2.13,
    // 2.14): no recorder call after kickoff (the Session timer runs from
    // kickoff to Summary), one Sideline cue per switch, Match Clock and
    // Session timer both keep running.
    (:test)
    function matchControllerPauseResumeByButton(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        var ok = r.kickoff();
        for (var i = 0; i < 3; i++) {
            r.time.advance(10000);
            r.ctl.onButton();
            ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PAUSED && r.rec.started,
                "not Paused/started at " + i) && ok;
            var before = r.rec.timerMs();
            r.time.advance(20000);
            ok = LifecycleCheck.check(logger, r.rec.timerMs() == before + 20000,
                "timer did not run while paused") && ok;
            r.ctl.onButton();
            ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.rec.started,
                "not Playing/started at " + i) && ok;
        }
        ok = LifecycleCheck.calls(logger, r.rec, ["create", "setSessionFields", "start"] as Array<String>) && ok;
        ok = LifecycleCheck.check(logger, r.ctl.clockMs() == 90000, "clock " + r.ctl.clockMs() + " != 90000") && ok;
        ok = LifecycleCheck.check(logger, r.rec.timerMs() == 90000, "timer " + r.rec.timerMs() + " != 90000") && ok;
        ok = LifecycleCheck.check(logger, r.alr.sidelineOnCount == 3 && r.alr.sidelineOffCount == 3,
            "sideline cues on/off " + r.alr.sidelineOnCount + "/" + r.alr.sidelineOffCount + " != 3/3") && ok;
        ok = LifecycleCheck.check(logger, r.ctl.getPeriod() == 1 && r.gps.enabled, "period/GPS changed") && ok;
        return ok;
    }

    // Paused -> Playing by tap; the tap is a no-op outside Paused. No recorder
    // call after kickoff; one Sideline cue each way.
    (:test)
    function matchControllerResumeTap(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        var ok = r.kickoff();
        r.ctl.onResumeTapped();   // Playing: not allowed
        ok = LifecycleCheck.calls(logger, r.rec, ["create", "setSessionFields", "start"] as Array<String>) && ok;
        ok = LifecycleCheck.check(logger, r.alr.sidelineOffCount == 0, "sideline cue on a rejected tap") && ok;
        r.ctl.onButton();
        ok = LifecycleCheck.check(logger, r.rec.started, "timer stopped in Paused") && ok;
        r.ctl.onResumeTapped();
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PLAYING && r.rec.started,
            "tap did not resume") && ok;
        ok = LifecycleCheck.calls(logger, r.rec, ["create", "setSessionFields", "start"] as Array<String>) && ok;
        ok = LifecycleCheck.check(logger, r.alr.sidelineOnCount == 1 && r.alr.sidelineOffCount == 1,
            "sideline cues on/off " + r.alr.sidelineOnCount + "/" + r.alr.sidelineOffCount + " != 1/1") && ok;
        return ok;
    }

    // Paused -> Summary(STOPPED) by tap (Req 2.7, 6.1): one stop() at Summary
    // entry, clock keeps running; then button -> SaveMenu (Req 6.4).
    (:test)
    function matchControllerStopTapThenButton(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        var ok = r.kickoff();
        r.ctl.onStopTapped();     // Playing: not allowed
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PLAYING, "Stop tap acted in Playing") && ok;
        r.time.advance(60000);
        r.ctl.onButton();
        r.ctl.onStopTapped();
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY, "not Summary") && ok;
        ok = LifecycleCheck.check(logger, r.ctl.endReason() == MatchState.STOPPED, "endReason not STOPPED") && ok;
        ok = LifecycleCheck.check(logger, !r.ctl.isLocked(), "lock not cleared in Summary") && ok;
        ok = LifecycleCheck.calls(logger, r.rec, ["create", "setSessionFields", "start", "stop"] as Array<String>) && ok;
        r.time.advance(15000);
        ok = LifecycleCheck.check(logger, r.ctl.clockMs() == 75000, "clock stopped in Summary(STOPPED)") && ok;
        r.ctl.onButton();
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU, "button did not leave Summary") && ok;
        ok = LifecycleCheck.check(logger, r.rec.count("discard") == 0 && r.rec.count("save") == 0,
            "save/discard called") && ok;
        return ok;
    }

    // Summary -> SaveMenu by back (onSummaryDone); in SaveMenu the button and
    // onSummaryDone are no-ops.
    (:test)
    function matchControllerSummaryDone(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        var ok = r.kickoff();
        r.ctl.onButton();
        r.ctl.onStopTapped();
        r.ctl.onSummaryDone();
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU, "not SaveMenu") && ok;
        var changes = r.stateChanges;
        var n = r.rec.calls.size();
        r.ctl.onButton();
        r.ctl.onSummaryDone();
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU && r.stateChanges == changes
            && r.rec.calls.size() == n, "SaveMenu intents not no-ops") && ok;
        return ok;
    }

    // Disallowed intents in PreMatch change nothing and fire no callbacks.
    (:test)
    function matchControllerDisallowedIntentsAreNoOps(logger as Test.Logger) as Boolean {
        var r = new LifecycleRig(true);
        r.ctl.onResumeTapped();
        r.ctl.onStopTapped();
        r.ctl.onSummaryDone();
        var ok = LifecycleCheck.calls(logger, r.rec, [] as Array<String>);
        ok = LifecycleCheck.check(logger, r.ctl.getState() == MatchState.PRE_MATCH && r.ctl.getPeriod() == 0,
            "state changed") && ok;
        ok = LifecycleCheck.check(logger, r.updates == 0 && r.stateChanges == 0 && r.gps.enableCalls == 0,
            "callbacks or GPS fired") && ok;
        return ok;
    }
}
