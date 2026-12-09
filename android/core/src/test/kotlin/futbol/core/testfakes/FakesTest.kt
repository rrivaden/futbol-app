package futbol.core.testfakes

import futbol.core.FieldSpec
import futbol.core.GpsQuality
import futbol.core.MatchFacts
import futbol.core.MetricsSnapshot
import futbol.core.Stored
import futbol.core.journal.JournalEntry
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Port of garmin/test/FakesTest.mc, re-expressed on the MatchFacts history, plus the new
// fakes (epochMs, FakeJournal, FakeLogger, sideline cue counts).
class FakesTest {
    private fun facts(period: Int, stoppageSec: Int) = MatchFacts(
        period, stoppageSec, 0, 0, 0, 0, 45, 2, 3, null, null, null, null, null,
    )

    @Test
    fun metricsTimerAdvancesOnlyWhileRecorderStarted() {
        val time = FakeTime(1000)
        val rec = FakeRecorder(time)
        val met = FakeMetrics(rec)
        assertEquals(0L, met.read().timerTimeMs)
        assertNull(met.read().elapsedTimeMs)
        assertTrue(rec.create(FieldSpec(scoreFields = true, knockoutFields = false)))
        time.advance(5000)   // created, not started
        rec.start()
        time.advance(10000)  // started: +10 s
        rec.stop()
        time.advance(7000)   // paused
        rec.start()
        time.advance(3000)   // started: +3 s
        val s = met.read()
        assertEquals(13000L, s.timerTimeMs)
        assertEquals(25000L, s.elapsedTimeMs)  // counted from create(), pauses included
        rec.stop()
        time.advance(60000)
        assertEquals(13000L, met.read().timerTimeMs)
        assertEquals(4, met.readCount)
    }

    @Test
    fun metricsNullInfoGivesAllNullSnapshot() {
        val time = FakeTime(0)
        val rec = FakeRecorder(time)
        rec.create(FieldSpec(false, false))
        val met = FakeMetrics(rec)
        met.hr = 150
        met.distanceM = 12.5
        met.gps = GpsQuality.OK
        met.nullInfo = true
        assertEquals(MetricsSnapshot(), met.read())
        assertEquals(GpsQuality.NONE, met.read().gps)
    }

    @Test
    fun recorderLogsLifecycleAndFactsHistory() {
        val rec = FakeRecorder(FakeTime(0))
        rec.create(FieldSpec(scoreFields = false, knockoutFields = false))
        rec.start()
        rec.updateFacts(facts(1, 120))
        rec.addLap()
        rec.stop()
        rec.updateFacts(facts(2, 65))
        assertTrue(rec.save())
        assertEquals(listOf("create", "start", "addLap", "stop", "save"), rec.calls)
        assertEquals(2, rec.updateFactsCount)
        assertEquals(facts(2, 65), rec.facts)
        assertEquals(listOf<MatchFacts?>(facts(1, 120), facts(2, 65)), rec.factsAtLapClose)
        assertEquals(FieldSpec(false, false), rec.createdFields)
        assertFalse(rec.isRecording())
        assertTrue(rec.saved)
        assertFalse(rec.started)
    }

    @Test
    fun recorderFailedSaveClosesNoLap() {
        val rec = FakeRecorder(FakeTime(0))
        rec.create(FieldSpec(true, true))
        rec.updateFacts(facts(1, 0))
        rec.failSave = true
        assertFalse(rec.save())
        assertTrue(rec.factsAtLapClose.isEmpty())
        assertTrue(rec.isRecording())
    }

    @Test
    fun recorderConfigurableFailures() {
        val rec = FakeRecorder(FakeTime(0))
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

    @Test
    fun storeWriteFailureAndReadThrow() {
        val store = FakeStore()
        assertTrue(store.set("halfLen", Stored.Int(30)))
        assertEquals(Stored.Int(30), store.get("halfLen"))
        store.failWrites = true
        assertFalse(store.set("halfLen", Stored.Int(40)))
        assertEquals(Stored.Int(30), store.get("halfLen"))
        assertNull(store.get("missing"))
        assertEquals(2, store.writeCount)
        store.data["etLen"] = Stored.Long(4294967326L)
        assertEquals(Stored.Long(4294967326L), store.get("etLen"))
        store.throwOnRead = true
        assertFailsWith<IllegalStateException> { store.get("halfLen") }
    }

    @Test
    fun gpsAlertsAndTimeCount() {
        val gps = FakeGps()
        val alr = FakeAlerts()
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
        val tm = FakeTime(0, epochAtStartMs = 5_000L)
        tm.advance(250)
        assertFalse(gps.enabled)
        assertEquals(2, gps.enableCalls)
        assertEquals(1, gps.disableCalls)
        assertEquals(1, alr.endOfHalfCount)
        assertEquals(2, alr.goalTickCount)
        assertEquals(1, alr.shootoutDecidedCount)
        assertEquals(2, alr.sidelineOnCount)
        assertEquals(1, alr.sidelineOffCount)
        assertEquals(250L, tm.nowMs())
        assertEquals(5_250L, tm.epochMs())
    }

    @Test
    fun journalAndLogger() {
        val j = FakeJournal()
        val e1 = JournalEntry(t = 1000, op = "button")
        assertTrue(j.append(e1))
        j.failAppend = true
        assertFalse(j.append(JournalEntry(t = 2000, op = "tick")))
        assertEquals(listOf(e1), j.readAll())
        j.unreadable = true
        assertNull(j.readAll())
        j.unreadable = false
        j.clear()
        assertEquals(emptyList<JournalEntry>(), j.readAll())
        assertEquals(2, j.appendCount)
        assertEquals(1, j.clearCount)

        val log = FakeLogger()
        log.e("Ctl", "boom")
        log.w("Ctl", "odd")
        log.i("Ctl", "info")
        log.d("Ctl", "dbg")
        log.e("Rec", "again")
        assertEquals(listOf("E/Ctl: boom", "W/Ctl: odd", "I/Ctl: info", "D/Ctl: dbg", "E/Rec: again"), log.lines)
        assertEquals(2, log.count('E'))
    }
}
