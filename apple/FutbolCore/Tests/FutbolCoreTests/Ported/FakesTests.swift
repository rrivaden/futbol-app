// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/testfakes/FakesTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/FakesTest.mc, re-expressed on the MatchFacts history, plus the new
// fakes (epochMs, FakeJournal, FakeLogger, sideline cue counts).
final class FakesTests: XCTestCase {
    private lazy var facts = { [self] (period: Int, stoppageSec: Int) in MatchFacts(
        period, stoppageSec, 0, 0, 0, 0, 45, 2, 3, nil, nil, nil, nil, nil,
    ) }

        func testMetricsTimerAdvancesOnlyWhileRecorderStarted() {
        var time = FakeTime(1000)
        var rec = FakeRecorder(time)
        var met = FakeMetrics(rec)
        assertEquals(Int64(0), met.read().timerTimeMs)
        assertNull(met.read().elapsedTimeMs)
        assertTrue(rec.create(FieldSpec(scoreFields: true, knockoutFields: false)))
        time.advance(5000)   // created, not started
        rec.start()
        time.advance(10000)  // started: +10 s
        rec.stop()
        time.advance(7000)   // paused
        rec.start()
        time.advance(3000)   // started: +3 s
        var s = met.read()
        assertEquals(Int64(13000), s.timerTimeMs)
        assertEquals(Int64(25000), s.elapsedTimeMs)  // counted from create(), pauses included
        rec.stop()
        time.advance(60000)
        assertEquals(Int64(13000), met.read().timerTimeMs)
        assertEquals(4, met.readCount)
    }

        func testMetricsNullInfoGivesAllNullSnapshot() {
        var time = FakeTime(0)
        var rec = FakeRecorder(time)
        rec.create(FieldSpec(false, false))
        var met = FakeMetrics(rec)
        met.hr = 150
        met.distanceM = 12.5
        met.gps = GpsQuality.ok
        met.nullInfo = true
        assertEquals(MetricsSnapshot(), met.read())
        assertEquals(GpsQuality.none, met.read().gps)
    }

        func testRecorderLogsLifecycleAndFactsHistory() {
        var rec = FakeRecorder(FakeTime(0))
        rec.create(FieldSpec(scoreFields: false, knockoutFields: false))
        rec.start()
        rec.updateFacts(facts(1, 120))
        rec.addLap()
        rec.stop()
        rec.updateFacts(facts(2, 65))
        assertTrue(rec.save())
        assertEquals(["create", "start", "addLap", "stop", "save"], rec.calls)
        assertEquals(2, rec.updateFactsCount)
        assertEquals(facts(2, 65), rec.facts)
        assertEquals([facts(1, 120), facts(2, 65)], rec.factsAtLapClose)
        assertEquals(FieldSpec(false, false), rec.createdFields)
        assertFalse(rec.isRecording())
        assertTrue(rec.saved)
        assertFalse(rec.started)
    }

        func testRecorderFailedSaveClosesNoLap() {
        var rec = FakeRecorder(FakeTime(0))
        rec.create(FieldSpec(true, true))
        rec.updateFacts(facts(1, 0))
        rec.failSave = true
        assertFalse(rec.save())
        assertTrue(rec.factsAtLapClose.isEmpty)
        assertTrue(rec.isRecording())
    }

        func testRecorderConfigurableFailures() {
        var rec = FakeRecorder(FakeTime(0))
        rec.failCreate = true
        assertFalse(rec.create(FieldSpec(true, false)))
        assertFalse(rec.isRecording())
        rec.failCreate = false
        rec.create(FieldSpec(true, false))
        rec.failSave = true
        rec.failDiscard = true
        assertFalse(rec.save())
        assertFalse(rec.discard())
        assertTrue(rec.isRecording())
        rec.failDiscard = false
        assertTrue(rec.discard())
        assertTrue(rec.discarded)
        assertFalse(rec.isRecording())
        assertEquals(2, rec.count("discard"))
    }

        func testStoreWriteFailureAndReadThrow() {
        var store = FakeStore()
        assertTrue(store.set("halfLen", sInt(30)))
        assertEquals(sInt(30), store.get("halfLen"))
        store.failWrites = true
        assertFalse(store.set("halfLen", sInt(40)))
        assertEquals(sInt(30), store.get("halfLen"))
        assertNull(store.get("missing"))
        assertEquals(2, store.writeCount)
        store.data["etLen"] = Stored.long(Int64(4294967326))
        assertEquals(Stored.long(Int64(4294967326)), store.get("etLen"))
        store.throwOnRead = true
        assertNull(store.get("halfLen")) // Swift store: an unreadable store returns nil (design "Ports")
    }

        func testGpsAlertsAndTimeCount() {
        var gps = FakeGps()
        var alr = FakeAlerts()
        gps.enable()
        gps.enable()
        gps.disable()
        alr.endOfHalf()
        alr.goalTick()
        alr.goalTick()
        alr.shootoutDecided()
        alr.sideline(true)
        alr.sideline(true)
        alr.sideline(false)
        var tm = FakeTime(0)
        tm.advance(250)
        assertFalse(gps.enabled)
        assertEquals(2, gps.enableCalls)
        assertEquals(1, gps.disableCalls)
        assertEquals(1, alr.endOfHalfCount)
        assertEquals(2, alr.goalTickCount)
        assertEquals(1, alr.shootoutDecidedCount)
        assertEquals(2, alr.sidelineOnCount)
        assertEquals(1, alr.sidelineOffCount)
        assertEquals(Int64(250), tm.nowMs())
        assertEquals(FakeTime.epochBaseMs + 250, tm.epochMs())
    }

        func testJournalAndLogger() {
        var j = FakeJournal()
        var e1 = JournalEntry(t: 1000, op: "button")
        assertTrue(j.append(e1))
        j.failAppend = true
        assertFalse(j.append(JournalEntry(t: 2000, op: "tick")))
        assertEquals([e1], j.readAll())
        j.unreadable = true
        assertNull(j.readAll())
        j.unreadable = false
        j.clear()
        assertEquals([], j.readAll())
        assertEquals(2, j.appendCount)
        assertEquals(1, j.clearCount)

        var log = FakeLogger()
        log.e("Ctl", "boom")
        log.w("Ctl", "odd")
        log.i("Ctl", "info")
        log.d("Ctl", "dbg")
        log.e("Rec", "again")
        assertEquals(["E/Ctl: boom", "W/Ctl: odd", "I/Ctl: info", "D/Ctl: dbg", "E/Rec: again"], log.lines)
        assertEquals(2, log.count("E"))
    }
}
