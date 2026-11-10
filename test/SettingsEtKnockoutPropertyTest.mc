// Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
//
// For any valid values of every settings key (Half Length 1..60, Number of
// Periods, Position, score tracking, reminder dismissal, Count down, ET Length
// 1..Half Length, Knockout), setting them on a SettingsModel backed by a
// MemoryStore and loading a new SettingsModel from the same store returns the
// same values. For any stored etLen that is missing, not a Number or outside
// 1..60, the loaded ET Length is 15; the loaded ET Length is then capped to the
// loaded Half Length; when the cap lowers it, load saves the capped value
// (exactly one write), otherwise load writes nothing. For any stored knockout
// that is missing or not a Boolean, Knockout is off. A rejected setEtLength(v)
// (v not a Number or outside 1..Half Length) keeps the previous value and
// writes nothing. A Half Length below the ET Length lowers the ET Length to it
// and saves it. Setters follow the lastWriteFailed rule.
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
        const SEED_CLAMP = 2500;
        const SEED_LOAD_CAP = 2600;

        // A value setEtLength must reject with Half Length max: out of range
        // (below 1 or above max), wrong type or null.
        function badEtLength(rng as Prng, max as Number) as Object? {
            var n = rng.intIn(1, max);
            var kind = rng.intIn(0, 8);
            if (kind == 0) {
                return 0;
            } else if (kind == 1) {
                return max + 1;
            } else if (kind == 2) {
                return 1 - rng.intIn(1, 100000);
            } else if (kind == 3) {
                return max + rng.intIn(1, 100000);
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

            var half = rng.intIn(1, 60);
            var r = rng.intIn(0, 3);
            var et = r == 0 ? 1 : (r == 1 ? half : rng.intIn(1, half));
            var exp = [half, rng.intIn(1, 4), rng.intIn(0, 4), rng.bool(),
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
                var bad = SettingsEtKnockoutProp.badEtLength(rng, half);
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

    // Stored etLen missing / wrong type / out of 1..60 loads 15; stored knockout
    // missing / not a Boolean loads off; valid stored values are kept (the
    // default Half Length 45 caps only values above 45).
    (:test)
    function settingsEtKnockoutInvalidLoadProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_LOAD + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();

            var expEt = 15;
            var etDesc = "missing";
            var capped = false;
            var kind = rng.intIn(0, 2);
            if (kind == 0) {
                var n = rng.intIn(1, 60);
                store.data.put("etLen", n);
                expEt = n < 45 ? n : 45;
                capped = n > 45;
                etDesc = "Number " + n;
            } else if (kind == 1) {
                var bad = SettingsEtKnockoutProp.badEtLength(rng, 60);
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
            // Only a valid stored value above the default Half Length 45 is
            // capped, and then saved (one write).
            if (store.writeCount != (capped ? 1 : 0)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "writes",
                    "stored " + etDesc + ": load() wrote " + store.writeCount + " values");
            }
            if (capped && !(store.data.get("etLen") as Object).equals(45)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "stored",
                    "stored " + etDesc + ": etLen now " + store.data.get("etLen") + " expected 45");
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
            var prev = rng.intIn(1, 45);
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
            var bad = SettingsEtKnockoutProp.badEtLength(rng, 45);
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
            var oldEt = rng.intIn(1, 45);
            var oldKo = rng.bool();
            if (!(s.setEtLength(oldEt) && s.setKnockout(oldKo)) || s.lastWriteFailed()) {
                return SettingsEtKnockoutProp.fail(logger, seed, "seed-set", "seeding writes failed");
            }
            store.failWrites = true;
            var et = rng.intIn(1, 45);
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

    // Example: boundaries 0, 1, 45, 46 for the setter (Half Length 45) and
    // for load() (46 is a valid stored value, capped to 45).
    (:test)
    function settingsEtKnockoutExampleBoundaries(logger as Test.Logger) as Boolean {
        var vals = [0, 1, 45, 46];
        var valid = [false, true, true, false];
        var loads = [15, 1, 45, 45];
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
            var expLoad = loads[i] as Number;
            ok = SettingsEtKnockoutProp.check(logger, "stored " + v + " loaded " + l.etLength(),
                l.etLength() == expLoad) && ok;
            // Only 46 is capped, so only it is saved (as 45).
            var expW = v == 46 ? 1 : 0;
            ok = SettingsEtKnockoutProp.check(logger, "stored " + v + ": load() wrote " + st.writeCount,
                st.writeCount == expW) && ok;
            ok = SettingsEtKnockoutProp.check(logger, "stored " + v + ": etLen now " + st.data.get("etLen"),
                (st.data.get("etLen") as Object).equals(v == 46 ? 45 : v)) && ok;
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

    // Example: with Half Length 10, setEtLength(10) is accepted and 11 is
    // rejected; with Half Length 2, the default 15 is capped to 2 and saved.
    (:test)
    function settingsEtKnockoutExampleHalfLengthMax(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = new SettingsModel(store);
        s.load();
        var ok = SettingsEtKnockoutProp.check(logger, "setHalfLength(10) rejected", s.setHalfLength(10));
        ok = SettingsEtKnockoutProp.check(logger, "etLength " + s.etLength() + " != 10 after Half Length 10",
            s.etLength() == 10) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "setEtLength(10) rejected", s.setEtLength(10)) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "setEtLength(11) accepted", !s.setEtLength(11)) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "etLength " + s.etLength() + " != 10 after 11",
            s.etLength() == 10) && ok;

        var st = new MemoryStore();
        st.data.put("halfLen", 2);
        var l = new SettingsModel(st);
        l.load();
        ok = SettingsEtKnockoutProp.check(logger, "Half Length 2: etLength " + l.etLength() + " != 2",
            l.etLength() == 2) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "load() wrote " + st.writeCount + " values, expected 1",
            st.writeCount == 1) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "stored etLen " + st.data.get("etLen") + " != 2",
            (st.data.get("etLen") as Object).equals(2)) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "lastWriteFailed after a good cap write", !l.lastWriteFailed()) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "setEtLength(3) accepted with Half Length 2",
            !l.setEtLength(3)) && ok;
        return ok;
    }

    // Example (restart): stored ET Length 15 and Half Length 2. load gives 2
    // and stores 2; a later setHalfLength(45) leaves ET Length at 2 and a
    // reload still gives 2 with no write.
    (:test)
    function settingsEtKnockoutExampleRestartCap(logger as Test.Logger) as Boolean {
        var st = new MemoryStore();
        st.data.put("etLen", 15);
        st.data.put("halfLen", 2);
        var s = new SettingsModel(st);
        s.load();
        var ok = SettingsEtKnockoutProp.check(logger, "load: etLength " + s.etLength() + " != 2",
            s.etLength() == 2);
        ok = SettingsEtKnockoutProp.check(logger, "load: wrote " + st.writeCount + " values, expected 1",
            st.writeCount == 1) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "load: stored etLen " + st.data.get("etLen") + " != 2",
            (st.data.get("etLen") as Object).equals(2)) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "setHalfLength(45) rejected", s.setHalfLength(45)) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "after Half Length 45: etLength " + s.etLength() + " != 2",
            s.etLength() == 2) && ok;
        var writes = st.writeCount;
        var r = new SettingsModel(st);
        r.load();
        ok = SettingsEtKnockoutProp.check(logger, "reload: halfLength " + r.halfLength() + " != 45",
            r.halfLength() == 45) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "reload: etLength " + r.etLength() + " != 2",
            r.etLength() == 2) && ok;
        ok = SettingsEtKnockoutProp.check(logger, "reload wrote " + (st.writeCount - writes) + " values",
            st.writeCount == writes) && ok;
        return ok;
    }

    // A Half Length below the ET Length lowers the ET Length to it and saves it
    // (two writes); a Half Length at or above it leaves the ET Length alone
    // (one write). A failed write of either value sets lastWriteFailed. A fresh
    // model loaded from the store gets the same values.
    (:test)
    function settingsEtKnockoutHalfLengthClampProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_CLAMP + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var s = new SettingsModel(store);
            s.load();
            var half = rng.intIn(1, 60);
            var et = rng.intIn(1, half);
            if (!(s.setHalfLength(half) && s.setEtLength(et)) || s.lastWriteFailed()) {
                return SettingsEtKnockoutProp.fail(logger, seed, "seed-set",
                    "Half Length " + half + " ET Length " + et + " rejected or failed");
            }
            var newHalf = rng.intIn(1, 60);
            var expEt = et < newHalf ? et : newHalf;
            var clamps = et > newHalf;
            var failing = rng.intIn(0, 3) == 0;
            store.failWrites = failing;
            var writes = store.writeCount;
            if (!s.setHalfLength(newHalf)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "set", "setHalfLength(" + newHalf + ") rejected");
            }
            if (s.halfLength() != newHalf || s.etLength() != expEt) {
                return SettingsEtKnockoutProp.fail(logger, seed, "clamp",
                    "et " + et + ", Half Length " + half + " -> " + newHalf + ": halfLength " + s.halfLength()
                    + " etLength " + s.etLength() + " expected " + expEt);
            }
            var expWrites = clamps ? 2 : 1;
            if (store.writeCount - writes != expWrites) {
                return SettingsEtKnockoutProp.fail(logger, seed, "writes",
                    "wrote " + (store.writeCount - writes) + " values, expected " + expWrites);
            }
            if (s.lastWriteFailed() != failing) {
                return SettingsEtKnockoutProp.fail(logger, seed, "flag",
                    "lastWriteFailed " + s.lastWriteFailed() + " expected " + failing);
            }
            store.failWrites = false;
            var expStored = failing ? et : expEt;
            if (!(store.data.get("etLen") as Object).equals(expStored)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "stored",
                    "stored etLen " + store.data.get("etLen") + " expected " + expStored);
            }
            if (!failing) {
                var l = new SettingsModel(store);
                l.load();
                if (l.halfLength() != newHalf || l.etLength() != expEt) {
                    return SettingsEtKnockoutProp.fail(logger, seed, "reload",
                        "loaded halfLength " + l.halfLength() + " etLength " + l.etLength()
                        + " expected " + newHalf + " " + expEt);
                }
            }
            // Raising the Half Length again does not raise the ET Length.
            if (!s.setHalfLength(60) || s.etLength() != expEt) {
                return SettingsEtKnockoutProp.fail(logger, seed, "raise",
                    "after Half Length 60 etLength " + s.etLength() + " expected " + expEt);
            }
        }
        return true;
    }

    // load() caps the ET Length (stored or default 15) to the loaded Half
    // Length (stored or default 45). When the cap lowers it, load writes etLen
    // once with the capped value; otherwise it writes nothing and the stored
    // etLen is unchanged. A failed cap write keeps the capped value in memory,
    // sets lastWriteFailed and leaves the store as it was.
    (:test)
    function settingsEtKnockoutLoadCapProperty(logger as Test.Logger) as Boolean {
        // Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
        for (var it = 0; it < SettingsEtKnockoutProp.ITERATIONS; it++) {
            var seed = SettingsEtKnockoutProp.SEED_LOAD_CAP + it;
            var rng = new Prng(seed);
            var store = new MemoryStore();
            var half = 45;
            if (rng.intIn(0, 3) != 0) {
                half = rng.intIn(1, 60);
                store.data.put("halfLen", half);
            }
            var et = 15;
            var stored = null;
            if (rng.intIn(0, 3) != 0) {
                et = rng.intIn(1, 60);
                stored = et;
                store.data.put("etLen", et);
            }
            var exp = et < half ? et : half;
            var caps = et > half;
            var failing = rng.intIn(0, 4) == 0;
            store.failWrites = failing;
            var s = new SettingsModel(store);
            s.load();
            if (s.halfLength() != half || s.etLength() != exp) {
                return SettingsEtKnockoutProp.fail(logger, seed, "load",
                    "stored halfLen " + half + " etLen " + stored + ": loaded " + s.halfLength() + " / "
                    + s.etLength() + " expected " + exp);
            }
            var expWrites = caps ? 1 : 0;
            if (store.writeCount != expWrites) {
                return SettingsEtKnockoutProp.fail(logger, seed, "writes",
                    "stored halfLen " + half + " etLen " + stored + ": load() wrote " + store.writeCount
                    + " values, expected " + expWrites);
            }
            if (s.lastWriteFailed() != (caps && failing)) {
                return SettingsEtKnockoutProp.fail(logger, seed, "flag",
                    "lastWriteFailed " + s.lastWriteFailed() + " expected " + (caps && failing));
            }
            var now = store.data.get("etLen");
            var saved = caps && !failing;
            if (saved ? !(now as Object).equals(exp)
                    : (stored == null ? now != null : !(now as Object).equals(stored))) {
                return SettingsEtKnockoutProp.fail(logger, seed, "stored",
                    "stored halfLen " + half + " etLen " + stored + ": stored etLen now " + now
                    + (saved ? " expected " + exp : " expected unchanged"));
            }
            // A reload from a store that now holds the cap writes nothing.
            if (saved) {
                var r = new SettingsModel(store);
                r.load();
                if (r.etLength() != exp || store.writeCount != 1) {
                    return SettingsEtKnockoutProp.fail(logger, seed, "reload",
                        "reload gave etLen " + r.etLength() + " writes " + store.writeCount);
                }
            }
        }
        return true;
    }
}
