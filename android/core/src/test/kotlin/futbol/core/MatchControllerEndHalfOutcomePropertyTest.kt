package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/MatchControllerEndHalfOutcomePropertyTest.mc.
// Feature: extra-time-and-penalties, Property 4: End-half outcome
//
// Random Score tracking and Knockout at kickoff; each Period kicks off, takes random steps,
// toggles Knockout at random and ends with End half. The outcome matches the reference rule
// with Knockout as it is at the call. After FULL_TIME at p == n, Extra time or End match.
// **Validates: Requirements 1.1, 1.2, 1.9, 1.10, 1.11, 2.3, 10.1 (extra-time-and-penalties)**
//
// The four Garmin watchdog splits are four seed ranges in one test (each keeps its coverage
// check and forced Extra time seed).
class MatchControllerEndHalfOutcomePropertyTest {
    private companion object {
        const val SEED_BASE = 54000
        const val N = 2
    }

    private class EhRun(val seed: Int, val forceEt: Boolean) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val ctl = r.ctl
        var step = 0
        var ko: Boolean
        val score: Boolean
        var sawEtOffer = false
        var sawP4FullTime = false

        init {
            score = rng.next() % 2 == 0
            ko = rng.next() % 2 == 0
            ctl.applyScoreEnabled(score)
            ctl.applyKnockout(ko)
        }

        fun fail(msg: String): Nothing = fail("seed $seed step $step ko $ko score $score: $msg")

        fun toggleKo() {
            if (rng.next() % 2 == 0) {
                ko = !ko
                if (!ctl.applyKnockout(ko)) fail("applyKnockout $ko")
            }
        }

        fun randomSteps() {
            val steps = rng.next() % 5
            for (i in 0 until steps) {
                step++
                val a = rng.next() % 4
                if (a <= 1) {
                    r.time.advance(1000L * (rng.next() % 600))
                    ctl.tick()
                } else if (a == 2) {
                    ctl.onButton()
                } else {
                    ctl.onGoal(rng.next() % 2 == 0)
                }
                val st = ctl.getState()
                if (st != Id.PLAYING && st != Id.PAUSED) fail("left Playing/Paused $st")
            }
        }

        fun playPeriod(p: Int): Id {
            step++
            if (rng.next() % 4 == 0) toggleKo()
            ctl.onButton()
            if (ctl.getState() != Id.PLAYING || ctl.getPeriod() != p) fail("kickoff P$p state ${ctl.getState()} period ${ctl.getPeriod()}")
            randomSteps()
            toggleKo()
            if (forceEt && p == N && !ko) {
                ko = true
                ctl.applyKnockout(true)
            }
            step++
            val laps = r.rec.count("addLap")
            val disables = r.gps.disableCalls
            ctl.onEndHalfConfirmed()
            val want = if (p == N + 2 || (p == N && ko)) Id.FULL_TIME else if (p == N) Id.SUMMARY else Id.HALFTIME
            val st = ctl.getState()
            if (st != want) fail("End half P$p state $st expected $want")
            if (ctl.getPeriod() != p) fail("period after End half ${ctl.getPeriod()}")
            if (r.rec.count("addLap") != laps) fail("addLap at End half P$p")
            if (st == Id.FULL_TIME) {
                if (r.gps.enabled || r.gps.disableCalls != disables + 1) fail("GPS in FULL_TIME ${r.gps.enabled} ${r.gps.disableCalls}")
                if (!r.rec.started) fail("Session timer stopped in FULL_TIME")
                if (ctl.offersExtraTime() != (p == N)) fail("offersExtraTime ${ctl.offersExtraTime()} at P$p")
                if (ctl.breakKind() != Periods.BreakKind.BREAK_FULL_TIME) fail("breakKind ${ctl.breakKind()}")
            } else if (st == Id.SUMMARY && ctl.endReason() != MatchState.EndReason.FINISHED) {
                fail("endReason ${ctl.endReason()}")
            } else if (ctl.offersExtraTime()) {
                fail("offersExtraTime outside FULL_TIME")
            }
            return st
        }

        fun endMatch() {
            step++
            ctl.onEndMatchConfirmed()
            if (ctl.getState() != Id.SUMMARY || ctl.endReason() != MatchState.EndReason.FINISHED) {
                fail("End match state ${ctl.getState()} reason ${ctl.endReason()}")
            }
        }

        fun run() {
            if (ctl.numPeriods() != N) fail("numPeriods ${ctl.numPeriods()}")
            for (p in 1..N + 2) {
                val st = playPeriod(p)
                if (st == Id.SUMMARY) return
                if (st != Id.FULL_TIME) continue
                if (p == N + 2) {
                    sawP4FullTime = true
                    step++
                    ctl.onExtraTimeChosen() // ignored after the 2nd ET Half
                    if (ctl.getState() != Id.FULL_TIME || ctl.getPeriod() != p) fail("Extra time accepted after P$p")
                    endMatch()
                    return
                }
                sawEtOffer = true
                if (rng.next() % 2 == 0 && !forceEt) {
                    endMatch()
                    return
                }
                step++
                ctl.onExtraTimeChosen()
                if (ctl.getState() != Id.HALFTIME || ctl.getPeriod() != p) fail("Extra time not accepted after P$p")
            }
            fail("loop ended without Summary")
        }
    }

    private fun runRange(from: Int, to: Int) {
        var etOffer = false
        var p4 = false
        for (i in from until to) {
            val r = EhRun(SEED_BASE + i, i == from)
            r.run()
            etOffer = etOffer || r.sawEtOffer
            p4 = p4 || r.sawP4FullTime
        }
        assertTrue(etOffer && p4, "seeds $from..$to coverage: etOffer $etOffer p4 $p4")
    }

    @Test
    fun endHalfOutcome() {
        runRange(0, 25)
        runRange(25, 50)
        runRange(50, 75)
        runRange(75, 100)
    }
}
