// Feature: multi-platform-watch-apps, Property 7: Overlay events once
package futbol.core

import futbol.core.MatchState.Id
import futbol.core.present.OverlayEvents
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

// Property 7 (design "Correctness Properties"): each end-of-half alert and each change to a
// Decided Shootout produces exactly one banner event, and each lostCount() change exactly one
// recorder-lost toast (task 4.7). One iteration drives a MatchController
// (Knockout on, Half Length 1..3 min, ET Length 1..2 min, so alerts, Extra time and Penalties are
// reached) through up to STEPS random intents and 1 Hz tick runs, and polls OverlayEvents after
// every step as a watch UI does after each update. Each step checks: end-of-half banners ==
// alertCount() delta == AlertPort.endOfHalf calls, with the Periods.endKind text of the current
// Period; decided banners == decidedCount() delta == AlertPort.shootoutDecided calls, with the
// Shootout's winner and score; recorder-lost toasts == lostCount() delta, and a toast only when
// the end reason is LOST; a second poll returns nothing. Seeds BASE + 0..ITERATIONS-1;
// a failure names seed, step and op and replays with runSeed(seed).
// **Validates: Requirements 2.1 (F5, F16), 4.9**
class OverlayEventsPropertyTest {
    private companion object {
        const val ITERATIONS = 100
        const val BASE = 77000
        const val STEPS = 120
    }

    // [withLost]: recorderLost replaces part of the save op (own seeds, so the original runs keep
    // their random stream and still reach enough Decided Shootouts).
    private class Run(val seed: Int, val withLost: Boolean = false) {
        val rng = Prng(seed)
        val r = ControllerRig(scoreOn = true).also {
            it.ctl.applyHalfLength(1 + Prng(seed).intIn(0, 2))
            it.ctl.applyEtLength(1)
            it.ctl.applyKnockout(true)
        }
        val ctl = r.ctl
        val ov = OverlayEvents()
        var halfBanners = 0
        var decidedBanners = 0
        var lostToasts = 0
        fun op(): String {
            val s = ctl.getState()
            val k = rng.intIn(0, 99)
            return when {
                k < 30 -> {
                    val ms = rng.intIn(1, 90).toLong() * 1000L
                    r.run(ms)
                    "run($ms)"
                }
                k < 40 -> { ctl.onButton(); "button" }
                k < 50 -> { ctl.onEndHalfConfirmed(); "endHalfConfirmed" }
                k < 54 -> { ctl.onExtraTimeChosen(); "extraTime" }
                k < 60 -> { ctl.onPenaltiesChosen(); "penalties" }
                k < 76 -> {
                    val home = rng.bool()
                    val scored = rng.bool()
                    ctl.onKick(home, scored)
                    "kick($home,$scored)"
                }
                k < 80 -> { ctl.onUndoKick(); "undoKick" }
                k < 84 -> {
                    val v = rng.intIn(1, 3)
                    ctl.applyHalfLength(v)
                    "halfLength($v)"
                }
                k < 86 -> {
                    val v = rng.intIn(1, 2)
                    ctl.applyEtLength(v)
                    "etLength($v)"
                }
                k < 89 -> { ctl.onStopTapped(); "stopTap" }
                k < 92 -> { ctl.onResumeTapped(); "resumeTap" }
                k < 94 -> { ctl.onFullTimeEndMatch(); "fullTimeEndMatch" }
                k < 95 -> { ctl.onEndShootoutConfirmed(); "endShootoutConfirmed" }
                k < 97 -> { if (s == Id.SUMMARY) ctl.onSummaryDone(); "summaryDone" }
                withLost && k < 99 -> { ctl.onRecorderLost(); "recorderLost" }
                else -> { if (s == Id.SAVE_MENU) ctl.onSaveChosen(); "save" }
            }
        }

        fun go() {
            for (step in 0 until STEPS) {
                val a0 = ctl.alertCount()
                val d0 = ctl.decidedCount()
                val l0 = ctl.lostCount()
                val e0 = r.alr.endOfHalfCount
                val s0 = r.alr.shootoutDecidedCount
                val op = op()
                val where = "seed=$seed step=$step op=$op state=${ctl.getState()}"
                val ev = ov.poll(ctl)
                val half = ev.filterIsInstance<OverlayEvents.EndOfHalfBanner>()
                val dec = ev.filterIsInstance<OverlayEvents.DecidedBanner>()
                val lost = ev.filterIsInstance<OverlayEvents.RecorderLostToast>()
                assertEquals(ctl.lostCount() - l0, lost.size, "$where: recorder-lost toasts")
                if (lost.isNotEmpty()) {
                    assertEquals(MatchState.EndReason.LOST, ctl.endReason(), "$where: toast without LOST")
                    assertEquals("RecorderLost", lost[0].textId, "$where: toast text id")
                }
                val da = ctl.alertCount() - a0
                val dd = ctl.decidedCount() - d0
                assertEquals(da, r.alr.endOfHalfCount - e0, "$where: alertCount delta vs endOfHalf calls")
                assertEquals(dd, r.alr.shootoutDecidedCount - s0, "$where: decidedCount delta vs shootoutDecided calls")
                assertEquals(da, half.size, "$where: end-of-half banners")
                assertEquals(dd, dec.size, "$where: decided banners")
                for (b in half) {
                    val kind = Periods.endKind(ctl.getPeriod(), ctl.numPeriods())
                    assertEquals(kind, b.endKind, "$where: banner kind")
                    assertEquals(OverlayEvents.endTextId(kind), b.textId, "$where: banner text id")
                    assertEquals(ctl.periodLengthMs(), b.periodLengthMs, "$where: banner Period Length")
                }
                for (b in dec) {
                    val sh = ctl.shootout() ?: fail("$where: decided banner without a Shootout")
                    val home = sh.winner() == Shootout.Winner.HOME
                    assertEquals(home, b.homeWins, "$where: winner")
                    assertEquals(sh.score(home), b.winnerScore, "$where: winner score")
                    assertEquals(sh.score(!home), b.loserScore, "$where: loser score")
                }
                assertTrue(ov.poll(ctl).isEmpty(), "$where: second poll must be empty")
                halfBanners += half.size
                decidedBanners += dec.size
                lostToasts += lost.size
            }
            assertEquals(ctl.alertCount(), halfBanners, "seed=$seed: total end-of-half banners")
            assertEquals(ctl.decidedCount(), decidedBanners, "seed=$seed: total decided banners")
            assertEquals(ctl.lostCount(), lostToasts, "seed=$seed: total recorder-lost toasts")
        }
    }

    private fun runSeed(seed: Int, withLost: Boolean = false): Run = Run(seed, withLost).also { it.go() }

    @Test
    fun overlayEventsOncePerAlertAndDecidedChange() {
        var halves = 0
        var decided = 0
        for (i in 0 until ITERATIONS) {
            val run = runSeed(BASE + i)
            halves += run.halfBanners
            decided += run.decidedBanners
        }
        // The generator must reach both kinds of event, or the property says nothing.
        assertTrue(halves >= ITERATIONS, "too few end-of-half banners generated: $halves")
        assertTrue(decided >= ITERATIONS / 4, "too few decided banners generated: $decided")
    }

    // Same property with recorderLost in the op mix (task 4.7): each lostCount() change gives
    // exactly one RecorderLost toast, and only while the end reason is LOST.
    @Test
    fun overlayEventsOncePerLostCountChange() {
        var lost = 0
        var halves = 0
        for (i in 0 until ITERATIONS) {
            val run = runSeed(BASE + 1000 + i, withLost = true)
            lost += run.lostToasts
            halves += run.halfBanners
        }
        assertTrue(lost >= ITERATIONS / 2, "too few recorder-lost toasts generated: $lost")
        assertTrue(halves >= ITERATIONS / 2, "too few end-of-half banners generated: $halves")
    }

    // Example (Garmin Toast pending rule): while a deferred action is pending the alert stays
    // unseen; an alert whose half was ended meanwhile is recorded and gives no banner.
    @Test
    fun deferredPollKeepsAlertUnseenAndDropsAnEndedHalf() {
        val r = ControllerRig()
        r.ctl.applyHalfLength(1)
        val ov = OverlayEvents()
        r.ctl.onButton()
        r.run(60_000)
        assertEquals(1, r.ctl.alertCount())
        assertTrue(ov.poll(r.ctl, deferredPending = true).isEmpty(), "nothing while pending")
        val ev = ov.poll(r.ctl)
        assertEquals(listOf<OverlayEvents.Event>(
            OverlayEvents.EndOfHalfBanner(Periods.EndKind.END_HALF_TIME, "HalfTimeBanner", 60_000L),
        ), ev)
        // Second alert of the same half after a Half Length re-arm, ended before the UI polled:
        // the next Period's clock is below the Period Length, so the alert is dropped.
        r.ctl.applyHalfLength(2)
        r.run(60_000)
        assertEquals(2, r.ctl.alertCount())
        r.ctl.onEndHalfConfirmed()
        r.ctl.onButton() // Period 2 kicks off, Match Clock back at 0
        assertTrue(ov.poll(r.ctl).isEmpty(), "ended half gives no banner")
        r.run(120_000)
        assertEquals(3, r.ctl.alertCount())
        assertEquals(listOf<OverlayEvents.Event>(
            OverlayEvents.EndOfHalfBanner(Periods.EndKind.END_FULL_TIME, "FullTimeBanner", 120_000L),
        ), ov.poll(r.ctl), "the next alert still gives its banner")
    }
}
