// Feature: futbol-activity-tracker, Property 12: Settings round-trip
//
// For any valid settings values set on a SettingsModel backed by a
// MemoryStore, a new SettingsModel loaded from the same store returns the same
// values (half length, number of periods, position, score tracking, reminder
// dismissal).
// Validates: Requirements 8.3, 9.6, 11.2
//
// Each iteration runs a random sequence of setter calls (valid ones mixed with
// rejected ones) against a model and a shadow of the last accepted values, then
// loads a fresh model from the same store and compares it with the shadow.
// Each iteration builds its own Prng from (base seed + iteration), so a failing
// seed logged here replays exactly with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module SettingsRoundTripPropertyTests {
    (:test)
    module SettingsRoundTripProp {
        const ITERATIONS = 150;
        const SEED_FRESH = 1200;
        const SEED_RELOAD = 1200000;
        const MAX_STEPS = 20;

        // Shadow of the expected settings: [halfLen, numPeriods, position, scoreOn, remindOff,
        // clockDown, etLen, knockout]. Count down defaults to on (bugfix Req 2.6).
        function defaults() as Array {
            return [45, 2, 0, true, false, true, 15, false];
        }

        function snapshot(m as SettingsModel) as Array {
            return [m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.reminderDismissed(), m.clockDown(),
                    m.etLength(), m.knockout()];
        }

        function describe(a as Array) as String {
            return ("halfLen=" + a[0] + " numPeriods=" + a[1] + " position=" + a[2]
                + " scoreOn=" + a[3] + " remindOff=" + a[4] + " clockDown=" + a[5]
                + " etLen=" + a[6] + " knockout=" + a[7]) as String;
        }

        function same(a as Array, b as Array) as Boolean {
            for (var i = 0; i < 8; i++) {
                if (!(a[i] as Object).equals(b[i] as Object?)) {
                    return false;
                }
            }
            return true;
        }

        // A value that is not a Number in range: wrong type, null or out of range.
        function badNumber(rng as Prng, lo as Number, hi as Number) as Object? {
            var kind = rng.intIn(0, 5);
            if (kind == 0) {
                return lo - rng.intIn(1, 100);
            } else if (kind == 1) {
                return hi + rng.intIn(1, 100);
            } else if (kind == 2) {
                return rng.intIn(lo, hi).toFloat();
            } else if (kind == 3) {
                return rng.intIn(lo, hi).toString();
            } else if (kind == 4) {
                return rng.intIn(lo, hi).toLong();
            }
            return null;
        }

        // One random setter call on m; updates exp only when the call is valid.
        // Returns an error message, or null if the setter behaved as expected.
        function step(rng as Prng, m as SettingsModel, exp as Array) as String? {
            var op = rng.intIn(0, 11);
            if (op == 0) {
                var v = rng.intIn(1, 60);
                if (!m.setHalfLength(v)) {
                    return "setHalfLength(" + v + ") rejected";
                }
                exp[0] = v;
                // A Half Length below the ET Length lowers it to the Half Length.
                if ((exp[6] as Number) > v) {
                    exp[6] = v;
                }
            } else if (op == 1) {
                var bad = badNumber(rng, 1, 60);
                if (m.setHalfLength(bad)) {
                    return "setHalfLength(" + bad + ") accepted";
                }
            } else if (op == 2) {
                var min = rng.intIn(0, 4);
                var lo = min > 1 ? min : 1;
                var v = rng.intIn(lo, 4);
                if (!m.setNumPeriods(v, min)) {
                    return "setNumPeriods(" + v + ", " + min + ") rejected";
                }
                exp[1] = v;
            } else if (op == 3) {
                // Below the minimum allowed, or otherwise invalid.
                var min = rng.intIn(2, 4);
                var bad = rng.bool() ? rng.intIn(1, min - 1) : badNumber(rng, 1, 4);
                if (m.setNumPeriods(bad, min)) {
                    return "setNumPeriods(" + bad + ", " + min + ") accepted";
                }
            } else if (op == 4) {
                var v = rng.intIn(0, 4);
                if (!m.setPosition(v)) {
                    return "setPosition(" + v + ") rejected";
                }
                exp[2] = v;
            } else if (op == 5) {
                var bad = badNumber(rng, 0, 4);
                if (m.setPosition(bad)) {
                    return "setPosition(" + bad + ") accepted";
                }
            } else if (op == 6) {
                var b = rng.bool();
                if (!m.setScoreEnabled(b)) {
                    return "setScoreEnabled(" + b + ") rejected";
                }
                exp[3] = b;
            } else if (op == 7) {
                var b = rng.bool();
                if (!m.setClockDown(b)) {
                    return "setClockDown(" + b + ") rejected";
                }
                exp[5] = b;
            } else if (op == 9) {
                var v = rng.intIn(1, exp[0] as Number);
                if (!m.setEtLength(v)) {
                    return "setEtLength(" + v + ") rejected";
                }
                exp[6] = v;
            } else if (op == 10) {
                var bad = badNumber(rng, 1, exp[0] as Number);
                if (m.setEtLength(bad)) {
                    return "setEtLength(" + bad + ") accepted";
                }
            } else if (op == 11) {
                var b = rng.bool();
                if (!m.setKnockout(b)) {
                    return "setKnockout(" + b + ") rejected";
                }
                exp[7] = b;
            } else {
                m.dismissReminder();
                exp[4] = true;
            }
            if (m.lastWriteFailed()) {
                return "write failed on MemoryStore";
            }
            return null;
        }

        // Runs a random sequence on m, then checks a fresh model over store.
        function runSequence(logger as Test.Logger, seed as Number, rng as Prng,
                store as MemoryStore, m as SettingsModel, exp as Array) as Boolean {
            var n = rng.intIn(1, MAX_STEPS);
            for (var s = 0; s < n; s++) {
                var err = step(rng, m, exp);
                if (err != null) {
                    return fail(logger, seed, "step " + s, err);
                }
                if (!same(snapshot(m), exp)) {
                    return fail(logger, seed, "step " + s, "model " + describe(snapshot(m))
                        + " expected " + describe(exp));
                }
            }
            var r = new SettingsModel(store);
            r.load();
            var got = snapshot(r);
            if (!same(got, exp)) {
                return fail(logger, seed, "reload after " + n + " steps",
                    "loaded " + describe(got) + " expected " + describe(exp));
            }
            return true;
        }

        function fail(logger as Test.Logger, seed as Number, step as String, msg as String) as Boolean {
            logger.error("Property 12 failed: seed " + seed + ", " + step + ": " + msg);
            return false;
        }
    }

    // Empty store: random valid/rejected setter sequence, then a fresh model loaded
    // from the same store gives the last accepted values (defaults where unset).
    (:test)
    function settingsRoundTripPropertyFresh(logger as Test.Logger) as Boolean {
        for (var it = 0; it < SettingsRoundTripProp.ITERATIONS; it++) {
            var seed = SettingsRoundTripProp.SEED_FRESH + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var m = new SettingsModel(store);
            m.load();
            var exp = SettingsRoundTripProp.defaults();
            if (!SettingsRoundTripProp.runSequence(logger, seed, rng, store, m, exp)) {
                return false;
            }
        }
        return true;
    }

    // Chained sessions: each round loads a new model from the store left by the
    // previous round, applies more setter calls, and the next load must match.
    (:test)
    function settingsRoundTripPropertyReload(logger as Test.Logger) as Boolean {
        for (var it = 0; it < SettingsRoundTripProp.ITERATIONS; it++) {
            var seed = SettingsRoundTripProp.SEED_RELOAD + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var exp = SettingsRoundTripProp.defaults();
            var rounds = rng.intIn(2, 3);
            for (var round = 0; round < rounds; round++) {
                var m = new SettingsModel(store);
                m.load();
                if (!SettingsRoundTripProp.same(SettingsRoundTripProp.snapshot(m), exp)) {
                    return SettingsRoundTripProp.fail(logger, seed, "load round " + round,
                        "loaded " + SettingsRoundTripProp.describe(SettingsRoundTripProp.snapshot(m))
                        + " expected " + SettingsRoundTripProp.describe(exp));
                }
                if (!SettingsRoundTripProp.runSequence(logger, seed, rng, store, m, exp)) {
                    return false;
                }
            }
        }
        return true;
    }
}
