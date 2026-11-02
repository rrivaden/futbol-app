// Feature: futbol-activity-tracker, Property 5: Stoppage Time formula
//
// For any clock value c >= 0 and Half Length L in [1,60],
// stoppageMs(L) = max(0, c - L*60000), and the stoppage counter is displayed
// iff the result is > 0.
// Validates: Requirements 2.4, 4.3
//
// Each iteration drives a MatchClock (on a FakeTime) through a random sequence
// of start / stop / advance / reset steps and checks it against a reference
// model of the clock value after every step. The display half of the property
// is checked on the core side: the counter is shown iff stoppageMs(L) > 0,
// which must hold exactly when c > L*60000, and its text is Format.plusMmss.
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed logged here replays exactly with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchClockPropertyTests {
    (:test)
    module MatchClockProp {
        const ITERATIONS = 200;
        const STEPS = 25;
        const SEED = 5000;
        const MIN_MS = 60000;
        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 5 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }
        // Advance amount: small, up to 10 min, or landing the model clock exactly
        // on / next to the Half Length boundary (only meaningful while running).
        function genAdvance(rng as Prng, model as Number, halfLenMs as Number, running as Boolean) as Number {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 5000);
            } else if (kind == 1) {
                return rng.intIn(0, 10 * MIN_MS);
            } else if (running && model < halfLenMs + 1) {
                // Target L*60000 - 1, L*60000 or L*60000 + 1.
                var target = halfLenMs + rng.intIn(-1, 1);
                return target > model ? target - model : 0;
            }
            return rng.intIn(0, 90000);
        }
        // Checks the formula and the display decision for Half Length `len`.
        function check(clock as MatchClock, model as Number, len as Number) as String? {
            var expected = model - len * MIN_MS;
            if (expected < 0) {
                expected = 0;
            }
            var s = clock.stoppageMs(len);
            if (s != expected) {
                return "L " + len + " c " + model + ": stoppageMs " + s + " != " + expected;
            }
            var shown = s > 0;
            if (shown != (model > len * MIN_MS)) {
                return "L " + len + " c " + model + ": shown " + shown + " but past half " + (model > len * MIN_MS);
            }
            if (shown && !Format.plusMmss(s).equals("+" + Format.mmss(s))) {
                return "L " + len + " c " + model + ": text " + Format.plusMmss(s);
            }
            return null;
        }
    }
    // Random start/stop/advance/reset sequences: valueMs follows the reference
    // model and stoppageMs(L) = max(0, valueMs - L*60000) for the match's Half
    // Length and for a fresh random L at every step; the counter is shown iff > 0.
    (:test)
    function matchClockPropertyStoppage(logger as Test.Logger) as Boolean {
        for (var it = 0; it < MatchClockProp.ITERATIONS; it++) {
            var seed = MatchClockProp.SEED + it;
            var rng = new Prng(seed);
            var time = new FakeTime(rng.intIn(0, 1000000));
            var clock = new MatchClock(time);
            var len = rng.intIn(1, 60);
            var halfLenMs = len * MatchClockProp.MIN_MS;
            var model = 0;
            var running = false;
            var err = MatchClockProp.check(clock, model, len);
            if (err != null) {
                return MatchClockProp.fail(logger, seed, 0, "initial", err);
            }
            for (var step = 1; step <= MatchClockProp.STEPS; step++) {
                var r = rng.intIn(0, 19);
                var op;
                if (r < 4) {
                    op = "start";
                    clock.start();
                    running = true;
                } else if (r < 7) {
                    op = "stop";
                    clock.stop();
                    running = false;
                } else if (r < 8) {
                    op = "reset";
                    clock.reset();
                    model = 0;
                    running = false;
                } else {
                    var ms = MatchClockProp.genAdvance(rng, model, halfLenMs, running);
                    op = "advance " + ms;
                    time.advance(ms);
                    if (running) {
                        model += ms;
                    }
                }
                if (clock.isRunning() != running) {
                    return MatchClockProp.fail(logger, seed, step, op, "isRunning " + clock.isRunning());
                }
                if (clock.valueMs() != model) {
                    return MatchClockProp.fail(logger, seed, step, op,
                        "valueMs " + clock.valueMs() + " != model " + model);
                }
                err = MatchClockProp.check(clock, model, len);
                if (err == null) {
                    err = MatchClockProp.check(clock, model, rng.intIn(1, 60));
                }
                if (err != null) {
                    return MatchClockProp.fail(logger, seed, step, op, err);
                }
            }
        }
        return true;
    }
}
