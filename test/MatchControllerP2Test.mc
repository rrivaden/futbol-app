// Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
//
// (Formerly futbol-activity-tracker Property 2, "Recorder timer mirrors
// state"; rewritten for the new Session timer rule, design section 1.)
// For any sequence, the fake recorder is started exactly when a Session
// exists and the state is not Summary or SaveMenu: start() once at kickoff
// and at each Resume from the SaveMenu (STOPPED, FINISHED, ENDED_AT_HALFTIME),
// stop() once at each Summary entry (Stop tap, last End Half, End Match in
// Halftime) and in onAppExit(), and no start() or stop() anywhere else (no
// call at Sideline switches, End Half into Halftime or the next kickoff). No
// discard() call is made unless Discard was confirmed. GPS calls are as
// before (not asserted here).
// Validates: Requirements 2.13, 2.11, 2.1, 3.9
//
// Each iteration drives a MatchController wired to fakes with a random intent
// sequence (allowed and disallowed intents, taps while locked, time advances,
// ticks, settings changes, rare app exits, and create/save/discard failure
// injection). A reference model written from the design's state diagram and
// the section 1 transition table predicts the next state and the exact number
// of start(), stop() and discard() calls each step makes. After every step
// the test checks the controller state, the call deltas,
// `rec.started == (state not in {PreMatch, Summary, SaveMenu})`, and that no
// start() or stop() was logged between kickoff and the first Summary entry
// (or exit). Each iteration builds its own Prng from (base seed + iteration),
// so a logged seed replays exactly.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP2Tests {
    // Controller wired to fakes, plus the reference model.
    (:test)
    class P2Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;

        // Reference model (design: state diagram, "Controller state").
        var mState as MatchState.Id = MatchState.PRE_MATCH;
        var mPeriod as Number = 0;
        var mLocked as Boolean = false;
        var mDiscards as Number = 0;   // discard() calls the model allows (Discard confirmed)
        var mEndedAtHt as Boolean = false;   // Summary/SaveMenu reached by End Match in Halftime
        // start + stop count logged at kickoff, or -1 outside the stretch from
        // kickoff to the first Summary entry (no start/stop allowed in it).
        var mKickoffTimerCalls as Number = -1;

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

        function inPeriod() as Boolean {
            return mState == MatchState.PLAYING || mState == MatchState.PAUSED;
        }

        // Back to PreMatch after Save/Discard success or app exit.
        function toPreMatch() as Void {
            mState = MatchState.PRE_MATCH;
            mPeriod = 0;
            mLocked = false;
            mEndedAtHt = false;
            mKickoffTimerCalls = -1;
        }
        // Session timer expected to run: a Session exists and the state is
        // not Summary or SaveMenu (Property 1).
        function timerExpected() as Boolean {
            return mState != MatchState.PRE_MATCH && mState != MatchState.SUMMARY
                && mState != MatchState.SAVE_MENU;
        }
    }

    (:test)
    module P2Prop {
        const SEED = 20020;
        const STEPS = 60;
        const ITER_PER_TEST = 30;   // 4 tests x 30 = 120 iterations

        const OP_NAMES = ["button", "resumeTap", "stopTap", "summaryDone", "endHalf", "resume",
            "save", "discard", "goal", "undo", "tick", "setLocked", "advance", "applyHalfLength",
            "applyNumPeriods", "applyPosition", "applyScoreEnabled", "appExit", "failFlags", "endMatch"] as Array<String>;

        function stateName(s as MatchState.Id) as String {
            switch (s) {
                case MatchState.PRE_MATCH: return "PreMatch";
                case MatchState.PLAYING: return "Playing";
                case MatchState.PAUSED: return "Paused";
                case MatchState.HALFTIME: return "Halftime";
                case MatchState.SUMMARY: return "Summary";
                case MatchState.SAVE_MENU: return "SaveMenu";
            }
            return "?";
        }

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 1 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Picks an op index; button and End Half are weighted up so matches progress.
        function pickOp(rng as Prng) as Number {
            var k = rng.intIn(0, 26);
            if (k == 26) {
                return 19;                // End Match (Halftime only)
            }
            if (k >= 19) {
                return k <= 22 ? 0 : 4;   // button or endHalf
            }
            if (k == 17 && rng.intIn(0, 4) != 0) {
                return 10;                // appExit is rare; otherwise a tick
            }
            return k;
        }

        // Applies one op to the controller and the model. Returns the expected
        // [startDelta, stopDelta] for this step; the model's state/discards are
        // updated in place. Random op arguments come from `rng`.
        function apply(r as P2Rig, op as Number, rng as Prng) as Array<Number> {
            var s = r.mState;
            var starts = 0;
            var stops = 0;
            switch (op) {
                case 0: {   // Physical Button
                    if (s == MatchState.PRE_MATCH) {
                        if (!r.rec.failCreate) {
                            r.mState = MatchState.PLAYING;
                            r.mPeriod = 1;
                            r.mLocked = false;
                            starts = 1;
                        }
                    } else if (s == MatchState.PLAYING) {
                        r.mState = MatchState.PAUSED;      // Sideline: no timer call
                    } else if (s == MatchState.PAUSED) {
                        r.mState = MatchState.PLAYING;     // On pitch: no timer call
                    } else if (s == MatchState.HALFTIME) {
                        r.mState = MatchState.PLAYING;     // next kickoff: timer already running
                        r.mPeriod += 1;
                    } else if (s == MatchState.SUMMARY) {
                        r.mState = MatchState.SAVE_MENU;
                    }
                    r.ctl.onButton();
                    break;
                }
                case 1: {   // tap Resume
                    if (s == MatchState.PAUSED && !r.mLocked) {
                        r.mState = MatchState.PLAYING;     // no timer call
                    }
                    r.ctl.onResumeTapped();
                    break;
                }
                case 2: {   // tap Stop
                    if (s == MatchState.PAUSED && !r.mLocked) {
                        r.mState = MatchState.SUMMARY;
                        r.mLocked = false;
                        stops = 1;                          // Summary entry
                    }
                    r.ctl.onStopTapped();
                    break;
                }
                case 3: {   // back on Summary
                    if (s == MatchState.SUMMARY) {
                        r.mState = MatchState.SAVE_MENU;
                    }
                    r.ctl.onSummaryDone();
                    break;
                }
                case 4: {   // End Half confirmed
                    if (r.inPeriod()) {
                        if (r.mPeriod < r.settings.numPeriods()) {
                            r.mState = MatchState.HALFTIME;   // timer keeps running
                        } else {
                            r.mState = MatchState.SUMMARY;
                            r.mLocked = false;
                            stops = 1;                        // Summary entry
                        }
                    }
                    r.ctl.onEndHalfConfirmed();
                    break;
                }
                case 5: {   // Resume from SaveMenu
                    if (s == MatchState.SAVE_MENU) {
                        if (r.mEndedAtHt) {
                            // Back to Halftime: the Session timer runs in Breaks.
                            r.mState = MatchState.HALFTIME;
                            r.mEndedAtHt = false;
                        } else {
                            r.mState = MatchState.PLAYING;
                        }
                        starts = 1;
                    }
                    r.ctl.onResumeChosen();
                    break;
                }
                case 6: {   // Save
                    if (s == MatchState.SAVE_MENU && !r.rec.failSave) {
                        r.toPreMatch();
                    }
                    r.ctl.onSaveChosen();
                    break;
                }
                case 7: {   // Discard confirmed
                    if (s == MatchState.SAVE_MENU) {
                        r.mDiscards += 1;
                        if (!r.rec.failDiscard) {
                            r.toPreMatch();
                        }
                    }
                    r.ctl.onDiscardConfirmed();
                    break;
                }
                case 8:
                    r.ctl.onGoal(rng.bool());
                    break;
                case 9:
                    r.ctl.onUndoGoal();
                    break;
                case 10:
                    r.ctl.tick();
                    break;
                case 11: {
                    var on = rng.bool();
                    if (!on || s == MatchState.PLAYING || s == MatchState.PAUSED || s == MatchState.HALFTIME) {
                        r.mLocked = on;
                    }
                    r.ctl.setLocked(on);
                    break;
                }
                case 12:
                    r.time.advance(rng.intIn(0, 180000));
                    break;
                case 13:
                    r.ctl.applyHalfLength(rng.intIn(0, 61));
                    break;
                case 14:
                    r.ctl.applyNumPeriods(rng.intIn(0, 5));
                    break;
                case 15:
                    r.ctl.applyPosition(rng.intIn(-1, 5));
                    break;
                case 16:
                    r.ctl.applyScoreEnabled(rng.bool());
                    break;
                case 17: {  // system stops the app: mid-match -> stop, save, PreMatch
                    if (s != MatchState.PRE_MATCH) {
                        stops = 1;
                        r.toPreMatch();
                    }
                    r.ctl.onAppExit();
                    break;
                }
                case 19: {  // End Match confirmed: Halftime -> Summary, stop() at Summary entry
                    if (s == MatchState.HALFTIME) {
                        r.mState = MatchState.SUMMARY;
                        r.mLocked = false;
                        r.mEndedAtHt = true;
                        stops = 1;
                    }
                    r.ctl.onEndMatchConfirmed();
                    break;
                }
                case 18: {  // failure injection (failures are mostly off)
                    r.rec.failCreate = rng.intIn(0, 3) == 0;
                    r.rec.failSave = rng.intIn(0, 3) == 0;
                    r.rec.failDiscard = rng.intIn(0, 3) == 0;
                    break;
                }
            }
            return [starts, stops] as Array<Number>;
        }

        // Runs iterations [first, first + count); returns true if all pass.
        function run(logger as Test.Logger, first as Number, count as Number) as Boolean {
            for (var it = first; it < first + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P2Rig();
                if (r.rec.started) {
                    return fail(logger, seed, 0, "initial", "recorder started in PreMatch");
                }
                for (var step = 1; step <= STEPS; step++) {
                    var op = pickOp(rng);
                    var s0 = r.mState;
                    var opName = OP_NAMES[op] + " in " + stateName(s0);
                    var starts0 = r.rec.count("start");
                    var stops0 = r.rec.count("stop");
                    var exp = apply(r, op, rng);
                    var dStart = r.rec.count("start") - starts0;
                    var dStop = r.rec.count("stop") - stops0;
                    var st = r.ctl.getState();
                    if (st != r.mState) {
                        return fail(logger, seed, step, opName,
                            "state " + stateName(st) + ", model " + stateName(r.mState));
                    }
                    if (dStart != exp[0] || dStop != exp[1]) {
                        return fail(logger, seed, step, opName, "start/stop calls +" + dStart + "/+" + dStop
                            + ", expected +" + exp[0] + "/+" + exp[1]);
                    }
                    // No start/stop between kickoff and the first Summary entry.
                    var timerCalls = r.rec.count("start") + r.rec.count("stop");
                    if (s0 == MatchState.PRE_MATCH && st == MatchState.PLAYING) {
                        r.mKickoffTimerCalls = timerCalls;
                    } else if (st == MatchState.SUMMARY || st == MatchState.PRE_MATCH) {
                        r.mKickoffTimerCalls = -1;
                    } else if (r.mKickoffTimerCalls >= 0 && timerCalls != r.mKickoffTimerCalls) {
                        return fail(logger, seed, step, opName,
                            "start/stop logged between kickoff and the first Summary entry");
                    }
                    if (r.rec.started != r.timerExpected()) {
                        return fail(logger, seed, step, opName,
                            "recorder started=" + r.rec.started + " in " + stateName(st));
                    }
                    var discards = r.rec.count("discard");
                    if (discards != r.mDiscards) {
                        return fail(logger, seed, step, opName,
                            "discard calls " + discards + ", confirmed " + r.mDiscards);
                    }
                }
            }
            return true;
        }
    }

    (:test)
    function matchControllerP2RecorderMirrorsStateA(logger as Test.Logger) as Boolean {
        return P2Prop.run(logger, 0, P2Prop.ITER_PER_TEST);
    }

    (:test)
    function matchControllerP2RecorderMirrorsStateB(logger as Test.Logger) as Boolean {
        return P2Prop.run(logger, P2Prop.ITER_PER_TEST, P2Prop.ITER_PER_TEST);
    }

    (:test)
    function matchControllerP2RecorderMirrorsStateC(logger as Test.Logger) as Boolean {
        return P2Prop.run(logger, 2 * P2Prop.ITER_PER_TEST, P2Prop.ITER_PER_TEST);
    }

    (:test)
    function matchControllerP2RecorderMirrorsStateD(logger as Test.Logger) as Boolean {
        return P2Prop.run(logger, 3 * P2Prop.ITER_PER_TEST, P2Prop.ITER_PER_TEST);
    }
}
