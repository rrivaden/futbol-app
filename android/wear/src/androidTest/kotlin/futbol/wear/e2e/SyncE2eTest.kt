package futbol.wear.e2e
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import android.os.SystemClock
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.Wearable
import java.util.concurrent.TimeUnit
import futbol.core.MatchState
import futbol.wear.Emu
import futbol.wear.MainActivity
import futbol.wear.demo.DemoMode
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import futbol.wear.sync.SyncWiring
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
/**
 * Watch steps of the paired-emulator sync end to end (task 6.7, design "Sync end to end"). The
 * host (`scripts/lib/android-sync.sh`, selection `sync`) runs each method with `am instrument`
 * and checks the phone and the outbox between the runs. Skipped unless the host passes
 * `-e futbolE2e 1`, so the connected runs (selection main or inproc) do not save Matches.
 *
 * - [saveDemoMatch]: a short Match (Half Length 1 in real time, two halves, Finished, Health
 *   Services synthetic data; not the debug demo ports, whose recorder writes no outbox record)
 *   saved through the real MatchService, Core, HsRecorder and Outbox; the save shows PreMatch, whose re-send trigger puts the record
 *   on the Data Layer. Waits until the put succeeded (state `sent`) or the ack already removed the
 *   record, and keeps a copy of the bytes in `files/e2e/` for [resendAcked].
 * - [resendAcked]: the lost-ack case: the acked record (from the copy) is written back as pending
 *   and re-put with the same id; passes when the phone's duplicate re-ack removes it again.
 * - [phoneConnected]: precondition: the paired phone is a connected node (S5), within 60 s.
 * - [phoneDisconnected]: the watch reports no connected node within 60 s (phone-off phase, after
 *   the host put the watch in airplane mode); a failed node query does not count as disconnected.
 * Result lines: `EMU RESULT sync.<key>=<value>` (ids and states only).
 */
@RunWith(AndroidJUnit4::class)
class SyncE2eTest {
    private val args = InstrumentationRegistry.getArguments()
    private val ctx = InstrumentationRegistry.getInstrumentation().targetContext
    private val outboxDir get() = File(ctx.filesDir, Outbox.DIR)
    private val copyDir get() = File(ctx.filesDir, "e2e")
    private fun ids(): Set<String> =
        outboxDir.listFiles().orEmpty().map { it.name }.filter { it.endsWith(".json") }.map { it.removeSuffix(".json") }.toSet()
    @Test fun phoneConnected() {
        assumeTrue("host-driven only (-e futbolE2e 1)", args.getString("futbolE2e") == "1")
        val nodes = Wearable.getNodeClient(ctx)
        val end = SystemClock.elapsedRealtime() + 60_000
        var n = 0
        while (SystemClock.elapsedRealtime() < end) {
            n = runCatching { Tasks.await(nodes.connectedNodes, 10, TimeUnit.SECONDS).size }.getOrDefault(0)
            if (n > 0) break
            SystemClock.sleep(2_000)
        }
        Emu.result("sync.nodes", n)
        assertTrue("no connected phone node within 60 s (pairing, S5)", n > 0)
    }
    @Test fun phoneDisconnected() {
        assumeTrue("host-driven only (-e futbolE2e 1)", args.getString("futbolE2e") == "1")
        val nodes = Wearable.getNodeClient(ctx)
        val end = SystemClock.elapsedRealtime() + 60_000
        var n = -1 // -1: query failed (unknown), not counted as disconnected
        while (SystemClock.elapsedRealtime() < end) {
            n = runCatching { Tasks.await(nodes.connectedNodes, 10, TimeUnit.SECONDS).size }.getOrDefault(-1)
            if (n == 0) break
            SystemClock.sleep(2_000)
        }
        Emu.result("sync.nodes", n)
        assertEquals("phone node still connected (or unknown) after 60 s of disconnect", 0, n)
    }
    @Test fun saveDemoMatch() {
        assumeTrue("host-driven only (-e futbolE2e 1)", args.getString("futbolE2e") == "1")
        Emu.grantAll()
        Emu.awaitNoService()
        val before = ids()
        // Real ports (Health Services synthetic data), as RealMatchTest: the debug demo ports'
        // DemoRecorder.save() writes no outbox record (request 20261213-194324-b3ca637c), only
        // HsRecorder.save() does. Half Length 1 in real time, about 2 min per Match.
        DemoMode.requested = false
        val scenario: ActivityScenario<MainActivity> = Emu.launch()
        val bound = Emu.bind()
        var settingsSaved = false
        try {
            val s = bound.service
            assertNull("demo ports in the sync end to end", DemoMode.current)
            assertTrue(Emu.waitFor(5_000) { s.state.value != null })
            Emu.saveSettings(s); settingsSaved = true
            Emu.onMain { s.controller.applyKnockout(false); s.controller.applyNumPeriods(2) }
            assertTrue("Half Length 1 not accepted", Emu.onMain { s.controller.applyHalfLength(1) })
            fun half() {
                val alerts = Emu.onMain { s.controller.alertCount() }
                val alerted = Emu.waitFor(Emu.onMain { s.controller.periodLengthMs() } + 30_000) {
                    s.controller.alertCount() > alerts
                }
                assertTrue("no end-of-half alert within Half Length + 30 s", alerted)
                Emu.onMain { s.controller.onEndHalfConfirmed() }
            }
            Emu.startThroughGate(s)
            half()
            assertEquals(MatchState.Id.HALFTIME, Emu.state(s))
            Emu.onMain { s.controller.onButton() }
            half()
            assertEquals(MatchState.Id.SUMMARY, Emu.state(s))
            Emu.onMain { s.controller.onSummaryDone() }
            var newId: String? = null
            var bytes: ByteArray? = null
            val saved = Emu.onMain {
                val ok = s.controller.onSaveChosen()
                // Read on main, before an ack (posted to main by the listener) can delete the record.
                newId = (ids() - before).singleOrNull()
                newId?.let { bytes = File(outboxDir, "$it.json").readBytes() }
                ok
            }
            assertTrue("Save failed", saved)
            assertEquals(MatchState.Id.PRE_MATCH, Emu.state(s))
            val id = newId
            assertNotNull("no new outbox record after Save", id)
            assertNotNull("record bytes not copied", bytes)
            copyDir.mkdirs()
            File(copyDir, "$id.json").writeBytes(bytes!!)
            Emu.result("sync.id", id)
            Emu.result("sync.bytes", bytes!!.size)
            val outbox = SyncWiring.outbox(ctx)
            // Put succeeded (sent) or already acked (record gone): the item is in the Data Layer's hands.
            val out = Emu.waitFor(30_000) { outbox.state(id!!).let { it == null || it == OutboxState.SENT } }
            Emu.result("sync.save_state", Emu.onMain { outbox.state(id!!) }?.word ?: "gone")
            assertTrue("record still pending 30 s after Save (no successful put)", out)
        } finally {
            runCatching { Emu.endAndDiscard(bound.service) }
            if (settingsSaved) runCatching { Emu.restoreSettings(bound.service) }
            bound.unbind()
            scenario.close()
        }
    }
    @Test fun resendAcked() {
        assumeTrue("host-driven only (-e futbolE2e 1)", args.getString("futbolE2e") == "1")
        val id = args.getString("futbolMatchId")
        assertTrue("bad futbolMatchId", id != null && Outbox.isValidId(id))
        val bytes = File(copyDir, "$id.json").takeIf { it.isFile }?.readBytes()
        assertNotNull("no copy of $id (run saveDemoMatch first)", bytes)
        val outbox = SyncWiring.outbox(ctx)
        assertEquals("record must be acked (gone) before the re-send", null, Emu.onMain { outbox.state(id!!) })
        assertTrue("outbox write failed", Emu.onMain { outbox.write(id!!, bytes!!, OutboxState.PENDING) })
        val started = Emu.onMain { SyncWiring.sync(ctx).resendPending() }
        Emu.result("sync.resend_started", started)
        assertTrue("re-send started no put", started >= 1)
        val acked = Emu.waitFor(90_000) { outbox.state(id!!) == null }
        Emu.result("sync.duplicate_ack", if (acked) "gone" else (Emu.onMain { outbox.state(id!!) }?.word ?: "gone"))
        assertTrue("duplicate not re-acked within 90 s", acked)
        File(copyDir, "$id.json").delete()
    }
}
