// Feature: match-clock-and-labels-fix, Property 2: Count down on by default (C4)
//
// For any stored settings map whose clockDown value is missing or not a
// Boolean (other keys random, valid or invalid), a freshly loaded
// SettingsModel reports clockDown() == true.
// **Validates: Requirements 2.6**
//
// Bug condition exploration: on unfixed code DEFAULT_CLOCK_DOWN is false, so
// this test is expected to FAIL there (counterexample: empty storage loads
// clockDown() == false).
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed replays with `new Prng(seed)`.
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module SettingsClockDownPropertyTests {
    (:test)
    module ClockDownProp {
        const ITERATIONS = 200;
        const SEED = 21000;
        // A random value for a non-clockDown key: valid, out of range or
        // wrong type. Returns null for "missing".
        function anyValue(rng as Prng, lo as Number, hi as Number, boolKey as Boolean)
                as Application.PropertyValueType? {
            var kind = rng.intIn(0, 5);
            if (kind == 0) {
                return null;
            } else if (kind == 1) {
                return boolKey ? rng.bool() : rng.intIn(lo, hi);
            } else if (kind == 2) {
                return boolKey ? rng.intIn(0, 1) : hi + rng.intIn(1, 1000);
            } else if (kind == 3) {
                return "x" + rng.intIn(0, 99);
            } else if (kind == 4) {
                return rng.intIn(lo, hi).toFloat();
            }
            return [rng.intIn(lo, hi)] as Array<Application.PropertyValueType>;
        }
        // A non-Boolean clockDown value, or null for "missing".
        function badClockDown(rng as Prng) as Application.PropertyValueType? {
            var kind = rng.intIn(0, 6);
            if (kind == 0) {
                return null;
            } else if (kind == 1) {
                return rng.intIn(0, 1);
            } else if (kind == 2) {
                return rng.bool() ? "true" : "false";
            } else if (kind == 3) {
                return rng.intIn(0, 1).toFloat();
            } else if (kind == 4) {
                return rng.intIn(0, 1).toLong();
            } else if (kind == 5) {
                return [true] as Array<Application.PropertyValueType>;
            }
            return { "v" => true } as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>;
        }
        function put(store as MemoryStore, key as String, v as Application.PropertyValueType?) as Void {
            if (v != null) {
                store.data.put(key, v);
            }
        }

        // ---- Property 3 (preservation) reference model of F's load() ---------
        const PRES_ITERATIONS = 200;
        const PRES_SEED = 31000;
        // Expected loaded Number: the stored value if it is a Number in
        // [lo, hi], else the default.
        function refNum(v as Application.PropertyValueType?, lo as Number, hi as Number,
                dflt as Number) as Number {
            if (v instanceof Number && (v as Number) >= lo && (v as Number) <= hi) {
                return v as Number;
            }
            return dflt;
        }
        // Expected loaded Boolean: the stored value if it is a Boolean, else the default.
        function refBool(v as Application.PropertyValueType?, dflt as Boolean) as Boolean {
            return (v instanceof Boolean) ? v as Boolean : dflt;
        }
        function str(v as Application.PropertyValueType?) as String {
            return v == null ? "missing" : v.toString();
        }
        // All six getters as one comparable string.
        function dump(s as SettingsModel) as String {
            return "halfLen " + s.halfLength() + ", numPeriods " + s.numPeriods() + ", position "
                + s.position() + ", scoreOn " + s.scoreEnabled() + ", remindOff "
                + s.reminderDismissed() + ", clockDown " + s.clockDown();
        }
    }

    // Concrete case: empty storage (first run).
    (:test)
    function settingsClockDownDefaultEmpty(logger as Test.Logger) as Boolean {
        var s = new SettingsModel(new MemoryStore());
        s.load();
        if (s.clockDown() != true) {
            logger.error("Property 2 failed: empty storage loaded clockDown() == " + s.clockDown()
                + ", expected true");
            return false;
        }
        return true;
    }

    // Random stored maps with clockDown missing or not a Boolean.
    (:test)
    function settingsClockDownDefaultProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < ClockDownProp.ITERATIONS; it++) {
            var seed = ClockDownProp.SEED + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            ClockDownProp.put(store, "halfLen", ClockDownProp.anyValue(rng, 1, 60, false));
            ClockDownProp.put(store, "numPeriods", ClockDownProp.anyValue(rng, 1, 4, false));
            ClockDownProp.put(store, "position", ClockDownProp.anyValue(rng, 0, 4, false));
            ClockDownProp.put(store, "scoreOn", ClockDownProp.anyValue(rng, 0, 1, true));
            ClockDownProp.put(store, "remindOff", ClockDownProp.anyValue(rng, 0, 1, true));
            var cd = ClockDownProp.badClockDown(rng);
            ClockDownProp.put(store, "clockDown", cd);
            var s = new SettingsModel(store);
            s.load();
            if (s.clockDown() != true) {
                logger.error("Property 2 failed: seed " + seed + ", stored clockDown "
                    + (cd == null ? "missing" : cd.toString()) + " loaded clockDown() == "
                    + s.clockDown() + ", expected true");
                return false;
            }
        }
        return true;
    }

    // ---- Property 3: Preservation - Stored Count down wins -------------------
    // Feature: match-clock-and-labels-fix, Property 3: Stored Count down wins
    // For any stored map with a Boolean clockDown b, the loaded SettingsModel
    // reports clockDown() == b, and every other key (incl. remindOff, the
    // reminderDismissed key) loads as F's reference model says. After
    // setClockDown(v) and random setter calls, a reload from the same storage
    // reports v and the same values for every other key.
    // **Validates: Requirements 3.5, 3.12**
    // Observed on unfixed code (F): passes.

    // Random stored maps with a Boolean clockDown: load matches the reference.
    (:test)
    function settingsClockDownStoredWinsProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < ClockDownProp.PRES_ITERATIONS; it++) {
            var seed = ClockDownProp.PRES_SEED + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var hl = ClockDownProp.anyValue(rng, 1, 60, false);
            var np = ClockDownProp.anyValue(rng, 1, 4, false);
            var pos = ClockDownProp.anyValue(rng, 0, 4, false);
            var so = ClockDownProp.anyValue(rng, 0, 1, true);
            var ro = ClockDownProp.anyValue(rng, 0, 1, true);
            var b = rng.bool();
            ClockDownProp.put(store, "halfLen", hl);
            ClockDownProp.put(store, "numPeriods", np);
            ClockDownProp.put(store, "position", pos);
            ClockDownProp.put(store, "scoreOn", so);
            ClockDownProp.put(store, "remindOff", ro);
            store.data.put("clockDown", b);
            var s = new SettingsModel(store);
            s.load();
            var ok = s.clockDown() == b
                && s.halfLength() == ClockDownProp.refNum(hl, 1, 60, 45)
                && s.numPeriods() == ClockDownProp.refNum(np, 1, 4, 2)
                && s.position() == ClockDownProp.refNum(pos, 0, 4, 0)
                && s.scoreEnabled() == ClockDownProp.refBool(so, true)
                && s.reminderDismissed() == ClockDownProp.refBool(ro, false);
            if (!ok) {
                logger.error("Property 3 failed: seed " + seed + ", stored clockDown " + b
                    + ", halfLen " + ClockDownProp.str(hl) + ", numPeriods " + ClockDownProp.str(np)
                    + ", position " + ClockDownProp.str(pos) + ", scoreOn " + ClockDownProp.str(so)
                    + ", remindOff " + ClockDownProp.str(ro) + " loaded " + ClockDownProp.dump(s));
                return false;
            }
        }
        return true;
    }

    // setClockDown(v) plus random setters, then reload from the same storage.
    (:test)
    function settingsClockDownRoundTripProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < ClockDownProp.PRES_ITERATIONS; it++) {
            var seed = ClockDownProp.PRES_SEED + 500 + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            store.data.put("clockDown", rng.bool());
            if (rng.bool()) {
                store.data.put("remindOff", rng.bool());
            }
            var s = new SettingsModel(store);
            s.load();
            var v = rng.bool();
            s.setClockDown(v);
            if (rng.bool()) {
                s.setHalfLength(rng.intIn(1, 60));
            }
            if (rng.bool()) {
                s.setNumPeriods(rng.intIn(1, 4), 1);
            }
            if (rng.bool()) {
                s.setPosition(rng.intIn(0, 4));
            }
            if (rng.bool()) {
                s.setScoreEnabled(rng.bool());
            }
            if (rng.bool()) {
                s.dismissReminder();
            }
            var before = ClockDownProp.dump(s);
            var r = new SettingsModel(store);
            r.load();
            var after = ClockDownProp.dump(r);
            if (r.clockDown() != v || !before.equals(after)) {
                logger.error("Property 3 failed: seed " + seed + ", setClockDown(" + v + "); before reload "
                    + before + "; after reload " + after);
                return false;
            }
        }
        return true;
    }
}
