package futbol.wear.e2e
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.core.live.LiveStatusCodec
import futbol.wear.Emu
import futbol.wear.MainActivity
import futbol.wear.MatchService
import futbol.wear.demo.DemoMode
import futbol.wear.demo.DemoPorts
import futbol.wear.live.LivePort
import futbol.wear.live.WearLivePort
import futbol.wear.platform.AndroidLogger
import futbol.wear.sync.WatchContract
import java.util.Collections
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
/**
 * Watch steps of the decision 3 C end to end on the paired emulators (task 6.34; host:
 * `scripts/lib/android-d3c.sh`, selection `d3c`). Each method runs a demo Match (demo ports, tour
 * player off, demo clock pumped in real time so the 1 Hz tick, the 10 s live cadence and the 30 s
 * lease behave as on a real Match) while the host drives the phone. The Settings_Push inbox and
 * the live sender are the real ones (MatchService creates them for every port set). Skipped
 * unless the host passes `-e futbolE2e 1`.
 *
 * - [pushDuringMatch]: once the Match runs (`EMU RESULT d3c.match=started`) the host has the phone
 *   push a Half Length; the push must stay pending (value unchanged) for [HOLD_MS] while the Match
 *   runs, and apply (value, `appliedSeq`, nothing pending) once the Match is discarded.
 * - [liveDuringMatch]: the live port is the real one wrapped to record lease messages and sent
 *   statuses. After the phone's `open`: the first status within 12 s; a goal 5 s later goes out
 *   within 2 s (not on the 10 s cadence); the phone keeps the screen 22 s more (cadence statuses,
 *   counted up to the close message); after the phone closes the screen the stream stops
 *   (no status for 40 s), and the epochs are logged for the host's "within 30 s" check.
 * Result lines: `EMU RESULT d3c.<key>=<value>`. [Emu.waitFor] runs its condition on the main thread.
 */
@RunWith(AndroidJUnit4::class)
class D3cE2eTest {
    private val args = InstrumentationRegistry.getArguments()
    /** Live port that records what the real one does (main thread callbacks, read from the test thread). */
    private class RecordingLivePort(private val real: LivePort) : LivePort {
        val leases: MutableList<Pair<String, Long>> = Collections.synchronizedList(mutableListOf())
        val sends: MutableList<Pair<Long, Int?>> = Collections.synchronizedList(mutableListOf())
        override fun sendStatus(bytes: ByteArray, done: (Boolean) -> Unit) {
            val home = (LiveStatusCodec.decode(bytes) as? LiveStatusCodec.Decoded.Ok)?.status?.home
            sends.add(System.currentTimeMillis() to home)
            real.sendStatus(bytes, done)
        }
        override fun addLeaseListener(onMessage: (path: String) -> Unit) {
            real.addLeaseListener { path ->
                leases.add(path to System.currentTimeMillis())
                onMessage(path)
            }
        }
        override fun removeLeaseListener() = real.removeLeaseListener()
    }
    /** Moves the demo clock with real time (1 s steps) while the Match runs. */
    private class Pump(private val ports: DemoPorts) {
        @Volatile private var on = true
        private val t = Thread {
            while (on) {
                SystemClock.sleep(1_000)
                if (on) Emu.onMain { ports.time.advanceTo(ports.time.scriptMs + 1_000) }
            }
        }.apply { isDaemon = true; start() }
        fun stop() { on = false; t.join(3_000) }
    }
    private class Run(val scenario: ActivityScenario<MainActivity>, val bound: Emu.Bound, val ports: DemoPorts)
    private fun startDemoMatch(): Run {
        Emu.grantAll()
        Emu.awaitNoService()
        DemoMode.requested = true
        DemoMode.autoplay = false
        val scenario = Emu.launch(demo = true)
        val bound = Emu.bind()
        val ports = DemoMode.current ?: error("MatchService was created without demo ports")
        val s = bound.service
        assertTrue(Emu.waitFor(5_000) { s.state.value != null })
        // The demo store is in memory: these choices do not touch the watch's own settings.
        Emu.onMain {
            s.controller.applyKnockout(false); s.controller.applyNumPeriods(2)
            s.controller.applyScoreEnabled(true); s.controller.applyHalfLength(60)
        }
        Emu.startThroughGate(s)
        return Run(scenario, bound, ports)
    }
    private fun finish(r: Run?) {
        if (r != null) {
            runCatching { Emu.endAndDiscard(r.bound.service) }
            r.bound.unbind()
            r.scenario.close()
        }
        DemoMode.requested = false
        DemoMode.autoplay = true
    }
    @Test fun pushDuringMatch() {
        assumeTrue("host-driven only (-e futbolE2e 1)", args.getString("futbolE2e") == "1")
        var run: Run? = null
        var pump: Pump? = null
        try {
            run = startDemoMatch()
            pump = Pump(run.ports)
            val s = run.bound.service
            val inbox = s.settingsInbox
            assertNull("a push was already pending before the Match", Emu.onMain { inbox.pending() })
            val before = Emu.onMain { s.settings.halfLength() }
            Emu.result("d3c.match", "started")
            val got = Emu.waitFor(150_000) { inbox.pending()?.values?.containsKey(SettingsModel.KEY_HALF_LEN) == true }
            assertTrue("no Half Length push received within 150 s of the Match start", got)
            val push = Emu.onMain { inbox.pending() }!!
            val want = push.values[SettingsModel.KEY_HALF_LEN] as Int
            Emu.result("d3c.pending_seq", push.seq)
            Emu.result("d3c.pending_half", want)
            val t0 = SystemClock.elapsedRealtime()
            while (SystemClock.elapsedRealtime() - t0 < HOLD_MS) {
                assertEquals("push applied during the Match", push, Emu.onMain { inbox.pending() })
                assertEquals("Half Length changed during the Match", before, Emu.onMain { s.settings.halfLength() })
                SystemClock.sleep(1_000)
            }
            assertEquals(MatchState.Id.PLAYING, Emu.state(s))
            Emu.result("d3c.held_ms", HOLD_MS)
            pump.stop(); pump = null
            Emu.endAndDiscard(s)
            val applied = Emu.waitFor(10_000) { inbox.pending() == null }
            assertTrue("push still pending after Discard", applied)
            assertEquals("Half Length after Discard", want, Emu.onMain { s.settings.halfLength() })
            assertEquals("appliedSeq after Discard", push.seq, Emu.onMain { inbox.appliedSeq() })
            Emu.result("d3c.applied_after", "discard")
        } finally {
            pump?.stop()
            finish(run)
        }
    }
    @Test fun liveDuringMatch() {
        assumeTrue("host-driven only (-e futbolE2e 1)", args.getString("futbolE2e") == "1")
        val port = RecordingLivePort(WearLivePort(Emu.ctx, AndroidLogger))
        MatchService.testLivePort = port
        var run: Run? = null
        var pump: Pump? = null
        try {
            run = startDemoMatch()
            pump = Pump(run.ports)
            val s = run.bound.service
            Emu.result("d3c.match", "started")
            assertTrue("no live open from the phone within 150 s",
                Emu.waitFor(150_000) { port.leases.any { it.first == WatchContract.LIVE_OPEN } })
            val openAt = port.leases.first { it.first == WatchContract.LIVE_OPEN }.second
            assertTrue("no status sent within 12 s of the open",
                Emu.waitFor(12_000) { port.sends.any { it.first >= openAt } })
            Emu.result("d3c.first_send_ms", port.sends.first { it.first >= openAt }.first - openAt)
            SystemClock.sleep(5_000)
            val goalAt = System.currentTimeMillis()
            Emu.onMain { s.intent { it.onGoal(true) } }
            assertTrue("goal status not sent within 2 s", Emu.waitFor(2_000) { port.sends.any { it.second == 1 } })
            val goalSent = port.sends.first { it.second == 1 }.first
            Emu.result("d3c.goal_epoch", goalAt)
            Emu.result("d3c.goal_send_ms", goalSent - goalAt)
            // The phone closes the screen after it shows the goal; wait until no status for 40 s.
            val stopped = Emu.waitFor(150_000) {
                val last = synchronized(port.sends) { port.sends.last().first }
                System.currentTimeMillis() - last > 40_000
            }
            val last = synchronized(port.sends) { port.sends.last().first }
            val close = port.leases.lastOrNull { it.first == WatchContract.LIVE_CLOSE && it.second >= goalAt }?.second
            Emu.result("d3c.last_send_epoch", last)
            Emu.result("d3c.close_msg_epoch", close ?: "none")
            Emu.result("d3c.sends", port.sends.size)
            // Statuses up to the close: first, goal and the 10 s cadence while the phone held the screen.
            Emu.result("d3c.sends_before_close", close?.let { c -> synchronized(port.sends) { port.sends.count { it.first <= c } } } ?: "none")
            assertTrue("status stream did not stop (still sending 150 s after the goal)", stopped)
            assertNotNull("demo Match ended early", Emu.state(s).takeIf { it == MatchState.Id.PLAYING })
        } finally {
            pump?.stop()
            finish(run)
            MatchService.testLivePort = null
        }
    }
    private companion object { const val HOLD_MS = 15_000L }
}
