// Feature: futbol-activity-tracker, Property 4: Playing Time bounded by Match Clock and frozen while paused
//
// For any sequence and any Period, 0 <= periodPlayingMs <= clockMs, and
// between any two steps where the state is not Playing, periodPlayingMs and
// totalPlayingMs do not change.
// Validates: Requirements 2.3, 4.6, 5.2
//
// Each iteration drives a MatchController (wired to the fakes) through a
// random sequence of steps. A step advances FakeTime by a random amount, then
// applies one random intent (button, taps, End Half, Save menu choices, tick,
// lock, settings) or nothing. After every step the controller's read model is
// checked against an independent reference model written from design.md (state
// diagram, "Playing Time" = Session timer time within the Period, Match Clock
// runs in Playing/Paused and is frozen in Halftime and after the last End Half):
//   - 0 <= periodPlayingMs <= clockMs;
//   - clockMs, periodPlayingMs and totalPlayingMs equal the model's values;
//   - totalPlayingMs equals the sum of periodStats()[i].playingMs;
//   - if the state is not Playing before and after the step, periodPlayingMs
//     and totalPlayingMs are unchanged (except when Save/Discard ends the Match
//     and everything resets to PreMatch).
// Each iteration uses its own Prng(seed), so a logged seed replays exactly.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP4Tests {
    // Reference model of the match lifecycle, clock and per-Period Playing Time.
    (:test)
    class P4Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var period as Number = 0;
        var numPeriods as Number = 2;            // SettingsModel default
        var locked as Boolean = false;
        var finished as Boolean = false;          // Summary / SaveMenu reached by the last End Half
        var endedAtHt as Boolean = false;         // Summary / SaveMenu reached by End Match in Halftime
        var clockMs as Number = 0;
        var clockRunning as Boolean = false;
        var plays as Array<Number>;               // Playing Time per Period, oldest first

        function initialize() {
            plays = [] as Array<Number>;
        }

        // Time passes: the clock runs in Playing/Paused (and Summary/SaveMenu after
        // Stop); Playing Time grows only in Playing (Session timer running).
        function advance(ms as Number) as Void {
            if (clockRunning) {
                clockMs += ms;
            }
            if (state == MatchState.PLAYING) {
                var n = plays.size();
                plays[n - 1] = plays[n - 1] + ms;
            }
        }

        function button() as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    period = 1;
                    plays = [0] as Array<Number>;
                    clockMs = 0;
                    clockRunning = true;
                    locked = false;
                    finished = false;
                    state = MatchState.PLAYING;
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    period += 1;
                    plays.add(0);
                    clockMs = 0;
                    clockRunning = true;
                    state = MatchState.PLAYING;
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
                finished = false;
                locked = false;
                state = MatchState.SUMMARY;
            }
        }

        function summaryDone() as Void {
            if (state == MatchState.SUMMARY) {
                state = MatchState.SAVE_MENU;
            }
        }

        function endHalf() as Void {
            if (state != MatchState.PLAYING && state != MatchState.PAUSED) {
                return;
            }
            clockRunning = false;
            if (period < numPeriods) {
                state = MatchState.HALFTIME;
            } else {
                finished = true;
                locked = false;
                state = MatchState.SUMMARY;
            }
        }

        // End Match in Halftime (Req 7.8): Summary; nothing else changes.
        function endMatchHt() as Void {
            if (state == MatchState.HALFTIME) {
                endedAtHt = true;
                locked = false;
                state = MatchState.SUMMARY;
            }
        }
        function resumeChosen() as Void {
            if (state != MatchState.SAVE_MENU) {
                return;
            }
            if (endedAtHt) {
                // Back to Halftime: clock frozen, no Playing Time (Req 6.10).
                endedAtHt = false;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                }
                state = MatchState.HALFTIME;
                return;
            }
            if (finished) {
                clockRunning = true;   // continues from the frozen value
            }
            finished = false;
            state = MatchState.PLAYING;
        }

        // Save or Discard (both succeed with the fakes).
        function endMatch() as Void {
            if (state != MatchState.SAVE_MENU) {
                return;
            }
            state = MatchState.PRE_MATCH;
            period = 0;
            plays = [] as Array<Number>;
            clockMs = 0;
            clockRunning = false;
            locked = false;
            finished = false;
            endedAtHt = false;
        }

        function setLocked(on as Boolean) as Void {
            if (on && state != MatchState.PLAYING && state != MatchState.PAUSED
                    && state != MatchState.HALFTIME) {
                return;
            }
            locked = on;
        }

        function applyNumPeriods(v as Number) as Void {
            var min = 1;
            if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.SUMMARY || state == MatchState.SAVE_MENU) {
                min = period;
            } else if (state == MatchState.HALFTIME) {
                min = period + 1;
            }
            if (v >= min && v >= 1 && v <= 4) {
                numPeriods = v;
            }
        }

        function periodPlayingMs() as Number {
            var n = plays.size();
            return n > 0 ? plays[n - 1] : 0;
        }

        function totalPlayingMs() as Number? {
            if (state == MatchState.PRE_MATCH) {
                return null;
            }
            var sum = 0;
            for (var i = 0; i < plays.size(); i++) {
                sum += plays[i];
            }
            return sum;
        }
    }

    // Controller wired to fakes (own rig, mirrors FlowRig).
    (:test)
    class P4Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var settings as SettingsModel;
        var ctl as MatchController;

        function initialize() {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, new FakeGps(), new FakeAlerts(), time, settings);
        }
    }

    (:test)
    module P4Prop {
        const ITERATIONS_PER_TEST = 25;   // 5 tests -> 125 iterations
        const STEPS = 40;
        const SEED = 4000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 4 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        function eqN(a as Number?, b as Number?) as Boolean {
            if (a == null || b == null) {
                return a == null && b == null;
            }
            return (a as Number) == (b as Number);
        }

        // Time before the op: none, a few seconds, or up to 10 minutes.
        function genAdvance(rng as Prng) as Number {
            var k = rng.intIn(0, 3);
            if (k == 0) {
                return 0;
            } else if (k == 1) {
                return rng.intIn(1, 5000);
            }
            return rng.intIn(0, 600000);
        }

        // Applies one random op to the controller and the model; returns its name.
        function applyOp(rng as Prng, r as P4Rig, m as P4Model) as String {
            var k = rng.intIn(0, 16);
            var c = r.ctl;
            switch (k) {
                case 16:
                    c.onEndMatchConfirmed();
                    m.endMatchHt();
                    return "endMatch";
                case 0:
                case 1:
                case 2:
                case 3:
                    c.onButton();
                    m.button();
                    return "button";
                case 4:
                    c.onResumeTapped();
                    m.resumeTap();
                    return "resumeTap";
                case 5:
                    c.onStopTapped();
                    m.stopTap();
                    return "stopTap";
                case 6:
                    c.onSummaryDone();
                    m.summaryDone();
                    return "summaryDone";
                case 7:
                case 8:
                    c.onEndHalfConfirmed();
                    m.endHalf();
                    return "endHalf";
                case 9:
                    c.onResumeChosen();
                    m.resumeChosen();
                    return "resumeChosen";
                case 10:
                    if (rng.bool()) {
                        c.onSaveChosen();
                        m.endMatch();
                        return "save";
                    }
                    c.onDiscardConfirmed();
                    m.endMatch();
                    return "discard";
                case 11:
                    c.tick();
                    return "tick";
            }
            if (k == 12) {
                var on = rng.bool();
                c.setLocked(on);
                m.setLocked(on);
                return "setLocked(" + on + ")";
            } else if (k == 13) {
                var hl = rng.intIn(1, 60);
                c.applyHalfLength(hl);
                return "applyHalfLength(" + hl + ")";
            } else if (k == 14) {
                var np = rng.intIn(0, 5);
                c.applyNumPeriods(np);
                m.applyNumPeriods(np);
                return "applyNumPeriods(" + np + ")";
            }
            return "advance";
        }

        // Runs iterations [from, from + count) and returns true if all pass.
        function runRange(logger as Test.Logger, from as Number, count as Number) as Boolean {
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                if (!runOne(logger, seed)) {
                    return false;
                }
            }
            return true;
        }

        function runOne(logger as Test.Logger, seed as Number) as Boolean {
            var rng = new Prng(seed);
            var r = new P4Rig();
            var m = new P4Model();
            var prevState = r.ctl.getState();
            var prevP = r.ctl.periodPlayingMs();
            var prevT = r.ctl.totalPlayingMs();
            for (var step = 0; step < STEPS; step++) {
                var adv = genAdvance(rng);
                r.time.advance(adv);
                m.advance(adv);
                var op = "+" + adv + "ms " + applyOp(rng, r, m);

                var st = r.ctl.getState();
                var c = r.ctl.clockMs();
                var p = r.ctl.periodPlayingMs();
                var t = r.ctl.totalPlayingMs();
                if (st != m.state) {
                    return fail(logger, seed, step, op, "state " + st + " != model " + m.state);
                }
                if (p < 0 || p > c) {
                    return fail(logger, seed, step, op, "periodPlayingMs " + p + " outside [0, clockMs " + c + "]");
                }
                if (c != m.clockMs) {
                    return fail(logger, seed, step, op, "clockMs " + c + " != model " + m.clockMs);
                }
                if (p != m.periodPlayingMs()) {
                    return fail(logger, seed, step, op, "periodPlayingMs " + p + " != model " + m.periodPlayingMs());
                }
                if (!eqN(t, m.totalPlayingMs())) {
                    return fail(logger, seed, step, op, "totalPlayingMs " + t + " != model " + m.totalPlayingMs());
                }
                if (t != null) {
                    var ps = r.ctl.periodStats();
                    var sum = 0;
                    for (var i = 0; i < ps.size(); i++) {
                        sum += ps[i].playingMs;
                    }
                    if (sum != t) {
                        return fail(logger, seed, step, op, "totalPlayingMs " + t + " != sum of periodStats " + sum);
                    }
                }
                var matchEnded = st == MatchState.PRE_MATCH && prevState != MatchState.PRE_MATCH;
                if (prevState != MatchState.PLAYING && st != MatchState.PLAYING && !matchEnded) {
                    if (p != prevP) {
                        return fail(logger, seed, step, op, "periodPlayingMs changed while not Playing: "
                            + prevP + " -> " + p);
                    }
                    if (!eqN(t, prevT)) {
                        return fail(logger, seed, step, op, "totalPlayingMs changed while not Playing: "
                            + prevT + " -> " + t);
                    }
                }
                prevState = st;
                prevP = p;
                prevT = t;
            }
            return true;
        }
    }

    (:test)
    function matchControllerP4PlayingTimeBoundsSeeds0(logger as Test.Logger) as Boolean {
        return P4Prop.runRange(logger, 0, P4Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP4PlayingTimeBoundsSeeds1(logger as Test.Logger) as Boolean {
        return P4Prop.runRange(logger, P4Prop.ITERATIONS_PER_TEST, P4Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP4PlayingTimeBoundsSeeds2(logger as Test.Logger) as Boolean {
        return P4Prop.runRange(logger, 2 * P4Prop.ITERATIONS_PER_TEST, P4Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP4PlayingTimeBoundsSeeds3(logger as Test.Logger) as Boolean {
        return P4Prop.runRange(logger, 3 * P4Prop.ITERATIONS_PER_TEST, P4Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP4PlayingTimeBoundsSeeds4(logger as Test.Logger) as Boolean {
        return P4Prop.runRange(logger, 4 * P4Prop.ITERATIONS_PER_TEST, P4Prop.ITERATIONS_PER_TEST);
    }
}
