package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/MatchControllerKnockoutFieldsPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 12: Knockout fields follow Knockout At Kickoff
//
// Random Knockout and score settings at kickoff, later toggles, ET Length changes, Extra time or
// not, a Shootout or not, 0..2 Resume round trips, Save or app exit. After every step:
// createdFields.knockoutFields equals Knockout At Kickoff; with Knockout off at kickoff the
// knockout facts stay null; with it on, the facts equal
// (Extra time ? ET Length : 0, Shootout ? home : 255, Shootout ? away : 255).
// **Validates: Requirements 8.2-8.6, 10.3, 11.2 (extra-time-and-penalties)**
//
// Re-expressed: the Garmin reference reads `count("setKnockoutFields")` to know whether a
// knockout push followed Penalties (the pens stay 255 until then). The Kotlin fake has no
// per-kind count, so the test tracks that push itself from the intents that make it (an
// accepted Kick or Undo kick, End shootout, an accepted ET Length). "setKnockoutFields never
// called" is "knockout facts null"; "n == 0" with Knockout on is "knockout facts null".
class MatchControllerKnockoutFieldsPropertyTest {
    private companion object {
        const val SEED_BASE = 61000
        const val MAX_STEPS = 80
    }

    private class KfRun(val seed: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val ctl = r.ctl
        var step = 0
        var ko: Boolean
        var scoreOn: Boolean
        var etLen: Int
        val halfLen: Int
        var koAtKick = false
        var kicked = false
        var sawEt = false
        var sawShootout = false
        var penPushed = false // a knockout push happened since Penalties
        var resumes = 0
        val wantResumes: Int
        var endedVia = -1 // 0 Save, 1 app exit

        init {
            halfLen = rng.intIn(1, 45)
            ctl.applyHalfLength(halfLen)
            etLen = rng.intIn(1, halfLen)
            ctl.applyEtLength(etLen)
            scoreOn = rng.bool()
            ctl.applyScoreEnabled(scoreOn)
            ko = rng.next() % 4 != 0
            ctl.applyKnockout(ko)
            wantResumes = rng.next() % 3
        }

        fun fail(msg: String): Nothing =
            fail("seed $seed step $step state ${ctl.getState()} period ${ctl.getPeriod()} koAtKick $koAtKick: $msg")

        fun ref(atEnd: Boolean): List<Int>? {
            var sh = ctl.shootout()
            if (sawShootout && sh == null) return null
            if (!atEnd && sh != null && !penPushed) sh = null
            return listOf(if (sawEt) etLen else 0, sh?.score(true) ?: 255, sh?.score(false) ?: 255)
        }

        fun checkAgainst(ref: List<Int>?, what: String) {
            val f = r.rec.facts
            if (!kicked) {
                if (f?.etLen != null) fail("$what: knockout facts before kickoff")
                return
            }
            if (r.rec.createdFields?.knockoutFields != koAtKick) fail("$what: createdFields.knockoutFields")
            if (!koAtKick) {
                if (f?.etLen != null || f?.penHome != null || f?.penAway != null) fail("$what: knockout facts with Knockout off")
                return
            }
            if (ref == null) fail("$what: Shootout lost")
            val got = listOf(f?.etLen, f?.penHome, f?.penAway)
            if (got != ref) fail("$what: facts $got want $ref")
        }

        fun check(what: String) = checkAgainst(ref(false), what)

        fun sideStep() {
            step++
            val a = rng.next() % 8
            if (a <= 2) {
                r.time.advance(1000L * (rng.next() % 900))
                ctl.tick()
            } else if (a <= 4) {
                val v = rng.intIn(1, halfLen)
                if (ctl.applyEtLength(v)) {
                    etLen = v
                    if (ctl.shootout() != null) penPushed = true
                }
            } else if (a == 5) {
                ko = !ko
                ctl.applyKnockout(ko)
            } else if (a == 6) {
                scoreOn = !scoreOn
                ctl.applyScoreEnabled(scoreOn)
            } else {
                ctl.onGoal(rng.bool())
            }
            check("side")
        }

        fun sideSteps(max: Int) {
            val steps = rng.next() % max
            for (i in 0 until steps) sideStep()
        }

        fun finish(save: Boolean) {
            step++
            val ref = ref(true)
            if (save) {
                if (!ctl.onSaveChosen()) fail("save failed")
            } else {
                ctl.onAppExit()
            }
            endedVia = if (save) 0 else 1
            if (!r.rec.saved || ctl.getState() != Id.PRE_MATCH) fail("not saved")
            checkAgainst(ref, if (save) "save" else "exit")
        }

        fun inPeriod() {
            val steps = rng.next() % 5
            for (i in 0 until steps) {
                if (rng.next() % 4 == 0) {
                    step++
                    ctl.onButton()
                    check("pause")
                } else {
                    sideStep()
                }
            }
            step++
            if (rng.next() % 12 == 0) {
                finish(false)
                return
            }
            if (rng.next() % 10 == 0) {
                if (ctl.getState() == Id.PLAYING) ctl.onButton()
                ctl.onStopTapped()
                check("stop")
                return
            }
            ctl.onEndHalfConfirmed()
            check("end half")
        }

        fun fullTime() {
            sideSteps(3)
            step++
            val c = rng.next() % 6
            if (c == 0) {
                finish(false)
                return
            }
            if (ctl.offersExtraTime() && c <= 2) {
                ctl.onExtraTimeChosen()
                if (ctl.getState() != Id.HALFTIME) fail("Extra time")
                sawEt = true
                check("extra time")
                return
            }
            if (c <= 4) {
                val nCalls = r.rec.calls.size
                val nFacts = r.rec.updateFactsCount
                penPushed = false
                ctl.onPenaltiesChosen()
                if (ctl.getState() != Id.SHOOTOUT) fail("Penalties")
                // Entering the Shootout makes no lifecycle call and no knockout push; the
                // state change refreshes the live facts only.
                if (r.rec.calls.size != nCalls) fail("Penalties made a recorder call")
                if (r.rec.updateFactsCount > nFacts + 1) fail("Penalties pushed facts more than once")
                sawShootout = true
                check("penalties")
                return
            }
            ctl.onEndMatchConfirmed()
            check("end match")
        }

        fun shootout() {
            val kicks = rng.next() % 12
            for (i in 0 until kicks) {
                if (rng.next() % 4 == 0) sideStep()
                step++
                val sh = ctl.shootout()!!
                if (rng.next() % 5 == 0) {
                    if (ctl.onUndoKick()) penPushed = true
                } else {
                    val n = sh.size()
                    ctl.onKick(rng.bool(), rng.bool())
                    if (sh.size() != n) penPushed = true
                }
                check("kick")
            }
            if (rng.next() % 5 == 0) {
                finish(false)
                return
            }
            step++
            ctl.onEndShootoutConfirmed()
            penPushed = true
            check("end shootout")
        }

        fun summary() {
            step++
            ctl.onSummaryDone()
            if (ctl.getState() != Id.SAVE_MENU) fail("SAVE_MENU")
            sideSteps(3)
            if (resumes < wantResumes) {
                resumes++
                step++
                ctl.onResumeChosen()
                check("resume")
                return
            }
            finish(true)
        }

        fun run() {
            for (i in 0 until MAX_STEPS) {
                step++
                when (ctl.getState()) {
                    Id.PRE_MATCH -> {
                        if (endedVia >= 0) return
                        sideSteps(3)
                        koAtKick = ko
                        kicked = true
                        step++
                        ctl.onButton()
                        if (ctl.getState() != Id.PLAYING) fail("kickoff")
                        check("kickoff")
                        inPeriod()
                    }
                    Id.HALFTIME -> {
                        sideSteps(3)
                        step++
                        if (rng.next() % 8 == 0) {
                            ctl.onEndMatchConfirmed()
                            check("end at halftime")
                        } else {
                            ctl.onButton()
                            if (ctl.getState() != Id.PLAYING) fail("kickoff")
                            check("kickoff")
                            inPeriod()
                        }
                    }
                    Id.PLAYING, Id.PAUSED -> inPeriod()
                    Id.FULL_TIME -> fullTime()
                    Id.SHOOTOUT -> shootout()
                    Id.SUMMARY -> summary()
                    else -> fail("unexpected state")
                }
            }
            fail("loop ended without Save or exit")
        }
    }

    private fun runRange(from: Int, to: Int) {
        val cov = BooleanArray(5)
        for (i in from until to) {
            val r = KfRun(SEED_BASE + i)
            r.run()
            cov[0] = cov[0] || !r.koAtKick
            cov[1] = cov[1] || (r.koAtKick && r.sawShootout)
            cov[2] = cov[2] || (r.koAtKick && r.sawEt)
            if (r.endedVia >= 0) cov[3 + r.endedVia] = true
        }
        assertTrue(cov.all { it }, "seeds $from..$to coverage gap ${cov.toList()}")
    }

    @Test
    fun knockoutFields() {
        runRange(0, 50)
        runRange(50, 100)
    }

    private fun ControllerRig.playHalf() {
        ctl.onButton()
        time.advance(10 * 60000L)
        ctl.tick()
        ctl.onEndHalfConfirmed()
        time.advance(2 * 60000L)
        ctl.tick()
    }

    private fun ControllerRig.ko() = listOf(rec.facts?.etLen, rec.facts?.penHome, rec.facts?.penAway)

    @Test
    fun knockoutFieldsExamples() {
        // (0, 255, 255)
        var r = ControllerRig()
        r.ctl.applyHalfLength(10)
        r.ctl.applyKnockout(true)
        r.playHalf()
        r.playHalf()
        assertEquals(Id.FULL_TIME, r.ctl.getState(), "ex1: no FULL_TIME")
        r.ctl.onEndMatchConfirmed()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(listOf<Int?>(0, 255, 255), r.ko(), "ex1")

        // (et, 0, 0)
        r = ControllerRig()
        r.ctl.applyHalfLength(10)
        r.ctl.applyEtLength(8)
        r.ctl.applyKnockout(true)
        r.playHalf()
        r.playHalf()
        r.ctl.onExtraTimeChosen()
        r.playHalf()
        r.playHalf()
        assertEquals(Id.FULL_TIME, r.ctl.getState(), "ex2: no FULL_TIME after ET")
        r.ctl.onPenaltiesChosen()
        r.ctl.onKick(true, false)
        r.ctl.onKick(false, false)
        r.ctl.onEndShootoutConfirmed()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(listOf<Int?>(8, 0, 0), r.ko(), "ex2")

        // Knockout on after kickoff: no knockout facts, even through a Shootout.
        r = ControllerRig()
        r.ctl.applyHalfLength(10)
        r.ctl.applyKnockout(false)
        r.ctl.onButton()
        r.ctl.applyKnockout(true)
        r.time.advance(10 * 60000L)
        r.ctl.tick()
        r.ctl.onEndHalfConfirmed()
        r.playHalf()
        if (r.ctl.getState() == Id.FULL_TIME) {
            r.ctl.onPenaltiesChosen()
            r.ctl.onKick(true, true)
            r.ctl.onEndShootoutConfirmed()
        } else if (r.ctl.getState() == Id.PAUSED || r.ctl.getState() == Id.PLAYING) {
            fail("ex3: still playing")
        }
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(false, r.rec.createdFields?.knockoutFields)
        assertEquals(listOf<Int?>(null, null, null), r.ko(), "ex3")
    }
}
