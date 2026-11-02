// Feature: futbol-activity-tracker, Property 9: Kickoff resets
//
// For any transition Halftime->Playing, the Period number increments by 1, the
// clock reads 0 and runs, `alertFired` is false, and GPS is enabled.
// Validates: Requirements 4.7, 10.6
//
// Each iteration wires a MatchController to the fakes and drives it with a
// random sequence of intents (button, Resume/Stop taps, End Half, Summary
// done, Resume/Save/Discard with random failures, lock, goals, Half Length and
// Number of Periods changes, ticks, overruns past Half Length so the alert
// fires) mixed with fake time advances. An independent reference model
// (written from the design's state diagram) tracks the state, Period and
// Number of Periods, so the test knows when a button press is a kickoff
// without asking the controller. Immediately after every kickoff
// (Halftime->Playing, and also the first kickoff PreMatch->Playing, which the
// design gives the same resets) the test checks:
//   - state Playing, Period = previous + 1 (or 1 from PreMatch);
//   - clockMs == 0, stoppageMs == 0, periodPlayingMs == 0, halftimeMs == 0;
//   - GPS enabled and the Session timer (recorder) started;
// and then, unless the random sequence skips it, probes that the clock runs
// and the alert is re-armed (`alertFired` false): advancing to 1 ms before the
// Half Length and ticking gives no alert and a clock equal to the elapsed
// time; 1 ms more and a tick gives exactly one alert. Each iteration builds
// its own Prng from (base seed + iteration), so a failing seed logged here
// replays exactly with `new Prng(seed)`. Iterations are split by seed range
// across several (:test) functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP9Tests {
    // Controller wired to fakes (mirrors P3Rig).
    (:test)
    class P9Rig {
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

    // Reference model of the state machine (state, Period, Number of Periods).
    (:test)
    class P9Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var reason as MatchState.EndReason? = null;
        var period as Number = 0;
        var numPeriods as Number = 2;
        var locked as Boolean = false;
        var endedAtHt as Boolean = false;   // Summary/SaveMenu reached by End Match in Halftime

        function initialize() {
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

        // The button starts a Period from PreMatch or Halftime.
        function buttonIsKickoff() as Boolean {
            return state == MatchState.PRE_MATCH || state == MatchState.HALFTIME;
        }

        function reset() as Void {

            endedAtHt = false;
            state = MatchState.PRE_MATCH;
            reason = null;
            period = 0;
            locked = false;
        }

        function button() as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    state = MatchState.PLAYING;
                    period = 1;
                    locked = false;
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    state = MatchState.PLAYING;
                    period += 1;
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

        function stopTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.SUMMARY;
                reason = MatchState.STOPPED;
                locked = false;
            }
        }

        function endHalf() as Void {
            if (state != MatchState.PLAYING && state != MatchState.PAUSED) {
                return;
            }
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

        // End Match in Halftime (Req 7.8): Summary, nothing else changes.

        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                state = MatchState.SUMMARY;
                reason = MatchState.ENDED_AT_HALFTIME;
                locked = false;
                endedAtHt = true;
            }

        }


        // After End Match, Resume returns to Halftime (Req 6.10); Number of

        // Periods is raised to Period + 1 if it was lowered to Period.

        function resumeChosen() as Void {
            if (state == MatchState.SAVE_MENU && endedAtHt) {
                state = MatchState.HALFTIME;
                reason = null;
                endedAtHt = false;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                }
            } else if (state == MatchState.SAVE_MENU) {
                state = MatchState.PLAYING;
                reason = null;
            }
        }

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
    }

    (:test)
    module P9Prop {
        const ITERATIONS_PER_TEST = 30;
        const STEPS = 60;
        const SEED = 99000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 9 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Checks right after a kickoff; null when Property 9 holds.
        function checkKickoff(r as P9Rig, expectedPeriod as Number) as String? {
            var c = r.ctl;
            if (c.getState() != MatchState.PLAYING) {
                return "state " + c.getState() + " != PLAYING";
            }
            if (c.getPeriod() != expectedPeriod) {
                return "period " + c.getPeriod() + " != " + expectedPeriod;
            }
            if (c.clockMs() != 0) {
                return "clockMs " + c.clockMs() + " != 0";
            }
            if (c.stoppageMs() != 0) {
                return "stoppageMs " + c.stoppageMs() + " != 0";
            }
            if (c.periodPlayingMs() != 0) {
                return "periodPlayingMs " + c.periodPlayingMs() + " != 0";
            }
            if (c.halftimeMs() != 0) {
                return "halftimeMs " + c.halftimeMs() + " != 0";
            }
            if (!r.gps.enabled) {
                return "GPS not enabled";
            }
            if (!r.rec.started) {
                return "Session timer not started";
            }
            return null;
        }

        // Clock runs and the alert is re-armed: no alert 1 ms before Half Length,
        // exactly one at the crossing. Starts right after a kickoff (clock 0).
        function probeAlert(r as P9Rig) as String? {
            var c = r.ctl;
            var limit = r.settings.halfLength() * 60000;
            var before = r.alr.endOfHalfCount;
            r.time.advance(limit - 1);
            c.tick();
            if (c.clockMs() != limit - 1) {
                return "clock not running: " + c.clockMs() + " != " + (limit - 1);
            }
            if (r.alr.endOfHalfCount != before) {
                return "alert fired before Half Length";
            }
            r.time.advance(1);
            c.tick();
            if (r.alr.endOfHalfCount != before + 1) {
                return "alert not re-armed: " + (r.alr.endOfHalfCount - before) + " alerts at crossing";
            }
            return null;
        }

        function genAdvance(rng as Prng) as Number {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 1000);
            } else if (kind == 3) {
                return rng.intIn(0, 50 * 60000);
            }
            return rng.intIn(0, 10 * 60000);
        }

        // One step. Returns the op description, or an error prefixed with "!".
        // kicks[0] counts Halftime kickoffs (to check the run is not vacuous).
        function step(rng as Prng, r as P9Rig, m as P9Model, kicks as Array<Number>) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 41);
            if (k >= 40) {
                c.onEndMatchConfirmed();
                m.endMatch();
                return "endMatch";
            } else if (k < 10) {
                if (!m.buttonIsKickoff()) {
                    c.onButton();
                    m.button();
                    return "button";
                }
                var fromHalftime = m.state == MatchState.HALFTIME;
                var expected = fromHalftime ? m.period + 1 : 1;
                c.onButton();
                m.button();
                var op = fromHalftime ? "kickoff halftime" : "kickoff prematch";
                var err = checkKickoff(r, expected);
                if (err != null) {
                    return "!" + op + ": " + err;
                }
                if (fromHalftime) {
                    kicks[0] += 1;
                }
                if (rng.intIn(0, 3) != 0) {
                    err = probeAlert(r);
                    if (err != null) {
                        return "!" + op + " probe: " + err;
                    }
                    return op + " +probe";
                }
                return op;
            } else if (k < 11) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 12) {
                c.onStopTapped();
                m.stopTap();
                return "stopTap";
            } else if (k < 17) {
                c.onEndHalfConfirmed();
                m.endHalf();
                return "endHalf";
            } else if (k < 18) {
                c.onSummaryDone();
                m.summaryDone();
                return "summaryDone";
            } else if (k < 19) {
                c.onResumeChosen();
                m.resumeChosen();
                return "resumeChosen";
            } else if (k < 20) {
                var sFail = rng.intIn(0, 2) == 0;
                r.rec.failSave = sFail;
                c.onSaveChosen();
                r.rec.failSave = false;
                m.finish(!sFail);
                return "save fail=" + sFail;
            } else if (k < 21) {
                var dFail = rng.intIn(0, 2) == 0;
                r.rec.failDiscard = dFail;
                c.onDiscardConfirmed();
                r.rec.failDiscard = false;
                m.finish(!dFail);
                return "discard fail=" + dFail;
            } else if (k < 23) {
                var on = rng.bool();
                c.setLocked(on);
                m.setLocked(on);
                return "setLocked " + on;
            } else if (k < 24) {
                c.onGoal(rng.bool());
                return "goal";
            } else if (k < 25) {
                var min = m.minNumPeriods();
                var v = rng.intIn(min, 4);
                if (!c.applyNumPeriods(v)) {
                    return "!applyNumPeriods " + v + " rejected (min " + min + ")";
                }
                m.numPeriods = v;
                return "numPeriods " + v;
            } else if (k < 27) {
                var len = rng.intIn(1, 60);
                c.applyHalfLength(len);
                return "halfLength " + len;
            } else if (k < 29) {
                c.tick();
                return "tick";
            } else if (k < 31) {
                // Overrun past Half Length so the alert fires before the next kickoff.
                var over = r.settings.halfLength() * 60000 + rng.intIn(0, 10 * 60000);
                r.time.advance(over);
                c.tick();
                return "overrun " + over;
            } else if (k == 31 && rng.intIn(0, 3) == 0) {
                c.onAppExit();
                m.appExit();
                return "appExit";
            }
            var ms = genAdvance(rng);
            r.time.advance(ms);
            if (rng.bool()) {
                c.tick();
            }
            return "advance " + ms;
        }

        function compare(r as P9Rig, m as P9Model) as String? {
            var c = r.ctl;
            if (c.getState() != m.state) {
                return "state " + c.getState() + " != model " + m.state;
            }
            if (c.getPeriod() != m.period) {
                return "period " + c.getPeriod() + " != model " + m.period;
            }
            return null;
        }

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            var kicks = [0] as Array<Number>;
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P9Rig(rng.intIn(0, 1000000));
                var m = new P9Model();
                var np = rng.intIn(1, 4);
                if (!r.ctl.applyNumPeriods(np)) {
                    return fail(logger, seed, 0, "numPeriods " + np, "rejected in PreMatch");
                }
                m.numPeriods = np;
                r.ctl.applyHalfLength(rng.intIn(1, 60));
                for (var s = 1; s <= STEPS; s++) {
                    var op = step(rng, r, m, kicks);
                    if (op.find("!") == 0) {
                        return fail(logger, seed, s, op.substring(1, op.length()) as String, "kickoff check");
                    }
                    var err = compare(r, m);
                    if (err != null) {
                        return fail(logger, seed, s, op, err);
                    }
                }
            }
            if (kicks[0] == 0) {
                logger.error("Property 9: no Halftime kickoff in seeds " + (SEED + from) + ".." + (SEED + from + count - 1));
                return false;
            }
            logger.debug("Property 9: " + kicks[0] + " Halftime kickoffs checked");
            return true;
        }
    }

    (:test)
    function matchControllerP9KickoffResetsSeeds0(logger as Test.Logger) as Boolean {
        return P9Prop.run(logger, 0, P9Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP9KickoffResetsSeeds1(logger as Test.Logger) as Boolean {
        return P9Prop.run(logger, P9Prop.ITERATIONS_PER_TEST, P9Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP9KickoffResetsSeeds2(logger as Test.Logger) as Boolean {
        return P9Prop.run(logger, 2 * P9Prop.ITERATIONS_PER_TEST, P9Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP9KickoffResetsSeeds3(logger as Test.Logger) as Boolean {
        return P9Prop.run(logger, 3 * P9Prop.ITERATIONS_PER_TEST, P9Prop.ITERATIONS_PER_TEST);
    }
}
