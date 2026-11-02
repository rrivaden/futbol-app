// Feature: futbol-activity-tracker, Property 6: End-of-half alert fires once per crossing
//
// For any sequence within one Period (including pauses), alerts.endOfHalf() is
// called exactly once if the clock reached L*60000 and never otherwise. After a
// Half Length change to a value above the current clock, it is called once
// more when that value is reached.
// Validates: Requirements 4.2, 8.5
//
// Each iteration wires a MatchController to the fakes, starts with a short Half
// Length (1-3 min) so crossings are frequent, and drives it with a random
// sequence of ticks (the alert is only raised on tick), small time steps and
// jumps to just before/after the Half Length boundary, pauses and resumes,
// Stop/Summary/Resume/Save/Discard, End Half and the next Period, lock, and
// Half Length changes mid-Period both above the current clock (re-arms) and
// at or below it. An independent reference model, written from the design
// (alertFired per Period, reset at every kickoff and when Half Length moves
// above the clock; fires on tick while the clock runs and has reached
// L*60000), counts the expected endOfHalf calls. After every step the fake's
// endOfHalfCount must equal the model's count, the state/Period/clock must
// agree, and on every tick that reaches L*60000 the count for the current
// crossing must be exactly 1. Each iteration builds its own Prng from
// (base seed + iteration), so a failing seed logged here replays exactly.
// Iterations are split by seed range across several (:test) functions to stay
// under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP6Tests {
    // Controller wired to fakes (mirrors P3Rig).
    (:test)
    class P6Rig {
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

    // Reference model: state machine (from the design's state diagram) plus the
    // end-of-half alert rule.
    (:test)
    class P6Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var reason as MatchState.EndReason? = null;
        var period as Number = 0;
        var numPeriods as Number = 2;
        var locked as Boolean = false;
        var clockMs as Number = 0;
        var running as Boolean = false;
        var halfLen as Number = 45;
        // Alert bookkeeping.
        var fired as Boolean = false;          // alert raised for the current crossing
        var expected as Number = 0;            // total expected endOfHalf calls
        var crossingStart as Number = 0;       // `expected` when the current crossing was armed

        function initialize() {
        }

        // A new crossing begins: kickoff, next Period, re-arming Half Length change.
        function arm() as Void {
            fired = false;
            crossingStart = expected;
        }

        function kickoff(p as Number) as Void {
            state = MatchState.PLAYING;
            reason = null;
            period = p;
            clockMs = 0;
            running = true;
            arm();
        }

        function reset() as Void {
            state = MatchState.PRE_MATCH;
            reason = null;
            period = 0;
            locked = false;
            clockMs = 0;
            running = false;
            arm();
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

        // End Match in Halftime (Req 7.8): Summary, clock stays frozen.
        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                state = MatchState.SUMMARY;
                reason = MatchState.ENDED_AT_HALFTIME;
                locked = false;
            }
        }
        // Resume continues the same Period (no new kickoff, alert not re-armed);
        // after End Match it returns to Halftime with the clock still stopped.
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

        // Half Length change (Req 8.5): a value above the clock starts a new crossing.
        function setHalfLength(v as Number) as Void {
            halfLen = v;
            if (v * 60000 > clockMs) {
                arm();
            }
        }

        // The alert fires on a tick while the clock runs (paused or not) and has
        // reached L*60000, once per crossing.
        function tick() as Void {
            if (running && !fired && clockMs >= halfLen * 60000) {
                fired = true;
                expected += 1;
            }
        }

        function advance(ms as Number) as Void {
            if (running) {
                clockMs += ms;
            }
        }
    }

    (:test)
    module P6Prop {
        const ITERATIONS_PER_TEST = 30;
        const STEPS = 80;
        const SEED = 66000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 6 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Time advance: tiny, short, or a jump to just around the boundary.
        function genAdvance(rng as Prng, m as P6Model) as Number {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 2000);
            } else if (kind == 1) {
                return rng.intIn(0, 30000);
            }
            var toBoundary = m.halfLen * 60000 - m.clockMs + rng.intIn(-2000, 2000);
            return toBoundary > 0 ? toBoundary : rng.intIn(0, 2000);
        }

        // Half Length change: above the clock (re-arm) or at/below it.
        function genHalfLength(rng as Prng, m as P6Model) as Number {
            var clockMin = m.clockMs / 60000;   // whole minutes reached
            var v;
            if (rng.bool()) {
                v = clockMin + rng.intIn(1, 3);
            } else {
                v = rng.intIn(1, clockMin > 1 ? clockMin : 1);
            }
            return v > 60 ? 60 : v;
        }

        // Controller vs model after a step; null when they agree.
        function compare(r as P6Rig, m as P6Model) as String? {
            var c = r.ctl;
            if (r.alr.endOfHalfCount != m.expected) {
                return "endOfHalfCount " + r.alr.endOfHalfCount + " != model " + m.expected
                    + " (clock " + m.clockMs + ", L " + m.halfLen + ", state " + m.state + ")";
            }
            if (c.getState() != m.state) {
                return "state " + c.getState() + " != model " + m.state;
            }
            if (c.getPeriod() != m.period) {
                return "period " + c.getPeriod() + " != model " + m.period;
            }
            if (c.clockMs() != m.clockMs) {
                return "clockMs " + c.clockMs() + " != model " + m.clockMs;
            }
            if (c.isLocked() != m.locked) {
                return "locked " + c.isLocked() + " != model " + m.locked;
            }
            // Button prompt guard (Req 7.7), checked around the boundary.
            var due = m.state == MatchState.PLAYING && m.clockMs >= m.halfLen * 60000;
            if (c.endHalfDue() != due) {
                return "endHalfDue " + c.endHalfDue() + " != model " + due + " (clock " + m.clockMs
                    + ", L " + m.halfLen + ")";
            }
            return null;
        }

        // One step: picks and applies an op to the controller and the model.
        // Returns the op description, or an error prefixed with "!".
        function step(rng as Prng, r as P6Rig, m as P6Model) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 40);
            if (k >= 40) {
                c.onEndMatchConfirmed();
                m.endMatch();
                return "endMatch";
            } else if (k < 5) {
                c.onButton();
                m.button();
                return "button";
            } else if (k < 6) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 7) {
                c.onStopTapped();
                m.stopTap();
                return "stopTap";
            } else if (k < 9) {
                c.onEndHalfConfirmed();
                m.endHalf();
                return "endHalf";
            } else if (k < 10) {
                c.onSummaryDone();
                m.summaryDone();
                return "summaryDone";
            } else if (k < 11) {
                c.onResumeChosen();
                m.resumeChosen();
                return "resumeChosen";
            } else if (k < 12) {
                var ok = rng.intIn(0, 1) == 0 ? c.onSaveChosen() : c.onDiscardConfirmed();
                var inMenu = m.state == MatchState.SAVE_MENU;
                m.finish(true);
                if (ok != inMenu) {
                    return "!finish returned " + ok + " (in SaveMenu " + inMenu + ")";
                }
                return "save/discard";
            } else if (k < 13) {
                var on = rng.bool();
                c.setLocked(on);
                m.setLocked(on);
                return "setLocked " + on;
            } else if (k < 17) {
                var v = genHalfLength(rng, m);
                if (!c.applyHalfLength(v)) {
                    return "!applyHalfLength " + v + " rejected";
                }
                m.setHalfLength(v);
                return "halfLength " + v + " at clock " + m.clockMs;
            } else if (k < 29) {
                var before = r.alr.endOfHalfCount;
                c.tick();
                m.tick();
                // Direct check: once the running clock has reached L on a tick,
                // the current crossing has exactly one alert.
                if (m.running && m.clockMs >= m.halfLen * 60000
                        && r.alr.endOfHalfCount - m.crossingStart != 1) {
                    return "!tick at clock " + m.clockMs + " >= L " + m.halfLen
                        + ": alerts this crossing " + (r.alr.endOfHalfCount - m.crossingStart);
                }
                return "tick (alerts +" + (r.alr.endOfHalfCount - before) + ")";
            }
            var ms = genAdvance(rng, m);
            r.time.advance(ms);
            m.advance(ms);
            return "advance " + ms;
        }

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P6Rig(rng.intIn(0, 1000000));
                var m = new P6Model();
                var np = rng.intIn(1, 3);
                if (!r.ctl.applyNumPeriods(np)) {
                    return fail(logger, seed, 0, "numPeriods " + np, "rejected in PreMatch");
                }
                m.numPeriods = np;
                var len = rng.intIn(1, 3);
                if (!r.ctl.applyHalfLength(len)) {
                    return fail(logger, seed, 0, "halfLength " + len, "rejected in PreMatch");
                }
                m.setHalfLength(len);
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
    function matchControllerP6EndOfHalfAlertSeeds0(logger as Test.Logger) as Boolean {
        return P6Prop.run(logger, 0, P6Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP6EndOfHalfAlertSeeds1(logger as Test.Logger) as Boolean {
        return P6Prop.run(logger, P6Prop.ITERATIONS_PER_TEST, P6Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP6EndOfHalfAlertSeeds2(logger as Test.Logger) as Boolean {
        return P6Prop.run(logger, 2 * P6Prop.ITERATIONS_PER_TEST, P6Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP6EndOfHalfAlertSeeds3(logger as Test.Logger) as Boolean {
        return P6Prop.run(logger, 3 * P6Prop.ITERATIONS_PER_TEST, P6Prop.ITERATIONS_PER_TEST);
    }
}
