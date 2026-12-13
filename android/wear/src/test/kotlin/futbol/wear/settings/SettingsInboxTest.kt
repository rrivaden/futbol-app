package futbol.wear.settings
import futbol.core.MatchState
import futbol.core.settings.SettingsPush
import futbol.core.settings.SettingsPushCodec
import futbol.core.settings.SettingsReport
import futbol.wear.ongoing.TestMatch
import futbol.wear.sync.SyncLog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
/** Fake Data Layer for the report put: records every report. */
class FakeSettingsPort : SettingsPort {
    val reports = mutableListOf<Pair<SettingsReport, Long>>()
    override fun reportPut(bytes: ByteArray, appliedSeq: Long) {
        val d = SettingsPushCodec.decodeReport(bytes) as SettingsPushCodec.Decoded.Ok
        reports += d.msg to appliedSeq
    }
    fun last() = reports.last().first
}
/** Task 6.29, design "Testing the decision 3 C features" (Settings_Push, Wear JVM). */
class SettingsInboxTest {
    @get:Rule val tmp = TemporaryFolder()
    private val log = SyncLog()
    private val m = TestMatch(clockDown = false, halfLen = 45)
    private val port = FakeSettingsPort()
    private var journalEmpty = true
    private lateinit var file: File
    private fun inbox(): SettingsInbox {
        if (!::file.isInitialized) file = File(tmp.root, PendingStore.FILE)
        return SettingsInbox(PendingStore(file, log), port, m.settings, { m.c.getState() }, { journalEmpty }, log)
    }
    private fun push(seq: Long, vararg kv: Pair<String, Any?>) = SettingsPushCodec.encodePush(SettingsPush(seq, linkedMapOf(*kv)))
    private fun startMatch() { m.c.onButton(); journalEmpty = false; assertEquals(MatchState.Id.PLAYING, m.c.getState()) }

    @Test fun pushWhileIdleIsAppliedAndReported() {
        val ib = inbox()
        assertTrue(ib.onPush(push(100, "halfLen" to 40, "maxHr" to 185)))
        assertEquals(40, m.settings.halfLength())
        assertEquals(185, m.settings.maxHr())
        assertNull(ib.pending())
        assertEquals(100L, ib.appliedSeq())
        val (r, seq) = port.reports.single()
        assertEquals(100L, seq)
        assertEquals(100L, r.appliedSeq)
        assertEquals(40, r.values["halfLen"])
        assertEquals(8, r.values.size)
    }

    @Test fun pushDuringMatchStaysPendingAndAppliesAfterDiscard() {
        val ib = inbox()
        startMatch()
        assertTrue(ib.onPush(push(100, "halfLen" to 30)))
        assertEquals(45, m.settings.halfLength())
        assertFalse(ib.applyPending())
        assertEquals(30, ib.pending()!!.values["halfLen"])
        endMatch(save = false)
        assertTrue(ib.applyPending())
        assertEquals(30, m.settings.halfLength())
        assertEquals(100L, port.last().appliedSeq)
    }

    @Test fun pushDuringMatchAppliesAfterSave() {
        val ib = inbox()
        startMatch()
        ib.onPush(push(100, "etLen" to 10))
        endMatch(save = true)
        assertTrue(ib.applyPending())
        assertEquals(10, m.settings.etLength())
    }

    @Test fun watchChangeAfterReceiptRemovesThatKeyAndReports() {
        val ib = inbox()
        startMatch()
        ib.onPush(push(100, "halfLen" to 30, "position" to 2))
        val before = port.reports.size
        assertTrue(m.c.applyHalfLength(35))
        ib.onWatchChange("halfLen")
        assertEquals(setOf("position"), ib.pending()!!.values.keys)
        assertEquals(before + 1, port.reports.size)
        assertEquals(35, port.last().values["halfLen"])
        endMatch(save = false)
        ib.applyPending()
        assertEquals(35, m.settings.halfLength())
        assertEquals(2, m.settings.position())
    }

    @Test fun reportNowSendsTheFullReport() {
        inbox().reportNow()
        val (r, seq) = port.reports.single()
        assertEquals(0L, seq)
        assertEquals(SettingsPushCodec.REPORT_KEYS.toSet(), r.values.keys)
    }

    @Test fun stalePushIsIgnored() {
        val ib = inbox()
        ib.onPush(push(100, "halfLen" to 40))
        val n = port.reports.size
        assertFalse(ib.onPush(push(100, "halfLen" to 20)))
        assertFalse(ib.onPush(push(50, "halfLen" to 20)))
        assertEquals(40, m.settings.halfLength())
        assertEquals(n, port.reports.size)
        assertNull(ib.pending())
    }

    @Test fun rejectedPushIsIgnoredWithTheRuleNamed() {
        val ib = inbox()
        assertFalse(ib.onPush("""{"schema":2,"kind":"push","seq":1,"values":{}}""".toByteArray()))
        assertFalse(ib.onPush(byteArrayOf(0xC3.toByte())))
        assertTrue(log.lines.any { it == "W SettingsInbox: push rejected: schema" })
        assertTrue(log.lines.any { it == "W SettingsInbox: push rejected: utf8" })
        assertTrue(port.reports.isEmpty())
    }

    @Test fun pendingSurvivesARestart() {
        startMatch()
        inbox().onPush(push(100, "halfLen" to 30))
        val again = inbox()
        assertEquals(SettingsPush(100, mapOf("halfLen" to 30)), again.pending())
        endMatch(save = false)
        assertTrue(again.applyPending())
        // applied state persists too: the same push is now stale
        assertFalse(inbox().onPush(push(100, "halfLen" to 30)))
        assertEquals(100L, inbox().appliedSeq())
    }

    @Test fun storeOnlyKeepsThePushForTheNextStart() {
        file = File(tmp.root, PendingStore.FILE)
        assertTrue(SettingsInbox.storeOnly(push(7, "scoreOn" to false), PendingStore(file, log), log))
        assertTrue(port.reports.isEmpty())
        val ib = inbox()
        assertTrue(ib.applyPending())
        assertFalse(m.settings.scoreEnabled())
        assertEquals(7L, port.last().appliedSeq)
    }

    /** Ends the Match through the Core (Save or Discard), which clears the journal. */
    private fun endMatch(save: Boolean) {
        val c = m.c
        if (c.getState() == MatchState.Id.PLAYING) c.onButton() // Sideline
        c.onStopTapped()
        c.onSummaryDone()
        assertEquals(MatchState.Id.SAVE_MENU, c.getState())
        assertTrue(if (save) c.onSaveChosen() else c.onDiscardConfirmed())
        assertEquals(MatchState.Id.PRE_MATCH, c.getState())
        journalEmpty = true
    }
}
