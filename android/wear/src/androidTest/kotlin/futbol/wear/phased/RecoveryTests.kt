package futbol.wear.phased
import android.content.Context
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.MatchState
import futbol.wear.Emu
import futbol.wear.demo.DemoMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
/*
 * Recovery phases (task 5.12, phase 5 plan §6 "5.12"). The first Mac run showed that
 * `am instrument --no-restart` cannot keep the app process on API 37 (NullPointerException in
 * ProcessRecord.setActiveInstrumentation), and any instrumentation run kills the process it
 * targets. So Arrange (am start, STEM_1 kickoff with the debug Half Length 1 extra) and Assert
 * (the app's own `futbol` logcat lines: restart, recovery, state, tick heartbeat, end-of-half
 * alert) are done by the host in `scripts/android.sh emu-test`. Only the cleanup runs here,
 * after the host has asserted everything.
 */
/**
 * After a recovery phase: opens the app, waits for recovery, ends and discards the recovered
 * Match (Summary or in-progress), and restores the Half and ET Length the debug extra saved.
 */
@RunWith(AndroidJUnit4::class)
class RecoveryCleanupTest {
    @Test fun discardRecoveredMatch() {
        Emu.grantAll()
        DemoMode.requested = false
        val scenario = Emu.launch()
        val bound = Emu.bind()
        val s = bound.service
        try {
            assertTrue("recovery did not finish", Emu.waitFor(20_000) { s.state.value?.recovering == false })
            Emu.result("recovery-cleanup.state", Emu.state(s))
            if (Emu.state(s) != MatchState.Id.PRE_MATCH) Emu.endAndDiscard(s)
            assertEquals(MatchState.Id.PRE_MATCH, Emu.state(s))
            restoreDebugHalfLength(s)
        } finally {
            bound.unbind()
            scenario.close()
        }
    }
    /** The preference written by the debug `futbol.debug.halfLength` extra (DebugHalfLength in src/debug). */
    private fun restoreDebugHalfLength(s: futbol.wear.MatchService) {
        val p = InstrumentationRegistry.getInstrumentation().targetContext
            .getSharedPreferences("futbol_debug_half", Context.MODE_PRIVATE)
        if (!p.contains("halfLen")) return
        Emu.onMain {
            s.controller.applyHalfLength(p.getInt("halfLen", 45))
            s.controller.applyEtLength(p.getInt("etLen", 15))
        }
        p.edit().clear().commit()
        Emu.result("recovery-cleanup.half_length", Emu.onMain { s.settings.halfLength() })
    }
}
