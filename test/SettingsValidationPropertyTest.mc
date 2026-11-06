// Feature: futbol-activity-tracker, Property 11: Settings validation
//
// For any integer v, setHalfLength(v) succeeds iff 1 <= v <= 60, and on failure
// the previous value is unchanged. The same holds for setNumPeriods(v, min) with
// max(1,min) <= v <= 4, and for setPosition(v) with 0 <= v <= 4.
// Validates: Requirements 8.1, 8.2, 11.1
//
// Values are generated from in-range, boundary, out-of-range and wrong-type
// (Float, Long, String, Boolean, null) pools. Wrong-type values are always
// rejected, even when numerically in range. A rejected call must also leave the
// store untouched (no write). Each iteration builds its own Prng from
// (base seed + iteration), so a logged seed replays with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module SettingsValidationPropertyTests {
    (:test)
    module SettingsValidationProp {
        const ITERATIONS = 150;
        const STEPS = 12;
        const SEED_BASE = 1100;

        // Generated value plus the oracle's view of it: isNum is true only for a
        // Number (32-bit Integer); every other type must be rejected.
        class Gen {
            var value as Object?;
            var isNum as Boolean;
            function initialize(value as Object?, isNum as Boolean) {
                self.value = value;
                self.isNum = isNum;
            }
        }

        // Integer near or inside [lo, hi], on a boundary, or far outside.
        function genInt(rng as Prng, lo as Number, hi as Number) as Number {
            var kind = rng.intIn(0, 5);
            if (kind == 0) {
                return rng.intIn(lo, hi);
            } else if (kind == 1) {
                return rng.bool() ? lo : hi;
            } else if (kind == 2) {
                return rng.bool() ? lo - 1 : hi + 1;
            } else if (kind == 3) {
                return lo - rng.intIn(1, 1000);
            } else if (kind == 4) {
                return hi + rng.intIn(1, 1000);
            }
            return rng.pick([0, -1, 0x7FFFFFFF, -0x7FFFFFFF - 1] as Array) as Number;
        }

        // Number about 2 times in 3, otherwise a wrong-type value whose numeric
        // value (if any) is often in range.
        function genValue(rng as Prng, lo as Number, hi as Number) as Gen {
            var n = genInt(rng, lo, hi);
            var kind = rng.intIn(0, 8);
            if (kind <= 3) {
                return new Gen(n, true);
            } else if (kind == 4) {
                return new Gen(n.toFloat(), false);
            } else if (kind == 5) {
                return new Gen(n.toLong(), false);
            } else if (kind == 6) {
                return new Gen(n.toString(), false);
            } else if (kind == 7) {
                return new Gen(rng.bool(), false);
            }
            return new Gen(null, false);
        }

        function describe(v as Object?) as String {
            if (v == null) {
                return "null";
            }
            var t = "Object";
            if (v instanceof Number) {
                t = "Number";
            } else if (v instanceof Float) {
                t = "Float";
            } else if (v instanceof Long) {
                t = "Long";
            } else if (v instanceof String) {
                t = "String";
            } else if (v instanceof Boolean) {
                t = "Boolean";
            }
            return t + "(" + v.toString() + ")";
        }

        function fail(logger as Test.Logger, seed as Number, step as Number, msg as String) as Boolean {
            logger.error("Property 11 failed: seed " + seed + ", step " + step + ": " + msg);
            return false;
        }

        // One step: field 0 half length, 1 periods, 2 position. Checks the return
        // value, the getter, the write count and the stored value.
        function checkStep(logger as Test.Logger, seed as Number, step as Number,
                           rng as Prng, store as MemoryStore, model as SettingsModel) as Boolean {
            var field = rng.intIn(0, 2);
            var lo;
            var hi;
            var key;
            var minAllowed = 0;
            var before;
            if (field == 0) {
                lo = 1;
                hi = 60;
                key = "halfLen";
                before = model.halfLength();
            } else if (field == 1) {
                minAllowed = rng.intIn(-3, 6);
                lo = minAllowed > 1 ? minAllowed : 1;
                hi = 4;
                key = "numPeriods";
                before = model.numPeriods();
            } else {
                lo = 0;
                hi = 4;
                key = "position";
                before = model.position();
            }
            // Generate around [lo, hi]; when lo > hi (min > 4) use [1, 4] so nearby
            // values are still covered (all must be rejected).
            var g = genValue(rng, lo <= hi ? lo : 1, hi);
            var expectOk = g.isNum && (g.value as Number) >= lo && (g.value as Number) <= hi;
            var writesBefore = store.writeCount;
            var etBefore = model.etLength();

            var ok;
            var after;
            var name;
            if (field == 0) {
                ok = model.setHalfLength(g.value);
                after = model.halfLength();
                name = "setHalfLength(" + describe(g.value) + ")";
            } else if (field == 1) {
                ok = model.setNumPeriods(g.value, minAllowed);
                after = model.numPeriods();
                name = "setNumPeriods(" + describe(g.value) + ", " + minAllowed + ")";
            } else {
                ok = model.setPosition(g.value);
                after = model.position();
                name = "setPosition(" + describe(g.value) + ")";
            }

            if (ok != expectOk) {
                return fail(logger, seed, step, name + " returned " + ok + ", expected " + expectOk);
            }
            if (expectOk) {
                var n = g.value as Number;
                if (after != n) {
                    return fail(logger, seed, step, name + " accepted but getter is " + after);
                }
                // A Half Length below the ET Length also lowers and writes the
                // ET Length.
                var clamp = field == 0 && etBefore > n;
                if (store.writeCount != writesBefore + (clamp ? 2 : 1) || !n.equals(store.data.get(key))) {
                    return fail(logger, seed, step, name + " accepted but store not written");
                }
                var expEt = clamp ? n : etBefore;
                if (model.etLength() != expEt || (clamp && !n.equals(store.data.get("etLen")))) {
                    return fail(logger, seed, step, name + " etLength " + model.etLength() + " expected " + expEt);
                }
            } else {
                if (after != before) {
                    return fail(logger, seed, step, name + " rejected but value changed " + before + " -> " + after);
                }
                if (store.writeCount != writesBefore || model.etLength() != etBefore) {
                    return fail(logger, seed, step, name + " rejected but store was written");
                }
            }
            return true;
        }

        function runIteration(logger as Test.Logger, seed as Number) as Boolean {
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var model = new SettingsModel(store);
            model.load();
            for (var step = 0; step < STEPS; step++) {
                if (!checkStep(logger, seed, step, rng, store, model)) {
                    return false;
                }
            }
            return true;
        }
    }

    (:test)
    function settingsValidationProperty(logger as Test.Logger) as Boolean {
        for (var i = 0; i < SettingsValidationProp.ITERATIONS; i++) {
            if (!SettingsValidationProp.runIteration(logger, SettingsValidationProp.SEED_BASE + i)) {
                return false;
            }
        }
        return true;
    }
}
