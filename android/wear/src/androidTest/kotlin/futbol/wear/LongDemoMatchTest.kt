package futbol.wear

import android.os.Process
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.MatchState
import futbol.core.record.MatchRecordValidator
import futbol.wear.demo.DemoMode
import futbol.wear.demo.DemoPorts
import futbol.wear.health.ControllerRecordSource
import java.util.UUID
import kotlinx.serialization.json.jsonArray
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Requirement 16.2, demo-mode part (task 10.4, parity gap G3): a 2 x 45 + 2 x 15 min Match with
 * a 30-kick Shootout in demo mode ends in Save with no crash, and its Match_Record validates.
 * Demo ports without the tour player, as in [DemoEndPathsTest]: the test moves the demo clock
 * itself in 1 s steps with one Core tick per step (about 9,000 ticks), 60 ticks per main-thread
 * block so the UI keeps drawing between blocks. The app, MatchService and the Core are the real
 * ones. The record is built with [ControllerRecordSource], the path HsRecorder.save uses, in the
 * Save menu just before Save (demo ports have no sample log, so route and HR are empty).
 *
 * Skipped unless the run passes `-e futbolLongDemo 1` (selection `long-demo` of
 * `scripts/android.sh emu-test`), so `main` and `inproc` stay as fast as before.
 * Result lines: `EMU RESULT long.<key>=<value>`.
 */
@RunWith(AndroidJUnit4::class)
class LongDemoMatchTest {
    private val args = InstrumentationRegistry.getArguments()
    private var scenario: ActivityScenario<MainActivity>? = null
    private var bound: Emu.Bound? = null
    private val s get() = bound!!.service
    private lateinit var ports: DemoPorts
    private var ticks = 0

    @Before fun setUp() {
        assumeTrue("long demo Match only on request (-e futbolLongDemo 1)", args.getString("futbolLongDemo") == "1")
        Emu.grantAll()
        Emu.awaitNoService()
        DemoMode.requested = true
        DemoMode.autoplay = false
        scenario = Emu.launch(demo = true)
        bound = Emu.bind()
        ports = DemoMode.current ?: error("MatchService was created without demo ports")
        assertTrue(Emu.waitFor(5_000) { s.state.value != null })
        // The demo store is in memory: these choices do not touch the watch's own settings.
        Emu.onMain {
            val c = s.controller
            c.applyHalfLength(45); c.applyEtLength(15); c.applyNumPeriods(2)
            c.applyKnockout(true); c.applyScoreEnabled(true)
        }
    }

    @After fun tearDown() {
        bound?.let { b -> runCatching { Emu.endAndDiscard(b.service) }; b.unbind() }
        scenario?.close()
        DemoMode.requested = false
        DemoMode.autoplay = true
    }

    /** Demo clock forward by [sec] seconds, one Core tick per second, 60 ticks per main-thread block. */
    private fun play(sec: Int) {
        var left = sec
        while (left > 0) {
            val n = minOf(60, left)
            Emu.onMain {
                repeat(n) { ports.time.advanceTo(ports.time.scriptMs + 1000); s.controller.tick() }
            }
            left -= n
            ticks += n
        }
    }

    /** Wall time of one 60-tick block, in microseconds per tick (logged, not asserted). */
    private fun usPerTick(): Long {
        val t0 = SystemClock.elapsedRealtimeNanos()
        play(60)
        return (SystemClock.elapsedRealtimeNanos() - t0) / 60_000
    }

    private fun st() = Emu.state(s)

    /** Plays [sec] of the current Period with a 2 min Sideline stretch at [sidelineAt] (null: none). */
    private fun period(name: String, sec: Int, sidelineAt: Int?) {
        assertEquals("$name: not Playing", MatchState.Id.PLAYING, st())
        val alerts = Emu.onMain { s.controller.alertCount() }
        if (sidelineAt != null) {
            play(sidelineAt)
            Emu.onMain { s.controller.onButton() }
            assertEquals("$name: no Sideline", MatchState.Id.PAUSED, st())
            play(120)
            Emu.onMain { s.controller.onButton() }
            assertEquals("$name: not back On pitch", MatchState.Id.PLAYING, st())
            play(sec - sidelineAt - 120)
        } else {
            play(sec)
        }
        assertTrue("$name: no end-of-half alert", Emu.onMain { s.controller.alertCount() } > alerts)
        Emu.onMain { s.controller.onEndHalfConfirmed() }
    }

    @Test fun twoBy45PlusEtAndThirtyKickShootout() {
        val pid = Process.myPid()
        val t0 = SystemClock.elapsedRealtime()
        Emu.startThroughGate(s)
        val early = usPerTick()
        Emu.onMain { s.controller.onGoal(true) }
        period("1st half", 45 * 60 + 180, sidelineAt = 20 * 60)
        assertEquals(MatchState.Id.HALFTIME, st())
        play(15 * 60)
        Emu.onMain { s.controller.onButton() }
        Emu.onMain { s.controller.onGoal(false) }
        period("2nd half", 45 * 60 + 240, sidelineAt = 30 * 60)
        assertEquals(MatchState.Id.FULL_TIME, st())
        play(60)
        Emu.onMain { s.controller.onExtraTimeChosen() }
        assertEquals("no ET break", MatchState.Id.HALFTIME, st())
        play(5 * 60)
        Emu.onMain { s.controller.onButton() }
        period("ET 1st half", 15 * 60 + 30, sidelineAt = null)
        assertEquals(MatchState.Id.HALFTIME, st())
        play(60)
        Emu.onMain { s.controller.onButton() }
        period("ET 2nd half", 15 * 60 + 30, sidelineAt = null)
        val late = usPerTick() // in FULL_TIME after 2 h of Match
        assertEquals(MatchState.Id.FULL_TIME, st())
        Emu.onMain { s.controller.onPenaltiesChosen() }
        assertEquals(MatchState.Id.SHOOTOUT, st())
        // 30 kicks, 15 a team; away misses the last one, so the Shootout is decided at kick 30.
        for (k in 0 until 30) {
            val home = k % 2 == 0
            Emu.onMain { s.controller.onKick(home, home || k != 29) }
            play(20)
        }
        assertEquals("kicks", 30, Emu.onMain { s.controller.shootoutKicks().size })
        assertTrue("Shootout not decided", Emu.onMain { s.controller.shootout()!!.isDecided() })
        Emu.onMain { s.controller.onEndShootoutConfirmed() }
        assertEquals(MatchState.Id.SUMMARY, st())
        Emu.onMain { s.controller.onSummaryDone() }
        assertEquals(MatchState.Id.SAVE_MENU, st())

        // The Match_Record as HsRecorder.save would write it, checked by the shared validator.
        val version = Emu.ctx.packageManager.getPackageInfo(Emu.ctx.packageName, 0).versionName
        val bytes = Emu.onMain { ControllerRecordSource(s.controller, version).record(UUID.randomUUID().toString()) }
        assertNotNull("no Match_Record from the read model", bytes)
        val v = MatchRecordValidator.validateBytes(bytes!!)
        assertTrue("Match_Record rejected: $v", v is MatchRecordValidator.Result.Valid)
        val tree = (v as MatchRecordValidator.Result.Valid).tree
        Emu.result("long.record_bytes", bytes.size)
        assertEquals("record periods", 4, tree["periods"]?.jsonArray?.size)
        Emu.result("long.record_periods", 4)

        assertTrue("Save failed", Emu.onMain { s.controller.onSaveChosen() })
        assertEquals(MatchState.Id.PRE_MATCH, st())
        assertEquals("save not reached the demo recorder", "save", ports.demoRecorder.calls.lastOrNull())
        assertEquals("app process changed (crash)", pid, Process.myPid())
        assertTrue("MatchService gone", Emu.serviceRunning())
        Emu.result("long.ticks", ticks)
        Emu.result("long.us_per_tick_early", early)
        Emu.result("long.us_per_tick_late", late)
        Emu.result("long.runtime_s", (SystemClock.elapsedRealtime() - t0) / 1000)
        Emu.result("long.saved", "valid")
    }
}
