package futbol.wear

import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import futbol.core.MatchState
import futbol.wear.platform.AndroidLogger
import futbol.wear.demo.DemoMode
import futbol.wear.journal.FileJournal
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Real-time 2 × 10 min Match with Health Services synthetic data (task 5.12/5.13, Requirement
 * 16.2; cannot be shortened). Half Length 10; the half-time and full-time prompts are answered
 * at once; Save. Asserts clock progress, the end-of-half alert at 10:00 of each half, the record
 * in the outbox (pending, or sent if the Data Layer took it) and the journal cleared. Runs only
 * in the `real-match` selection of `scripts/android.sh emu-test` (about 1215 s).
 */
@RunWith(AndroidJUnit4::class)
class RealMatchTest {
    private lateinit var scenario: ActivityScenario<MainActivity>
    private lateinit var bound: Emu.Bound
    private val s get() = bound.service

    @Before fun setUp() {
        Emu.grantAll()
        Emu.awaitNoService()
        DemoMode.requested = false
        scenario = Emu.launch()
        bound = Emu.bind()
        assertNull("demo ports in a real Match test", DemoMode.current)
        Emu.saveSettings(s)
        assertTrue(Emu.onMain { s.controller.applyHalfLength(HALF_MIN) })
    }

    @After fun tearDown() {
        runCatching { Emu.endAndDiscard(s) }
        Emu.restoreSettings(s)
        bound.unbind()
        scenario.close()
    }

    /** Plays one half in real time: clock progress every minute, alert at 10:00, End half. */
    private fun half(n: Int) {
        val before = Emu.onMain { s.controller.alertCount() }
        val start = SystemClock.elapsedRealtime()
        var lastClock = -1L
        while (Emu.onMain { s.controller.alertCount() } == before) {
            assertTrue("half $n: no end-of-half alert after ${HALF_MIN} min + 30 s",
                SystemClock.elapsedRealtime() - start < HALF_MIN * 60_000L + 30_000)
            SystemClock.sleep(60_000)
            val clock = Emu.onMain { s.controller.clockMs() }
            assertTrue("half $n: clock stuck at $clock ms", clock > lastClock)
            lastClock = clock
            Emu.note("half $n clock ${clock / 1000} s")
        }
        val clock = Emu.onMain { s.controller.clockMs() }
        assertTrue("half $n: alert before 10:00 ($clock ms)", clock >= HALF_MIN * 60_000L)
        Emu.result("real.half$n.alert_at_s", clock / 1000)
        Emu.onMain { s.controller.onEndHalfConfirmed() }
    }

    @Test fun twoHalvesOfTenMinutes() {
        Emu.startThroughGate(s)
        half(1)
        assertEquals(MatchState.Id.HALFTIME, Emu.state(s))
        Emu.onMain { s.controller.onButton() }
        assertEquals(MatchState.Id.PLAYING, Emu.state(s))
        half(2)
        assertEquals(MatchState.Id.SUMMARY, Emu.state(s))
        assertEquals(MatchState.EndReason.FINISHED, Emu.onMain { s.controller.endReason() })
        Emu.onMain { s.controller.onSummaryDone() }
        val before = outboxIds()
        assertTrue("Save failed", Emu.onMain { s.controller.onSaveChosen() })
        assertEquals(MatchState.Id.PRE_MATCH, Emu.state(s))
        val added = Emu.onMain { outbox().list() }.filter { it.first !in before }
        assertEquals("one new outbox record", 1, added.size)
        val st = added.single().second
        assertTrue("outbox state $st", st == OutboxState.PENDING || st == OutboxState.SENT)
        Emu.result("real.outbox", st.word)
        val journal = File(Emu.ctx.filesDir, FileJournal.FILE_NAME)
        assertFalse("journal not cleared", journal.exists() && journal.length() > 0)
        Emu.result("real.journal", "cleared")
    }

    private fun outbox() = Outbox(File(Emu.ctx.filesDir, Outbox.DIR), AndroidLogger)
    private fun outboxIds() = Emu.onMain { outbox().list().map { it.first }.toSet() }

    private companion object { const val HALF_MIN = 10 }
}
