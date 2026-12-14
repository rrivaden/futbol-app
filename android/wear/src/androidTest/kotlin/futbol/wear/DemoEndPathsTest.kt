package futbol.wear

import android.view.Choreographer
import android.view.KeyEvent
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.wear.demo.DemoMode
import futbol.wear.demo.DemoPorts
import futbol.wear.ui.KeyBridge
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Every Summary entry path in demo mode (task 5.12; design "Demo mode"), plus the STEM_1 key and
 * Back during a Match. Demo ports without the tour player: the demo clock moves only when the
 * test advances it, so each path is deterministic and takes seconds. The app and the Core are
 * the real ones; only the platform ports are the demo set.
 */
@RunWith(AndroidJUnit4::class)
class DemoEndPathsTest {
    private lateinit var scenario: ActivityScenario<MainActivity>
    private lateinit var bound: Emu.Bound
    private val s get() = bound.service
    private lateinit var ports: DemoPorts

    @Before fun setUp() {
        Emu.grantAll()
        Emu.awaitNoService()
        DemoMode.requested = true
        DemoMode.autoplay = false
        scenario = Emu.launch(demo = true)
        bound = Emu.bind()
        ports = DemoMode.current ?: error("MatchService was created without demo ports")
        assertTrue(Emu.waitFor(5_000) { s.state.value != null })
        // Knockout off and 2 periods unless a test changes them (the demo store is in memory).
        Emu.onMain { s.controller.applyKnockout(false); s.controller.applyNumPeriods(2) }
    }

    @After fun tearDown() {
        runCatching { Emu.endAndDiscard(s) }
        bound.unbind()
        scenario.close()
        DemoMode.requested = false
        DemoMode.autoplay = true
    }

    private fun c(block: (MatchController) -> Unit) = Emu.onMain { block(s.controller) }
    private fun st() = Emu.state(s)

    /** Demo clock forward by [ms] in 1 s steps, one Core tick per step. */
    private fun play(ms: Long) = Emu.onMain {
        var t = 0L
        while (t < ms) { t += 1000; ports.time.advanceTo(ports.time.scriptMs + 1000); s.controller.tick() }
    }

    private fun kickoff() {
        Emu.startThroughGate(s)
        play(5_000)
    }

    /** Plays the current Period past its length (end-of-half alert) and confirms End half. */
    private fun playHalf() {
        val before = Emu.onMain { s.controller.alertCount() }
        play(Emu.onMain { s.controller.periodLengthMs() } + 2_000)
        assertTrue("no end-of-half alert", Emu.onMain { s.controller.alertCount() } > before)
        c { it.onEndHalfConfirmed() }
    }

    private fun summary(reason: MatchState.EndReason) {
        assertEquals(MatchState.Id.SUMMARY, st())
        assertEquals(reason, Emu.onMain { s.controller.endReason() })
        c { it.onSummaryDone() }
        assertEquals(MatchState.Id.SAVE_MENU, st())
    }

    private fun save(path: String) {
        assertTrue("Save failed", Emu.onMain { s.controller.onSaveChosen() })
        assertEquals(MatchState.Id.PRE_MATCH, st())
        Emu.result("demo.$path", "saved")
    }

    @Test fun finishedAfterTwoHalves() {
        kickoff()
        playHalf()
        assertEquals(MatchState.Id.HALFTIME, st())
        c { it.onButton() }
        assertEquals(MatchState.Id.PLAYING, st())
        playHalf()
        summary(MatchState.EndReason.FINISHED)
        save("finished")
    }

    @Test fun stoppedFromSideline() {
        kickoff()
        c { it.onButton() }
        assertEquals(MatchState.Id.PAUSED, st())
        c { it.onStopTapped() }
        summary(MatchState.EndReason.STOPPED)
        save("stopped")
    }

    @Test fun endedAtHalftime() {
        kickoff()
        playHalf()
        assertEquals(MatchState.Id.HALFTIME, st())
        play(10_000)
        c { it.onEndMatchConfirmed() }
        summary(MatchState.EndReason.ENDED_AT_HALFTIME)
        save("halftime")
    }

    @Test fun fullTimeEndMatch() {
        c { it.applyKnockout(true) }
        kickoff()
        playHalf(); c { it.onButton() }; playHalf()
        assertEquals(MatchState.Id.FULL_TIME, st())
        c { it.onFullTimeEndMatch() }
        summary(MatchState.EndReason.FINISHED)
        save("fulltime")
    }

    @Test fun extraTimeThenFullTime() {
        c { it.applyKnockout(true) }
        kickoff()
        playHalf(); c { it.onButton() }; playHalf()
        c { it.onExtraTimeChosen() }
        assertEquals(MatchState.Id.HALFTIME, st())
        c { it.onButton() }; playHalf()
        assertEquals(MatchState.Id.HALFTIME, st())
        c { it.onButton() }; playHalf()
        assertEquals(MatchState.Id.FULL_TIME, st())
        assertTrue(Emu.onMain { s.controller.etPlayed() })
        c { it.onFullTimeEndMatch() }
        summary(MatchState.EndReason.FINISHED)
        save("extratime")
    }

    @Test fun endedAtShootout() {
        c { it.applyKnockout(true) }
        kickoff()
        playHalf(); c { it.onButton() }; playHalf()
        c { it.onPenaltiesChosen() }
        assertEquals(MatchState.Id.SHOOTOUT, st())
        c { it.onKick(true, true); it.onKick(false, false); it.onKick(true, true) }
        c { it.onEndShootoutConfirmed() }
        summary(MatchState.EndReason.ENDED_AT_SHOOTOUT)
        save("shootout")
    }

    /** LOST: the platform ending the workout is simulated with the Core entry the recorder calls. */
    @Test fun lostWhilePlaying() {
        kickoff()
        c { it.onRecorderLost() }
        summary(MatchState.EndReason.LOST)
        save("lost")
    }

    /**
     * Waits until a key sent now reaches the composed UI with the Core's current state: the
     * activity has window focus (keys go to the focused window), WearRoot has registered its
     * Primary_Action, and two frames have passed so the composition has picked up the state the
     * test just set (WearRoot's primary() acts on the last composed screen state; a key that
     * arrives before that frame sees PreMatch and is handled as a Start press).
     */
    private fun awaitKeyReady() {
        var activity: MainActivity? = null
        scenario.onActivity { activity = it }
        assertTrue("activity has no window focus or no Primary_Action",
            Emu.waitFor(5_000) { activity?.hasWindowFocus() == true && KeyBridge.primary != null })
        repeat(2) {
            val frame = CountDownLatch(1)
            Emu.onMain { Choreographer.getInstance().postFrameCallback { frame.countDown() } }
            assertTrue("no frame drawn", frame.await(2, TimeUnit.SECONDS))
        }
        Emu.inst.waitForIdleSync()
    }

    /** STEM_1 is the Primary_Action: Playing → Paused → Playing. */
    @Test fun stem1IsPrimaryAction() {
        kickoff()
        awaitKeyReady()
        Emu.inst.sendKeyDownUpSync(KeyEvent.KEYCODE_STEM_1)
        assertTrue("STEM_1 did not pause", Emu.waitFor(3_000) { s.controller.getState() == MatchState.Id.PAUSED })
        awaitKeyReady()
        Emu.inst.sendKeyDownUpSync(KeyEvent.KEYCODE_STEM_1)
        assertTrue("STEM_1 did not resume", Emu.waitFor(3_000) { s.controller.getState() == MatchState.Id.PLAYING })
        Emu.result("key.stem1", "primary")
    }

    /** Back is consumed during a Match: the state stays and the activity is not finished. */
    @Test fun backConsumedDuringMatch() {
        kickoff()
        for (expect in listOf(MatchState.Id.PLAYING, MatchState.Id.PAUSED)) {
            if (st() != expect) c { it.onButton() }
            Emu.inst.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            Emu.inst.waitForIdleSync()
            assertEquals(expect, st())
            assertEquals(Lifecycle.State.RESUMED, scenario.state)
        }
        Emu.result("key.back", "consumed")
    }
}
