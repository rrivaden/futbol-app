// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsEtKnockoutPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/SettingsEtKnockoutPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
// Valid settings round-trip through the store; invalid ET Length / Knockout values are rejected
// (setters) or load as the default (store); a failed write keeps the value for self run and sets
// lastWriteFailed; ET Length is capped to the Half Length on set and on load (the load cap is the
// only write load makes).
// Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.7, 3.8, 3.9, 3.10, 3.12 (extra-time-and-penalties)
//
// Differences from Garmin: no remindOff (Garmin-only); the round-trip draws its flag to keep the
// sequence but does not set $0. The Monkey C Array knockout value has no `Stored` form; $0 is
// replaced by a Int64 beyond 32 bits.
final class SettingsEtKnockoutPropertyTests: XCTestCase {


    private func badEtLength(_ rng: Prng, _ max: Int) -> Any? {
        var n = rng.intIn(1, max)
        return { () in switch rng.intIn(0, 8) {
            case 0:
                return 0
            case 1:
                return max + 1
            case 2:
                return 1 - rng.intIn(1, 100000)
            case 3:
                return max + rng.intIn(1, 100000)
            case 4:
                return n.toFloat()
            case 5:
                return n.toDouble()
            case 6:
                return n.toLong()
            case 7:
                return n.description
            default:
                return ((rng.bool()) ? rng.bool() : nil)
        } }()
    }

    private func badKnockout(_ rng: Prng) -> Any { return { () in switch rng.intIn(0, 3) {
            case 0:
                return rng.intIn(0, 1)
            case 1:
                return ((rng.bool()) ? "true" : "false")
            case 2:
                return rng.intIn(0, 1).toFloat()
            default:
                return TWO_POW_32 + 1
        } }() }

    // halfLen, numPeriods, position, scoreOn, clockDown, etLen, knockout
    private func snapshot(_ m: SettingsModel) -> [Any] { return [m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.clockDown(), m.etLength(), m.knockout()] }

    private func bad(_ seed: Int, _ step: String, _ msg: String) -> Void { return fail("Property 1 failed: seed=\(ks(seed)) step=\(ks(step)): \(ks(msg))") }

    private func loop(_ base: Int, _ body: (Int) -> Void) {
        var runs = 0
        for itv in 0..<ITERATIONS {
            body(base + itv)
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }

        func testRoundTripProperty() { loop(SEED_ROUND_TRIP) { seed in
            var rng = Prng(seed)
            var store = FakeStore()
            var m = SettingsModel(store)
            m.load()
            var half = rng.intIn(1, 60)
            var r = rng.intIn(0, 3)
            var et = ((r == 0) ? 1 : ((r == 1) ? half : rng.intIn(1, half)))
            var numPeriods = rng.intIn(1, 4)
            var position = rng.intIn(0, 4)
            var scoreOn = rng.bool()
            rng.bool() // Garmin remindOff draw
            var clockDown = rng.bool()
            var knockout = rng.bool()
            var exp = [half, numPeriods, position, scoreOn, clockDown, et, knockout]
            var ok =
                m.setHalfLength(half) && m.setNumPeriods(numPeriods, 1) && m.setPosition(position) &&
                    m.setScoreEnabled(scoreOn) && m.setClockDown(clockDown) && m.setEtLength(et) && m.setKnockout(knockout)
            if !ok || m.lastWriteFailed() { bad(seed, "set", "a valid setter was rejected or failed for \(ks(exp))") }
            var rejects = rng.intIn(0, 3)
            for k in 0..<rejects {
                var b = badEtLength(rng, half)
                if m.setEtLength(b) { bad(seed, "reject \(ks(k))", "setEtLength(\(ks(describe(b)))) accepted") }
            }
            if snapshot(m) != exp { bad(seed, "model", "\(ks(snapshot(m))) expected \(ks(exp))") }
            var l = SettingsModel(store)
            l.load()
            if snapshot(l) != exp { bad(seed, "reload", "loaded \(ks(snapshot(l))) expected \(ks(exp))") }
        } }

        func testInvalidLoadProperty() { loop(SEED_LOAD) { seed in
            var rng = Prng(seed)
            var store = FakeStore()
            var expEt = 15
            var etDesc = "missing"
            var capped = false
            var kind = rng.intIn(0, 2)
            if (kind == 0) {
                var n = rng.intIn(1, 60)
                store.data["etLen"] = sInt(n)
                expEt = ((n < 45) ? n : 45)
                capped = n > 45
                etDesc = "Int \(ks(n))"
            } else if (kind == 1) {
                var b = badEtLength(rng, 60)
                store.put("etLen", b)
                etDesc = "bad \(ks(describe(b)))"
            }
            var expKo = false
            var koDesc = "missing"
            kind = rng.intIn(0, 2)
            if (kind == 0) {
                var b = rng.bool()
                store.data["knockout"] = Stored.bool(b)
                expKo = b
                koDesc = "Bool \(ks(b))"
            } else if (kind == 1) {
                var b = badKnockout(rng)
                store.put("knockout", b)
                koDesc = "bad \(ks(describe(b)))"
            }
            var s = SettingsModel(store)
            s.load()
            if s.etLength() != expEt { bad(seed, "etLen", "stored \(ks(etDesc)) loaded \(ks(s.etLength())) expected \(ks(expEt))") }
            if s.knockout() != expKo { bad(seed, "knockout", "stored \(ks(koDesc)) loaded \(ks(s.knockout())) expected \(ks(expKo))") }
            if store.writeCount != (((capped) ? 1 : 0)) { bad(seed, "writes", "stored \(ks(etDesc)): load() wrote \(ks(store.writeCount)) values") }
            if capped && store.data["etLen"] != sInt(45) { bad(seed, "stored", "stored \(ks(etDesc)): etLen now \(ks(store.data["etLen"])) expected 45") }
        } }

        func testRejectedSetProperty() { loop(SEED_REJECT) { seed in
            var rng = Prng(seed)
            var store = FakeStore()
            var s = SettingsModel(store)
            s.load()
            var prev = rng.intIn(1, 45)
            if !s.setEtLength(prev) { bad(seed, "seed-set", "setEtLength(\(ks(prev))) rejected") }
            var failed = rng.bool()
            if (failed) {
                store.failWrites = true
                s.setKnockout(rng.bool())
            }
            var writes = store.writeCount
            var b = badEtLength(rng, 45)
            if s.setEtLength(b) { bad(seed, "reject", "setEtLength(\(ks(describe(b)))) accepted") }
            if s.etLength() != prev { bad(seed, "keep", "after setEtLength(\(ks(describe(b)))) etLength \(ks(s.etLength())) expected \(ks(prev))") }
            if store.writeCount != writes { bad(seed, "no-write", "setEtLength(\(ks(describe(b)))) wrote \(ks(store.writeCount - writes)) values") }
            if s.lastWriteFailed() != failed { bad(seed, "flag", "lastWriteFailed \(ks(s.lastWriteFailed())) expected \(ks(failed))") }
            if store.data["etLen"] != sInt(prev) { bad(seed, "stored", "stored etLen \(ks(store.data["etLen"])) expected \(ks(prev))") }
        } }

        func testWriteFailureProperty() { loop(SEED_FAIL_WRITE) { seed in
            var rng = Prng(seed)
            var store = FakeStore()
            var s = SettingsModel(store)
            s.load()
            var oldEt = rng.intIn(1, 45)
            var oldKo = rng.bool()
            if !(s.setEtLength(oldEt) && s.setKnockout(oldKo)) || s.lastWriteFailed() { bad(seed, "seed-set", "seeding writes failed") }
            store.failWrites = true
            var et = rng.intIn(1, 45)
            var ko = rng.bool()
            var writes = store.writeCount
            if (!s.setEtLength(et) || s.etLength() != et || !s.lastWriteFailed() || store.writeCount != writes + 1) {
                bad(seed, "etLen", "failed write of \(ks(et)): etLength \(ks(s.etLength())) flag \(ks(s.lastWriteFailed())) writes \(ks(store.writeCount - writes))")
            }
            if (!s.setKnockout(ko) || s.knockout() != ko || !s.lastWriteFailed() || store.writeCount != writes + 2) {
                bad(seed, "knockout", "failed write of \(ks(ko)): knockout \(ks(s.knockout())) flag \(ks(s.lastWriteFailed())) writes \(ks(store.writeCount - writes))")
            }
            store.failWrites = false
            var r = SettingsModel(store)
            r.load()
            if (r.etLength() != oldEt || r.knockout() != oldKo) {
                bad(seed, "reload", "loaded etLen \(ks(r.etLength())) knockout \(ks(r.knockout())) expected \(ks(oldEt)) \(ks(oldKo))")
            }
            if !s.setKnockout(!ko) || s.lastWriteFailed() { bad(seed, "clear", "successful write did not clear the flag") }
        } }

        func testExampleDefaults() {
        var store = FakeStore()
        var s = SettingsModel(store)
        s.load()
        assertEquals(15, s.etLength())
        assertFalse(s.knockout(), "knockout should (default, off)")
        assertEquals(0, store.writeCount, "load() must not write")
    }

        func testExampleBoundaries() {
        var vals = [0, 1, 45, 46]
        var valid = [false, true, true, false]
        var loads = [15, 1, 45, 45]
        for i in 0..<4 {
            var v = vals[i]
            var store = FakeStore()
            var s = SettingsModel(store)
            s.load()
            s.setEtLength(20)
            var writes = store.writeCount
            var accepted = s.setEtLength(v)
            assertEquals(valid[i], accepted, "setEtLength(\(ks(v)))")
            assertEquals(((valid[i]) ? v : 20), s.etLength(), "after setEtLength(\(ks(v)))")
            assertEquals(((valid[i]) ? 1 : 0), store.writeCount - writes, "setEtLength(\(ks(v))) writes")
            var st = FakeStore()
            st.data["etLen"] = sInt(v)
            var l = SettingsModel(st)
            l.load()
            assertEquals(loads[i], l.etLength(), "stored \(ks(v)) loaded")
            assertEquals(((v == 46) ? 1 : 0), st.writeCount, "stored \(ks(v)): load() writes")
            assertEquals(sInt(((v == 46) ? 45 : v)), st.data["etLen"], "stored \(ks(v)): etLen now")
        }
    }

        func testExampleWrongTypes() {
        // 15.0 and "15" as on Garmin; plus a Int64 whose toInt() is 15 (Kotlin-only).
        for v in [15.0, "15", TWO_POW_32 + 15] {
            var store = FakeStore()
            var s = SettingsModel(store)
            s.load()
            s.setEtLength(20)
            var writes = store.writeCount
            assertFalse(s.setEtLength(v), "setEtLength(\(ks(describe(v)))) accepted")
            assertEquals(20, s.etLength(), "after \(ks(describe(v)))")
            assertEquals(writes, store.writeCount, "setEtLength(\(ks(describe(v)))) wrote")
            var st = FakeStore()
            st.put("etLen", v)
            st.put("knockout", v)
            var l = SettingsModel(st)
            l.load()
            assertEquals(15, l.etLength(), "stored \(ks(describe(v))) loaded etLength")
            assertFalse(l.knockout(), "stored \(ks(describe(v))) loaded knockout on")
        }
    }

        func testExampleHalfLengthMax() {
        var store = FakeStore()
        var s = SettingsModel(store)
        s.load()
        assertTrue(s.setHalfLength(10))
        assertEquals(10, s.etLength(), "etLength after Half Length 10")
        assertTrue(s.setEtLength(10))
        assertFalse(s.setEtLength(11))
        assertEquals(10, s.etLength())
        var st = FakeStore()
        st.data["halfLen"] = sInt(2)
        var l = SettingsModel(st)
        l.load()
        assertEquals(2, l.etLength(), "Half Length 2: etLength")
        assertEquals(1, st.writeCount, "load() writes")
        assertEquals(sInt(2), st.data["etLen"])
        assertFalse(l.lastWriteFailed(), "lastWriteFailed after a good cap write")
        assertFalse(l.setEtLength(3), "setEtLength(3) accepted with Half Length 2")
    }

        func testExampleRestartCap() {
        var st = FakeStore()
        st.data["etLen"] = sInt(15)
        st.data["halfLen"] = sInt(2)
        var s = SettingsModel(st)
        s.load()
        assertEquals(2, s.etLength())
        assertEquals(1, st.writeCount)
        assertEquals(sInt(2), st.data["etLen"])
        assertTrue(s.setHalfLength(45))
        assertEquals(2, s.etLength(), "after Half Length 45")
        var writes = st.writeCount
        var r = SettingsModel(st)
        r.load()
        assertEquals(45, r.halfLength())
        assertEquals(2, r.etLength())
        assertEquals(writes, st.writeCount, "reload writes")
    }

        func testHalfLengthClampProperty() { loop(SEED_CLAMP) { seed in
            var rng = Prng(seed)
            var store = FakeStore()
            var s = SettingsModel(store)
            s.load()
            var half = rng.intIn(1, 60)
            var et = rng.intIn(1, half)
            if (!(s.setHalfLength(half) && s.setEtLength(et)) || s.lastWriteFailed()) {
                bad(seed, "seed-set", "Half Length \(ks(half)) ET Length \(ks(et)) rejected or failed")
            }
            var newHalf = rng.intIn(1, 60)
            var expEt = ((et < newHalf) ? et : newHalf)
            var clamps = et > newHalf
            var failing = rng.intIn(0, 3) == 0
            store.failWrites = failing
            var writes = store.writeCount
            if !s.setHalfLength(newHalf) { bad(seed, "set", "setHalfLength(\(ks(newHalf))) rejected") }
            if (s.halfLength() != newHalf || s.etLength() != expEt) {
                bad(seed, "clamp", "et \(ks(et)), Half Length \(ks(half)) -> \(ks(newHalf)): halfLength \(ks(s.halfLength())) etLength \(ks(s.etLength())) expected \(ks(expEt))")
            }
            var expWrites = ((clamps) ? 2 : 1)
            if store.writeCount - writes != expWrites { bad(seed, "writes", "wrote \(ks(store.writeCount - writes)) values, expected \(ks(expWrites))") }
            if s.lastWriteFailed() != failing { bad(seed, "flag", "lastWriteFailed \(ks(s.lastWriteFailed())) expected \(ks(failing))") }
            store.failWrites = false
            var expStored = ((failing) ? et : expEt)
            if store.data["etLen"] != sInt(expStored) { bad(seed, "stored", "stored etLen \(ks(store.data["etLen"])) expected \(ks(expStored))") }
            if (!failing) {
                var l = SettingsModel(store)
                l.load()
                if (l.halfLength() != newHalf || l.etLength() != expEt) {
                    bad(seed, "reload", "loaded halfLength \(ks(l.halfLength())) etLength \(ks(l.etLength())) expected \(ks(newHalf)) \(ks(expEt))")
                }
            }
            if !s.setHalfLength(60) || s.etLength() != expEt { bad(seed, "raise", "after Half Length 60 etLength \(ks(s.etLength())) expected \(ks(expEt))") }
        } }

        func testLoadCapProperty() { loop(SEED_LOAD_CAP) { seed in
            var rng = Prng(seed)
            var store = FakeStore()
            var half = 45
            if (rng.intIn(0, 3) != 0) {
                half = rng.intIn(1, 60)
                store.data["halfLen"] = sInt(half)
            }
            var et = 15
            var stored: Int? = nil
            if (rng.intIn(0, 3) != 0) {
                et = rng.intIn(1, 60)
                stored = et
                store.data["etLen"] = sInt(et)
            }
            var exp = ((et < half) ? et : half)
            var caps = et > half
            var failing = rng.intIn(0, 4) == 0
            store.failWrites = failing
            var s = SettingsModel(store)
            s.load()
            if (s.halfLength() != half || s.etLength() != exp) {
                bad(seed, "load", "stored halfLen \(ks(half)) etLen \(ks(stored)): loaded \(ks(s.halfLength())) / \(ks(s.etLength())) expected \(ks(exp))")
            }
            var expWrites = ((caps) ? 1 : 0)
            if store.writeCount != expWrites { bad(seed, "writes", "stored halfLen \(ks(half)) etLen \(ks(stored)): load() wrote \(ks(store.writeCount)), expected \(ks(expWrites))") }
            if s.lastWriteFailed() != (caps && failing) { bad(seed, "flag", "lastWriteFailed \(ks(s.lastWriteFailed())) expected \(ks(caps && failing))") }
            var now = store.data["etLen"]
            var saved = caps && !failing
            var expNow = ((saved) ? sInt(exp) : stored.let_ { sInt($0) })
            if now != expNow { bad(seed, "stored", "stored halfLen \(ks(half)) etLen \(ks(stored)): stored etLen now \(ks(now)) expected \(ks(expNow))") }
            if (saved) {
                var r = SettingsModel(store)
                r.load()
                if r.etLength() != exp || store.writeCount != 1 { bad(seed, "reload", "reload gave etLen \(ks(r.etLength())) writes \(ks(store.writeCount))") }
            }
        } }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 150
private let SEED_ROUND_TRIP = 2100
private let SEED_LOAD = 2200
private let SEED_REJECT = 2300
private let SEED_FAIL_WRITE = 2400
private let SEED_CLAMP = 2500
private let SEED_LOAD_CAP = 2600

