// Feature: futbol-activity-tracker, Property 3: Match Clock independence from pauses
//
// For any sequence in which a Period is in progress (Playing or Paused, or
// Summary/SaveMenu with endReason STOPPED), the Match Clock advances by exactly
// the elapsed fake time, whatever the number of pause/resume steps. In
// Halftime, and in Summary/SaveMenu with endReason FINISHED, it does not
// advance.
// Validates: Requirements 2.2, 4.6, 4.10, 6.7
//
// Each iteration wires a MatchController to the fakes and drives it with a
// random sequence of intents (button, Resume/Stop taps, End Half, Summary
// done, Resume/Save/Discard from the Save menu with random failures, lock,
// goals, settings changes, ticks, app exit) mixed with fake time advances. An
// independent reference model (written from the design's state diagram) tracks
// the state, Period, endReason, lock and the expected Match Clock. After every
// step the controller must agree with the model, and on every time advance the
// clock delta must equal the elapsed time in a Period-in-progress state and be
// 0 in Halftime / Summary(FINISHED) / SaveMenu(FINISHED). Each iteration builds
// its own Prng from (base seed + iteration), so a failing seed logged here
// replays exactly with `new Prng(seed)`. Iterations are split by seed range
// across several (:test) functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP3Tests {
    // Controller wired to fakes (mirrors FlowRig, without callbacks).
    (:test)
    class P3Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;

        function initialize(startMs as Number) {
            time = new FakeTime(startMs);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }
    }

    // Reference model of the controller state relevant to the Match Clock.
    (:test)
    class P3Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var reason as MatchState.EndReason? = null;
        var period as Number = 0;
        var numPeriods as Number = 2;
        var locked as Boolean = false;
        var clockMs as Number = 0;
        var running as Boolean = false;

        function initialize() {
        }

        // A Period is in progress: the clock must follow elapsed time.
        function inProgress() as Boolean {
            return state == MatchState.PLAYING || state == MatchState.PAUSED
                || ((state == MatchState.SUMMARY || state == MatchState.SAVE_MENU)
                    && reason == MatchState.STOPPED);
        }

        // The clock must be frozen.
        function frozen() as Boolean {
            return state == MatchState.HALFTIME
                || ((state == MatchState.SUMMARY || state == MatchState.SAVE_MENU)
                    && (reason == MatchState.FINISHED || reason == MatchState.ENDED_AT_HALFTIME));
        }

        function minNumPeriods() as Number {
            if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.SUMMARY || state == MatchState.SAVE_MENU) {
                return period;
            }
            if (state == MatchState.HALFTIME) {
                return period + 1;
            }
            return 1;
        }

        function kickoff(p as Number) as Void {
            state = MatchState.PLAYING;
            reason = null;
            period = p;
            clockMs = 0;
            running = true;
        }

        function reset() as Void {
            state = MatchState.PRE_MATCH;
            reason = null;
            period = 0;
            locked = false;
            clockMs = 0;
            running = false;
        }

        function button() as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    locked = false;
                    kickoff(1);
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    kickoff(period + 1);
                    break;
                case MatchState.SUMMARY:
                    state = MatchState.SAVE_MENU;
                    break;
            }
        }

        function resumeTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.PLAYING;
            }
        }

        // Stop does not end the Period: the clock keeps running (Req 6.7).
        function stopTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.SUMMARY;
                reason = MatchState.STOPPED;
                locked = false;
            }
        }

        // End Half stops the clock (Req 4.6, 4.10).
        function endHalf() as Void {
            if (state != MatchState.PLAYING && state != MatchState.PAUSED) {
                return;
            }
            running = false;
            if (period < numPeriods) {
                state = MatchState.HALFTIME;
            } else {
                state = MatchState.SUMMARY;
                reason = MatchState.FINISHED;
                locked = false;
            }
        }

        function summaryDone() as Void {
            if (state == MatchState.SUMMARY) {
                state = MatchState.SAVE_MENU;
            }
        }

        // End Match in Halftime: Summary, clock stays frozen (Req 7.8).
        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                state = MatchState.SUMMARY;
                reason = MatchState.ENDED_AT_HALFTIME;
                locked = false;
            }
        }
        // STOPPED: clock already running; FINISHED: continues from frozen value;
        // ENDED_AT_HALFTIME: back to Halftime, clock still frozen (Req 6.10).
        function resumeChosen() as Void {
            if (state == MatchState.SAVE_MENU && reason == MatchState.ENDED_AT_HALFTIME) {
                state = MatchState.HALFTIME;
                reason = null;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                }
            } else if (state == MatchState.SAVE_MENU) {
                state = MatchState.PLAYING;
                reason = null;
                running = true;
            }
        }

        // Save / Discard: success -> PreMatch; failure stays in SaveMenu.
        function finish(success as Boolean) as Void {
            if (state == MatchState.SAVE_MENU && success) {
                reset();
            }
        }

        function setLocked(on as Boolean) as Void {
            if (!on) {
                locked = false;
            } else if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.HALFTIME) {
                locked = true;
            }
        }

        function appExit() as Void {
            if (state != MatchState.PRE_MATCH) {
                reset();
            }
        }

        function advance(ms as Number) as Void {
            if (running) {
                clockMs += ms;
            }
        }
    }

    (:test)
    module P3Prop {
        const ITERATIONS_PER_TEST = 30;
        const STEPS = 60;
        const SEED = 33000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 3 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Time advance: short, up to 10 min, or long (up to 50 min).
        function genAdvance(rng as Prng) as Number {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 1000);
            } else if (kind == 3) {
                return rng.intIn(0, 50 * 60000);
            }
            return rng.intIn(0, 10 * 60000);
        }

        // Controller vs model after a step; null when they agree.
        function compare(r as P3Rig, m as P3Model) as String? {
            var c = r.ctl;
            if (c.getState() != m.state) {
                return "state " + c.getState() + " != model " + m.state;
            }
            if ((m.state == MatchState.SUMMARY || m.state == MatchState.SAVE_MENU)
                    && c.endReason() != m.reason) {
                return "endReason " + c.endReason() + " != model " + m.reason;
            }
            if (c.getPeriod() != m.period) {
                return "period " + c.getPeriod() + " != model " + m.period;
            }
            if (c.isLocked() != m.locked) {
                return "locked " + c.isLocked() + " != model " + m.locked;
            }
            if (c.clockMs() != m.clockMs) {
                return "clockMs " + c.clockMs() + " != model " + m.clockMs;
            }
            return null;
        }

        // One step: picks and applies an op to the controller and the model.
        // Returns the op description, or an error prefixed with "!" when a step's
        // own expectation fails.
        function step(rng as Prng, r as P3Rig, m as P3Model) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 41);
            if (k >= 40) {
                c.onEndMatchConfirmed();
                m.endMatch();
                return "endMatch";
            } else if (k < 7) {
                c.onButton();
                m.button();
                return "button";
            } else if (k < 9) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 11) {
                c.onStopTapped();
                m.stopTap();
                return "stopTap";
            } else if (k < 13) {
                c.onEndHalfConfirmed();
                m.endHalf();
                return "endHalf";
            } else if (k < 15) {
                c.onSummaryDone();
                m.summaryDone();
                return "summaryDone";
            } else if (k < 18) {
                c.onResumeChosen();
                m.resumeChosen();
                return "resumeChosen";
            } else if (k < 19) {
                var sFail = rng.intIn(0, 2) == 0;
                r.rec.failSave = sFail;
                var sInMenu = m.state == MatchState.SAVE_MENU;
                var sOk = c.onSaveChosen();
                r.rec.failSave = false;
                m.finish(!sFail);
                if (sOk != (sInMenu && !sFail)) {
                    return "!save returned " + sOk + " (fail " + sFail + ")";
                }
                return "save fail=" + sFail;
            } else if (k < 20) {
                var dFail = rng.intIn(0, 2) == 0;
                r.rec.failDiscard = dFail;
                var dInMenu = m.state == MatchState.SAVE_MENU;
                var dOk = c.onDiscardConfirmed();
                r.rec.failDiscard = false;
                m.finish(!dFail);
                if (dOk != (dInMenu && !dFail)) {
                    return "!discard returned " + dOk + " (fail " + dFail + ")";
                }
                return "discard fail=" + dFail;
            } else if (k < 22) {
                var on = rng.bool();
                c.setLocked(on);
                m.setLocked(on);
                return "setLocked " + on;
            } else if (k < 23) {
                c.onGoal(rng.bool());
                return "goal";
            } else if (k < 24) {
                var min = m.minNumPeriods();
                var v = rng.intIn(min, 4);
                if (!c.applyNumPeriods(v)) {
                    return "!applyNumPeriods " + v + " rejected (min " + min + ")";
                }
                m.numPeriods = v;
                return "numPeriods " + v;
            } else if (k < 25) {
                var len = rng.intIn(1, 60);
                c.applyHalfLength(len);
                return "halfLength " + len;
            } else if (k < 27) {
                c.tick();
                return "tick";
            } else if (k == 27 && rng.intIn(0, 3) == 0) {
                c.onAppExit();
                m.appExit();
                return "appExit";
            }
            // Time advance: check the property directly on the clock delta.
            var ms = genAdvance(rng);
            var before = c.clockMs();
            r.time.advance(ms);
            m.advance(ms);
            var delta = c.clockMs() - before;
            if (m.inProgress() && delta != ms) {
                return "!advance " + ms + " in progress (state " + m.state + "): clock delta " + delta;
            }
            if (m.frozen() && delta != 0) {
                return "!advance " + ms + " frozen (state " + m.state + "): clock delta " + delta;
            }
            return "advance " + ms;
        }

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P3Rig(rng.intIn(0, 1000000));
                var m = new P3Model();
                var np = rng.intIn(1, 4);
                if (!r.ctl.applyNumPeriods(np)) {
                    return fail(logger, seed, 0, "numPeriods " + np, "rejected in PreMatch");
                }
                m.numPeriods = np;
                r.ctl.applyHalfLength(rng.intIn(1, 60));
                for (var s = 1; s <= STEPS; s++) {
                    var op = step(rng, r, m);
                    if (op.find("!") == 0) {
                        return fail(logger, seed, s, op.substring(1, op.length()) as String, "step check");
                    }
                    var err = compare(r, m);
                    if (err != null) {
                        return fail(logger, seed, s, op, err);
                    }
                }
            }
            return true;
        }
    }

    (:test)
    function matchControllerP3ClockIndependenceSeeds0(logger as Test.Logger) as Boolean {
        return P3Prop.run(logger, 0, P3Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP3ClockIndependenceSeeds1(logger as Test.Logger) as Boolean {
        return P3Prop.run(logger, P3Prop.ITERATIONS_PER_TEST, P3Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP3ClockIndependenceSeeds2(logger as Test.Logger) as Boolean {
        return P3Prop.run(logger, 2 * P3Prop.ITERATIONS_PER_TEST, P3Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP3ClockIndependenceSeeds3(logger as Test.Logger) as Boolean {
        return P3Prop.run(logger, 3 * P3Prop.ITERATIONS_PER_TEST, P3Prop.ITERATIONS_PER_TEST);
    }
}
