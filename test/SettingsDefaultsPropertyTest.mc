// Feature: futbol-activity-tracker, Property 13: Settings defaults on invalid storage
//
// For any stored value per key that is missing, the wrong type (String, Float,
// Boolean or Array where a Number is expected) or out of range, load() yields
// that key's default (45, 2, None, on, not dismissed, count down, ET Length 15,
// Knockout off). Valid stored values are kept, except that the ET Length
// (valid 1..60) is then capped to the loaded Half Length. load() writes only
// that capped ET Length (once, when the cap lowers it), otherwise nothing.
// Validates: Requirements 4.1, 8.4, 11.2
//
// Each iteration seeds a MemoryStore's data dictionary directly with a random
// mix of valid, missing, out-of-range and wrong-type values per key. Validity is
// decided by the generator (not by SettingsModel.valid*), so the check is
// independent of the code under test. Each iteration builds its own Prng from
// (base seed + iteration), so a failing seed replays with `new Prng(seed)`.
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module SettingsDefaultsPropertyTests {
    (:test)
    module SettingsDefaultsProp {
        const ITERATIONS = 300;
        const SEED = 1300;

        // Kinds of generated value.
        const K_VALID = 0;
        const K_MISSING = 1;
        const K_RANGE = 2;     // Number, out of range (numeric keys only)
        const K_WRONG = 3;     // wrong type

        // A generated value for one key. present == false means the key is absent.
        class Gen {
            var present as Boolean = true;
            var valid as Boolean = false;
            var value as Application.PropertyValueType? = null;
            var desc as String = "";
            function initialize() {}
        }

        // A wrong-type value. For numeric keys the payload is often an in-range
        // number of another type (45l, 45.0f, "45"), the subtle cases. For Boolean
        // keys a Number 0/1 is included.
        function wrongType(rng as Prng, n as Number, boolKey as Boolean) as Gen {
            var g = new Gen();
            var kind = rng.intIn(0, boolKey ? 7 : 6);
            if (kind == 0) {
                g.value = n.toFloat();
                g.desc = "Float " + n;
            } else if (kind == 1) {
                g.value = n.toLong();
                g.desc = "Long " + n;
            } else if (kind == 2) {
                g.value = n.toDouble();
                g.desc = "Double " + n;
            } else if (kind == 3) {
                g.value = n.toString();
                g.desc = "String \"" + n + "\"";
            } else if (kind == 4) {
                var b = rng.bool();
                if (boolKey) {
                    // A Boolean is valid for Boolean keys; use a String instead.
                    g.value = b ? "true" : "false";
                    g.desc = "String \"" + b + "\"";
                } else {
                    g.value = b;
                    g.desc = "Boolean " + b;
                }
            } else if (kind == 5) {
                g.value = [n] as Array<Application.PropertyValueType>;
                g.desc = "Array [" + n + "]";
            } else if (kind == 6) {
                g.value = { "v" => n } as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>;
                g.desc = "Dictionary";
            } else {
                // Boolean keys only: a Number where a Boolean is expected.
                var v = rng.intIn(0, 1);
                g.value = v;
                g.desc = "Number " + v;
            }
            return g;
        }

        // A value for a Number key valid in [lo, hi].
        function genNumber(rng as Prng, lo as Number, hi as Number) as Gen {
            var kind = rng.intIn(0, 3);
            var g;
            if (kind == K_VALID) {
                g = new Gen();
                // Bias towards the bounds.
                var r = rng.intIn(0, 3);
                var n = r == 0 ? lo : (r == 1 ? hi : rng.intIn(lo, hi));
                g.value = n;
                g.valid = true;
                g.desc = "Number " + n;
            } else if (kind == K_MISSING) {
                g = new Gen();
                g.present = false;
                g.desc = "missing";
            } else if (kind == K_RANGE) {
                g = new Gen();
                var n;
                var r = rng.intIn(0, 3);
                if (r == 0) {
                    n = lo - 1;
                } else if (r == 1) {
                    n = hi + 1;
                } else if (r == 2) {
                    n = lo - rng.intIn(1, 100000);
                } else {
                    n = hi + rng.intIn(1, 100000);
                }
                g.value = n;
                g.desc = "Number " + n;
            } else {
                g = wrongType(rng, rng.intIn(lo, hi), false);
            }
            return g;
        }

        // A value for a Boolean key.
        function genBool(rng as Prng) as Gen {
            var kind = rng.intIn(0, 2);
            var g;
            if (kind == 0) {
                g = new Gen();
                var b = rng.bool();
                g.value = b;
                g.valid = true;
                g.desc = "Boolean " + b;
            } else if (kind == 1) {
                g = new Gen();
                g.present = false;
                g.desc = "missing";
            } else {
                g = wrongType(rng, rng.intIn(0, 60), true);
            }
            return g;
        }

        function put(store as MemoryStore, key as String, g as Gen) as Void {
            if (g.present) {
                store.data.put(key, g.value as Application.PropertyValueType);
            }
        }

        function fail(logger as Test.Logger, seed as Number, step as String, msg as String) as Boolean {
            logger.error("Property 13 failed: seed " + seed + ", step " + step + ": " + msg);
            return false;
        }
    }

    (:test)
    function settingsDefaultsProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < SettingsDefaultsProp.ITERATIONS; it++) {
            var seed = SettingsDefaultsProp.SEED + it;
            var rng = new Prng(seed);
            var half = SettingsDefaultsProp.genNumber(rng, 1, 60);
            var periods = SettingsDefaultsProp.genNumber(rng, 1, 4);
            var pos = SettingsDefaultsProp.genNumber(rng, 0, 4);
            var score = SettingsDefaultsProp.genBool(rng);
            var remind = SettingsDefaultsProp.genBool(rng);
            var down = SettingsDefaultsProp.genBool(rng);
            var et = SettingsDefaultsProp.genNumber(rng, 1, 60);
            var ko = SettingsDefaultsProp.genBool(rng);

            var store = new MemoryStore();
            SettingsDefaultsProp.put(store, "halfLen", half);
            SettingsDefaultsProp.put(store, "numPeriods", periods);
            SettingsDefaultsProp.put(store, "position", pos);
            SettingsDefaultsProp.put(store, "scoreOn", score);
            SettingsDefaultsProp.put(store, "remindOff", remind);
            SettingsDefaultsProp.put(store, "clockDown", down);
            SettingsDefaultsProp.put(store, "etLen", et);
            SettingsDefaultsProp.put(store, "knockout", ko);

            var s = new SettingsModel(store);
            s.load();

            var exp = half.valid ? half.value as Number : 45;
            if (s.halfLength() != exp) {
                return SettingsDefaultsProp.fail(logger, seed, "halfLen",
                    "stored " + half.desc + " loaded " + s.halfLength() + " expected " + exp);
            }
            exp = periods.valid ? periods.value as Number : 2;
            if (s.numPeriods() != exp) {
                return SettingsDefaultsProp.fail(logger, seed, "numPeriods",
                    "stored " + periods.desc + " loaded " + s.numPeriods() + " expected " + exp);
            }
            exp = pos.valid ? pos.value as Number : 0;
            if (s.position() != exp) {
                return SettingsDefaultsProp.fail(logger, seed, "position",
                    "stored " + pos.desc + " loaded " + s.position() + " expected " + exp);
            }
            var expB = score.valid ? score.value as Boolean : true;
            if (s.scoreEnabled() != expB) {
                return SettingsDefaultsProp.fail(logger, seed, "scoreOn",
                    "stored " + score.desc + " loaded " + s.scoreEnabled() + " expected " + expB);
            }
            expB = remind.valid ? remind.value as Boolean : false;
            if (s.reminderDismissed() != expB) {
                return SettingsDefaultsProp.fail(logger, seed, "remindOff",
                    "stored " + remind.desc + " loaded " + s.reminderDismissed() + " expected " + expB);
            }
            expB = down.valid ? down.value as Boolean : true;   // count down by default
            if (s.clockDown() != expB) {
                return SettingsDefaultsProp.fail(logger, seed, "clockDown",
                    "stored " + down.desc + " loaded " + s.clockDown() + " expected " + expB);
            }
            exp = et.valid ? et.value as Number : 15;
            var capHalf = s.halfLength();
            var capped = exp > capHalf;
            if (capped) {
                exp = capHalf;
            }
            if (s.etLength() != exp) {
                return SettingsDefaultsProp.fail(logger, seed, "etLen",
                    "stored " + et.desc + " loaded " + s.etLength() + " expected " + exp);
            }
            expB = ko.valid ? ko.value as Boolean : false;
            if (s.knockout() != expB) {
                return SettingsDefaultsProp.fail(logger, seed, "knockout",
                    "stored " + ko.desc + " loaded " + s.knockout() + " expected " + expB);
            }
            // load() writes only the capped ET Length (once, when the cap
            // lowers it); every other stored value is left as it is.
            if (store.writeCount != (capped ? 1 : 0) || s.lastWriteFailed()) {
                return SettingsDefaultsProp.fail(logger, seed, "writes",
                    "load() wrote " + store.writeCount + " values, expected " + (capped ? 1 : 0));
            }
            if (capped && !(store.data.get("etLen") as Object).equals(exp)) {
                return SettingsDefaultsProp.fail(logger, seed, "etLen-stored",
                    "stored etLen " + store.data.get("etLen") + " expected the cap " + exp);
            }
        }
        return true;
    }
}
