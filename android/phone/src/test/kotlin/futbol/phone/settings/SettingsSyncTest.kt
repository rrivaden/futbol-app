package futbol.phone.settings

import futbol.core.TimeSource
import futbol.core.settings.PendingSettings
import futbol.core.settings.SettingsPushCodec
import futbol.core.settings.SettingsReport
import futbol.phone.TestLogger
import futbol.phone.store.MemoryStoreIo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FakeSettingsData : SettingsDataPort {
    val puts = ArrayList<Pair<ByteArray, Long>>()
    var deletes = 0
    var item: ByteArray? = null
    var reachable = true
    override fun putPush(bytes: ByteArray, seq: Long) { puts += bytes to seq }
    override fun deletePush() { deletes++ }
    override fun readReport(): ByteArray? = item
    override fun watchReachable(): Boolean = reachable
}

class FakeTime(var now: Long = 0, var epoch: Long = 1_700_000_000_000) : TimeSource {
    override fun nowMs(): Long = now
    override fun epochMs(): Long = epoch
}

/** Task 6.30, plan D9: Settings_Push on the Companion. */
class SettingsSyncTest {
    private val io = MemoryStoreIo()
    private val data = FakeSettingsData()
    private val time = FakeTime()
    private val log = TestLogger()
    private fun sync() = SettingsSync(io, data, time, log)

    private fun report(appliedSeq: Long, half: Int = 40, et: Int = 10, pos: Int = 3): ByteArray =
        SettingsPushCodec.encodeReport(
            SettingsReport(appliedSeq, linkedMapOf("halfLen" to half, "numPeriods" to 2, "etLen" to et, "knockout" to true,
                "clockDown" to false, "position" to pos, "scoreOn" to true, "maxHr" to 190)),
        )

    private fun storedPush() = io.readBytes(SettingsSync.PUSH_FILE)?.let {
        (SettingsPushCodec.decodePush(it) as SettingsPushCodec.Decoded.Ok).msg
    }

    @Test
    fun firstEditCreatesPushSecondMergesAndBumpsSeq() {
        val s = sync()
        assertTrue(s.edit("halfLen", 30))
        assertEquals(time.epoch, storedPush()!!.seq)
        assertEquals(time.epoch, data.puts.last().second)
        time.epoch += 5_000
        assertTrue(s.edit("position", 2))
        val p = storedPush()!!
        assertEquals(time.epoch, p.seq)
        assertEquals(mapOf("halfLen" to 30, "position" to 2), p.values)
        assertEquals(2, data.puts.size)
        assertEquals(30, s.state().values["halfLen"])
    }

    @Test
    fun reportBelowSeqKeepsPushAtOrAboveDeletes() {
        val s = sync()
        s.edit("knockout", true)
        val seq = storedPush()!!.seq
        s.onReport(report(seq - 1))
        assertNotNull(storedPush())
        assertEquals(0, data.deletes)
        val st = s.onReport(report(seq))
        assertNull(storedPush())
        assertNull(st.pending)
        assertEquals(1, data.deletes)
    }

    @Test
    fun reportReplacesShownValues() {
        val st = sync().onReport(report(0))
        assertEquals(40, st.values["halfLen"])
        assertEquals(3, st.values["position"])
        assertEquals(190, st.values["maxHr"])
        assertEquals(false, st.values["clockDown"])
    }

    @Test
    fun noReportNotReachableShowsDefaultsAndNotConnected() {
        data.reachable = false
        val st = sync().refresh()
        assertTrue(st.notConnected)
        assertEquals(SettingsSync.DEFAULTS, st.values)
        assertTrue(sync().edit("scoreOn", false))
    }

    @Test
    fun halfLengthEditCapsEt() {
        val s = sync()
        s.onReport(report(0, half = 40, et = 20))
        s.edit("halfLen", 10)
        assertEquals(10, s.state().values["etLen"])
        assertEquals(10, storedPush()!!.values["etLen"])
        assertFalse(s.edit("etLen", 11))
    }

    @Test
    fun invalidReportIgnoredWithWarning() {
        val s = sync()
        val st = s.onReport("{\"schema\":2}".toByteArray())
        assertNull(st.report)
        assertTrue(log.lines.any { it.startsWith("W/") && it.contains("schema") })
        assertNull(io.readBytes(SettingsSync.REPORT_FILE))
    }

    @Test
    fun pushSurvivesProcessDeath() {
        sync().edit("halfLen", 25)
        val again = sync().state()
        assertEquals(25, again.values["halfLen"])
        assertNotNull(again.pending)
    }

    @Test
    fun dataItemWinsOverStoredReport() {
        sync().onReport(report(5, half = 20))
        data.item = report(0, half = 35)
        val st = sync().refresh()
        assertEquals(35, st.values["halfLen"])
        assertEquals(0L, st.report!!.appliedSeq)
        assertEquals(String(report(0, half = 35)), String(io.readBytes(SettingsSync.REPORT_FILE)!!))
    }

    @Test
    fun noDataItemFallsBackToStoredReport() {
        sync().onReport(report(5, half = 20))
        data.item = null
        val st = sync().refresh()
        assertEquals(20, st.values["halfLen"])
    }

    @Test
    fun pushOver1024BytesIsRefused() {
        // Mirrors iOS SettingsSyncTests.testPushOver1024BytesIsRefused.
        val s = sync()
        assertFalse(s.sendPush(ByteArray(1025), 1))
        assertEquals(0, data.puts.size)
        assertEquals(1, log.lines.count { it == "W/SettingsSync: push refused: size 1025" })
        assertTrue(s.sendPush(ByteArray(1024), 1))
        assertEquals(1, data.puts.size)
    }

    @Test
    fun worstCasePushFitsTheLimit() {
        // Every push key at its longest value (maxHr null = "null" is longer than 230) and the
        // longest seq: far below 1024 bytes, so a real edit never reaches the refusal.
        val s = sync()
        assertTrue(s.edit("halfLen", 60))
        assertTrue(s.edit("etLen", 60))
        for (k in listOf("knockout", "clockDown", "scoreOn")) assertTrue(s.edit(k, false))
        assertTrue(s.edit("position", 4))
        assertTrue(s.edit("maxHr", null))
        val p = storedPush()!!
        assertEquals(SettingsPushCodec.PUSH_KEYS.toSet(), p.values.keys)
        val worst = SettingsPushCodec.encodePush(futbol.core.settings.SettingsPush(Long.MAX_VALUE, p.values))
        assertTrue("worst case ${worst.size} bytes", worst.size <= 200)
        assertEquals(7, data.puts.size)
        assertTrue(log.lines.none { it.contains("push refused") })
    }

    @Test
    fun watchSideReportFromCoreMatches() {
        // The report the watch sends (PendingSettings.report) decodes into all 8 shown keys.
        val st = sync().onReport(SettingsPushCodec.encodeReport(SettingsReport(7, PendingSettings.Companion.report(
            futbol.core.SettingsModel(MemKv()), 7).values)))
        assertEquals(SettingsSync.DEFAULTS.keys, st.values.keys)
    }
}

private class MemKv : futbol.core.KeyValueStore {
    private val m = HashMap<String, futbol.core.Stored>()
    override fun get(key: String) = m[key]
    override fun set(key: String, value: futbol.core.Stored): Boolean { m[key] = value; return true }
}
