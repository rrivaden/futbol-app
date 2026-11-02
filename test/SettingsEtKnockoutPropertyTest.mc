// Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
//
// For any valid values of every settings key (Half Length 1..60, Number of
// Periods, Position, score tracking, reminder dismissal, Count down, ET Length
// 5..30, Knockout), setting them on a SettingsModel backed by a MemoryStore and
// loading a new SettingsModel from the same store returns the same values. For
// any stored etLen that is missing, not a Number or outside 5..30, the loaded
// ET Length is 15; for any stored knockout that is missing or not a Boolean,
// Knockout is off. A rejected setEtLength(v) keeps the previous value and
// writes nothing. Setters follow the lastWriteFailed rule.
// Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.7, 3.8, 3.9, 3.10, 3.12
//
// Validity is decided by the generators, not by SettingsModel.valid*. Each
// iteration builds its own Prng from (base seed + iteration), so a failing seed
// replays with `new Prng(seed)`.
import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module SettingsEtKnockoutPropertyTests {
    (:test)
    module SettingsEtKnockoutProp {
        const ITERATIONS = 150;
        const SEED_ROUND_TRIP = 2100;
        const SEED_LOAD = 2200;
        const SEED_REJECT = 2300;
        const SEED_FAIL_WRITE = 2400;

        // A value setEtLength must reject: out of range, wrong type or null.
        function badEtLength(rng as Prng) as Object? {
            var n = rng.intIn(5, 30);
            var kind = rng.intIn(0, 8);
            if (kind == 0) {
                return 4;
            } else if (kind == 1) {
                return 31;
            } else if (kind == 2) {
                return 5 - rng.intIn(1, 100000);
            } else if (kind == 3) {
                return 30 + rng.intIn(1, 100000);
            } else if (kind == 4) {
                return n.toFloat();
            } else if (kind == 5) {
                return n.toDouble();
            } else if (kind == 6) {
                return n.toLong();
            } else if (kind == 7) {
                return n.toString();
            }
            return rng.bool() ? rng.bool() : null;
        }

        // A stored value load() must not accept as a Boolean.
        function badKnockout(rng as Prng) as Application.PropertyValueType {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 1);
            } else if (kind == 1) {
                return rng.bool() ? "true" : "false";
            } else if (kind == 2) {
                return rng.intIn(0, 1).toFloat();
            }
            return [true] as Array<Application.PropertyValueType>;
        }

        // [halfLen, numPeriods, position, scoreOn, remindOff, clockDown, etLen, knockout]
        function snapshot(m as SettingsModel) as Array {
            return [m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(),
                    m.reminderDismissed(), m.clockDown(), m.etLength(), m.knockout()];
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

        function fail(logger as Test.Logger, seed as Number, step as String, msg as String) as Boolean {
            logger.error("Property 1 failed: seed " + seed + ", step " + step + ": " + msg);
            return false;
        }

        function check(logger as Test.Logger, label as String, cond as Boolean) as Boolean {
            if (!cond) {
                logger.error(label);
            }
            return cond;
        }
    }

    // All keys take random valid values, with rejected setEtLength calls mixed in;
    // a fresh model loaded from the same store returns the same values.
    (:test)
    function settingsEtKnockoutRoundTripProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_ROUND_TRIP + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var m = new SettingsModel(store);
            m.load();

            var r = rng.intIn(0, 3);
            var et = r == 0 ? 5 : (r == 1 ? 30 : rng.intIn(5, 30));
            var exp = [rng.intIn(1, 60), rng.intIn(1, 4), rng.intIn(0, 4), rng.bool(),
                       rng.bool(), rng.bool(), et, rng.bool()];
            var ok = m.setHalfLength(exp[0]) && m.setNumPeriods(exp[1], 1) && m.setPosition(exp[2])
                && m.setScoreEnabled(exp[3] as Boolean) && m.setClockDown(exp[5] as Boolean)
                && m.setEtLength(exp[6]) && m.setKnockout(exp[7] as Boolean);
            if (exp[4] as Boolean) {
                m.dismissReminder();
            }
            if (!ok || m.lastWriteFailed()) {
                return SettingsEtKnockoutProp.fail(logger, seed, "set",
                    "a valid setter was rejected or failed for " + SettingsEtKnockoutProp.describe(exp));
            }
            // Rejected ET Length calls between the sets and the reload.
            var rejects = rng.intIn(0, 3);
            for (var k = 0; k < rejects; k++) {
                var bad = SettingsEtKnockoutProp.badEtLength(rng);
                if (m.setEtLength(bad)) {
                    return SettingsEtKnockoutProp.fail(logger, seed, "reject " + k,
                        "setEtLength(" + bad + ") accepted");
                }
            }
            if (!SettingsEtKnockoutProp.same(SettingsEtKnockoutProp.snapshot(m), exp)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "model",
                    SettingsEtKnockoutProp.describe(SettingsEtKnockoutProp.snapshot(m))
                    + " expected " + SettingsEtKnockoutProp.describe(exp));
            }
            var l = new SettingsModel(store);
            l.load();
            var got = SettingsEtKnockoutProp.snapshot(l);
            if (!SettingsEtKnockoutProp.same(got, exp)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "reload",
                    "loaded " + SettingsEtKnockoutProp.describe(got)
                    + " expected " + SettingsEtKnockoutProp.describe(exp));
            }
        }
        return true;
    }

    // Stored etLen missing / wrong type / out of range loads 15; stored knockout
    // missing / not a Boolean loads off; valid stored values are kept.
    (:test)
    function settingsEtKnockoutInvalidLoadProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_LOAD + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();

            var expEt = 15;
            var etDesc = "missing";
            var kind = rng.intIn(0, 2);
            if (kind == 0) {
                var n = rng.intIn(5, 30);
                store.data.put("etLen", n);
                expEt = n;
                etDesc = "Number " + n;
            } else if (kind == 1) {
                var bad = SettingsEtKnockoutProp.badEtLength(rng);
                if (bad != null) {
                    store.data.put("etLen", bad as Application.PropertyValueType);
                }
                etDesc = "bad " + bad;
            }

            var expKo = false;
            var koDesc = "missing";
            kind = rng.intIn(0, 2);
            if (kind == 0) {
                var b = rng.bool();
                store.data.put("knockout", b);
                expKo = b;
                koDesc = "Boolean " + b;
            } else if (kind == 1) {
                var bad = SettingsEtKnockoutProp.badKnockout(rng);
                store.data.put("knockout", bad);
                koDesc = "bad " + bad;
            }

            var s = new SettingsModel(store);
            s.load();
            if (s.etLength() != expEt) {
                return SettingsEtKnockoutProp.fail(logger, seed, "etLen",
                    "stored " + etDesc + " loaded " + s.etLength() + " expected " + expEt);
            }
            if (s.knockout() != expKo) {
                return SettingsEtKnockoutProp.fail(logger, seed, "knockout",
                    "stored " + koDesc + " loaded " + s.knockout() + " expected " + expKo);
            }
            if (store.writeCount != 0) {
                return SettingsEtKnockoutProp.fail(logger, seed, "no-write",
                    "load() wrote " + store.writeCount + " values");
            }
        }
        return true;
    }

    // A rejected setEtLength keeps the previous value, writes nothing and leaves
    // lastWriteFailed unchanged.
    (:test)
    function settingsEtKnockoutRejectedSetProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_REJECT + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var s = new SettingsModel(store);
            s.load();
            var prev = rng.intIn(5, 30);
            if (!s.setEtLength(prev)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "seed-set", "setEtLength(" + prev + ") rejected");
            }
            // Sometimes start from a failed write, so the flag must stay true.
            var failed = rng.bool();
            if (failed) {
                store.failWrites = true;
                s.setKnockout(rng.bool());
            }
            var writes = store.writeCount;
            var bad = SettingsEtKnockoutProp.badEtLength(rng);
            if (s.setEtLength(bad)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "reject", "setEtLength(" + bad + ") accepted");
            }
            if (s.etLength() != prev) {
                return SettingsEtKnockoutProp.fail(logger, seed, "keep",
                    "after setEtLength(" + bad + ") etLength " + s.etLength() + " expected " + prev);
            }
            if (store.writeCount != writes) {
                return SettingsEtKnockoutProp.fail(logger, seed, "no-write",
                    "setEtLength(" + bad + ") wrote " + (store.writeCount - writes) + " values");
            }
            if (s.lastWriteFailed() != failed) {
                return SettingsEtKnockoutProp.fail(logger, seed, "flag",
                    "lastWriteFailed " + s.lastWriteFailed() + " expected " + failed);
            }
            if (!(store.data.get("etLen") as Object).equals(prev)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "stored",
                    "stored etLen " + store.data.get("etLen") + " expected " + prev);
            }
        }
        return true;
    }

    // With failWrites on, valid setEtLength / setKnockout calls apply for this run,
    // return true, set lastWriteFailed and leave the stored values as they were.
    (:test)
    function settingsEtKnockoutWriteFailureProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_FAIL_WRITE + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var s = new SettingsModel(store);
            s.load();
            var oldEt = rng.intIn(5, 30);
            var oldKo = rng.bool();
            if (!(s.setEtLength(oldEt) && s.setKnockout(oldKo)) || s.lastWriteFailed()) {
                return SettingsEtKnockoutProp.fail(logger, seed, "seed-set", "seeding writes failed");
            }
            store.failWrites = true;
            var et = rng.intIn(5, 30);
            var ko = rng.bool();
            var writes = store.writeCount;
            if (!s.setEtLength(et) || s.etLength() != et || !s.lastWriteFailed()
                    || store.writeCount != writes + 1) {
                return SettingsEtKnockoutProp.fail(logger, seed, "etLen",
                    "failed write of " + et + ": etLength " + s.etLength() + " flag " + s.lastWriteFailed()
                    + " writes " + (store.writeCount - writes));
            }
            if (!s.setKnockout(ko) || s.knockout() != ko || !s.lastWriteFailed()
                    || store.writeCount != writes + 2) {
                return SettingsEtKnockoutProp.fail(logger, seed, "knockout",
                    "failed write of " + ko + ": knockout " + s.knockout() + " flag " + s.lastWriteFailed()
                    + " writes " + (store.writeCount - writes));
            }
            store.failWrites = false;
            var r = new SettingsModel(store);
            r.load();
            if (r.etLength() != oldEt || r.knockout() != oldKo) {
                return SettingsEtKnockoutProp.fail(logger, seed, "reload",
                    "loaded etLen " + r.etLength() + " knockout " + r.knockout()
                    + " expected " + oldEt + " " + oldKo);
            }
            // A later successful write clears the flag.
            if (!s.setKnockout(!ko) || s.lastWriteFailed()) {
                return SettingsEtKnockoutProp.fail(logger, seed, "clear", "successful write did not clear the flag");
            }
        }
        return true;
    }

    // Example: empty store gives ET Length 15 and Knockout off.
    (:test)
    function settingsEtKnockoutExampleDefaults(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = new SettingsModel(store);
        s.load();
        var ok = SettingsEtKnockoutProp.check(logger, "etLength " + s.etLength() + " != 15", s.etLength() == 15);
        ok = SettingsEtKnockoutProp.check(logger, "knockout should default to off", !s.knockout()) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "load() must not write", store.writeCount == 0) && ok;
        return ok;
    }

    // Example: boundaries 4, 5, 30, 31 for the setter and for load().
    (:test)
    function settingsEtKnockoutExampleBoundaries(logger as Test.Logger) as Boolean {
        var vals = [4, 5, 30, 31];
        var valid = [false, true, true, false];
        var ok = true;
        for (var i = 0; i < 4; i++) {
            var v = vals[i] as Number;
            var store = new MemoryStore();
            var s = new SettingsModel(store);
            s.load();
            s.setEtLength(20);
            var writes = store.writeCount;
            var accepted = s.setEtLength(v);
            var expEt = (valid[i] as Boolean) ? v : 20;
            ok = SettingsEtKnockoutProp.check(logger, "setEtLength(" + v + ") returned " + accepted,
                accepted == valid[i]) && ok;
            ok = SettingsEtKnockoutProp.check(logger, "after setEtLength(" + v + ") etLength " + s.etLength(),
                s.etLength() == expEt) && ok;
            ok = SettingsEtKnockoutProp.check(logger, "setEtLength(" + v + ") writes " + (store.writeCount - writes),
                store.writeCount - writes == ((valid[i] as Boolean) ? 1 : 0)) && ok;

            var st = new MemoryStore();
            st.data.put("etLen", v);
            var l = new SettingsModel(st);
            l.load();
            var expLoad = (valid[i] as Boolean) ? v : 15;
            ok = SettingsEtKnockoutProp.check(logger, "stored " + v + " loaded " + l.etLength(),
                l.etLength() == expLoad) && ok;
        }
        return ok;
    }

    // Example: 15.0 and "15" are rejected by the setter and by load().
    (:test)
    function settingsEtKnockoutExampleWrongTypes(logger as Test.Logger) as Boolean {
        var vals = [15.0, "15"] as Array<Application.PropertyValueType>;
        var ok = true;
        for (var i = 0; i < 2; i++) {
            var v = vals[i];
            var store = new MemoryStore();
            var s = new SettingsModel(store);
            s.load();
            s.setEtLength(20);
            var writes = store.writeCount;
            ok = SettingsEtKnockoutProp.check(logger, "setEtLength(" + v + ") accepted", !s.setEtLength(v)) && ok;
            ok = SettingsEtKnockoutProp.check(logger, "etLength " + s.etLength() + " != 20 after " + v,
                s.etLength() == 20) && ok;
            ok = SettingsEtKnockoutProp.check(logger, "setEtLength(" + v + ") wrote",
                store.writeCount == writes) && ok;

            var st = new MemoryStore();
            st.data.put("etLen", v);
            st.data.put("knockout", v);
            var l = new SettingsModel(st);
            l.load();
            ok = SettingsEtKnockoutProp.check(logger, "stored " + v + " loaded etLength " + l.etLength(),
                l.etLength() == 15) && ok;
            ok = SettingsEtKnockoutProp.check(logger, "stored " + v + " loaded knockout on", !l.knockout()) && ok;
        }
        return ok;
    }
}
