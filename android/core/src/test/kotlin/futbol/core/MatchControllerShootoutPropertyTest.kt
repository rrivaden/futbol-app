package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerShootoutPropertyTest.mc.
// Property 8 (extra-time-and-penalties task 5.6; Req 5.4, 5.10, 6.1, 6.3, 6.7): Decided banner
// once per change. One iteration: random Knockout at kickoff (Knockout is always on at the End
// half of Period 2, so Penalties is offered), SHOOTOUT, then up to 60 random Kick, Undo kick and
// lock toggle steps. A reference Shootout is kept in step with every accepted Kick and undo;
// each step checks the decided alert, decidedCount(), goalTick, the knockout fact writes, the
// lock and the state. Cap iterations (every 4th seed) start with 28 home Kicks so the 30-Kick
// cap is reached. Same seeds (56000 + 0..99), draw order and splits as the Garmin test.
// Re-expressed: a Garmin "setKnockoutFields" recorder call is a fact update here
// (`updateFactsCount` delta), and `rec.etLen/penHome/penAway` read `rec.facts`. Lifecycle
// calls (`rec.calls`) must not change on any step (Garmin's single call log held both).
// **Validates: Requirements 5.4, 5.10, 6.1, 6.3, 6.7 (extra-time-and-penalties)**
class MatchControllerShootoutPropertyTest {
    private class Fail(msg: String) : Exception(msg)

    private class SoPropRun(val seed: Int, val capMode: Boolean) {
        val rng = Prng(seed)
        val ko = rnd(2) == 0 // Knockout at kickoff
        val r = ControllerRig().also {
            it.ctl.applyHalfLength(6) // ET Length is 1..Half Length
            it.ctl.applyEtLength(5)
            it.ctl.applyKnockout(ko)
        }
        val ref = Shootout()
        var step = 0
        var locked = false
        var base = 0 // decidedCount() at SHOOTOUT
        var changes = 0 // undecided-to-decided steps so far
        var ticks = 0 // accepted Kicks so far
        var sawDecided = false
        var sawLockedKick = false
        var sawCap = false
        var sawUndo = false

        /** High bits of the LCG: its low bits have short periods. */
        fun rnd(k: Int): Int = (rng.next() shr 8) % k

        fun fail(msg: String): Nothing = throw Fail(
            "seed $seed step $step ko $ko locked $locked ref ${ref.score(true)}/${ref.kicks(true)}-" +
                "${ref.score(false)}/${ref.kicks(false)}: $msg",
        )

        fun playPeriod(ms: Long) {
            r.ctl.onButton()
            r.time.advance(ms)
            r.ctl.onEndHalfConfirmed()
            r.time.advance(30000)
        }

        fun toShootout() {
            playPeriod(60000)
            r.ctl.applyKnockout(true)
            playPeriod(60000)
            r.ctl.onPenaltiesChosen()
            if (r.ctl.getState() != Id.SHOOTOUT) fail("not SHOOTOUT: ${r.ctl.getState()}")
            base = r.ctl.decidedCount()
        }

        /** op: 0 Kick, 1 Undo kick, 2 lock toggle. */
        fun doStep(op: Int, home: Boolean, scored: Boolean) {
            step++
            val c = r.ctl
            val a = r.alr
            val calls = r.rec.calls.size
            val facts = r.rec.updateFactsCount
            val gpsCalls = r.gps.enableCalls + r.gps.disableCalls
            val eoh = a.endOfHalfCount
            val wasDecided = ref.isDecided()
            var accepted = false
            when (op) {
                0 -> {
                    c.onKick(home, scored)
                    if (locked) {
                        sawLockedKick = true
                    } else {
                        accepted = ref.add(home, scored)
                        if (accepted) ticks++ else sawCap = true
                    }
                }
                1 -> {
                    val got = c.onUndoKick()
                    accepted = ref.undo()
                    if (got != accepted) fail("onUndoKick $got")
                    sawUndo = sawUndo || accepted
                }
                else -> {
                    locked = !locked
                    c.setLocked(locked)
                    if (c.isLocked() != locked) fail("setLocked $locked not accepted")
                }
            }
            if (accepted && !wasDecided && ref.isDecided()) {
                changes++
                sawDecided = true
            }

            if (c.getState() != Id.SHOOTOUT) fail("state ${c.getState()}")
            val sh = c.shootout() ?: fail("no Shootout")
            if (sh.kicks(true) != ref.kicks(true) || sh.kicks(false) != ref.kicks(false) ||
                sh.score(true) != ref.score(true) || sh.score(false) != ref.score(false)
            ) {
                fail("Shootout ${sh.score(true)}/${sh.kicks(true)}-${sh.score(false)}/${sh.kicks(false)}")
            }
            if (sh.isDecided() != ref.isDecided()) fail("isDecided ${sh.isDecided()}")
            if (a.shootoutDecidedCount != changes || c.decidedCount() != base + changes) {
                fail("decided alerts ${a.shootoutDecidedCount} count ${c.decidedCount()} expected $changes / ${base + changes}")
            }
            if (a.goalTickCount != ticks) fail("goalTick ${a.goalTickCount} expected $ticks")
            if (a.endOfHalfCount != eoh || r.gps.enableCalls + r.gps.disableCalls != gpsCalls) {
                fail("endOfHalf or GPS call")
            }
            // Recorder: one knockout fact write per accepted Kick or undo when Knockout was on at
            // kickoff, nothing else; no lifecycle call on any step.
            if (r.rec.calls.size != calls) fail("lifecycle calls ${r.rec.calls.drop(calls)} op $op")
            val want = facts + if (accepted && ko) 1 else 0
            if (r.rec.updateFactsCount != want) {
                fail("fact updates ${r.rec.updateFactsCount - facts} op $op accepted $accepted")
            }
            if (accepted && ko) {
                val f = r.rec.facts
                if (f?.etLen != 0 || f.penHome != ref.score(true) || f.penAway != ref.score(false)) {
                    fail("knockout facts ${f?.etLen},${f?.penHome},${f?.penAway}")
                }
            }
        }

        fun run() {
            toShootout()
            var randomOps = OPS
            if (capMode) {
                for (i in 0 until CAP_PREFILL) doStep(0, true, rnd(2) == 0)
                randomOps = OPS - CAP_PREFILL
            }
            for (i in 0 until randomOps) {
                val x = rnd(10)
                val op = if (x < 6) 0 else if (x < 8) 1 else 2
                // Cap iterations favour home Kicks so the 31st is tried.
                val home = if (capMode) rnd(10) < 8 else rnd(2) == 0
                doStep(op, home, rnd(2) == 0)
            }
        }
    }

    /**
     * Runs seeds [from, to); every 4th seed is a cap iteration. Coverage: a decided change, a
     * locked Kick, a capped Kick and an accepted undo are reached in every range.
     */
    private fun runRange(from: Int, to: Int) {
        val errors = mutableListOf<String>()
        var decided = false
        var lockedKick = false
        var cap = false
        var undo = false
        for (i in from until to) {
            val p = SoPropRun(SEED_BASE + i, i % 4 == 0)
            try {
                p.run()
            } catch (e: Fail) {
                errors.add(e.message ?: "")
            }
            decided = decided || p.sawDecided
            lockedKick = lockedKick || p.sawLockedKick
            cap = cap || p.sawCap
            undo = undo || p.sawUndo
        }
        if (!decided || !lockedKick || !cap || !undo) {
            errors.add("seeds $from..$to coverage: decided $decided lockedKick $lockedKick cap $cap undo $undo")
        }
        if (errors.isNotEmpty()) fail(errors.joinToString("\n"))
    }

    // Feature: extra-time-and-penalties, Property 8: Decided banner once per change
    @Test fun decidedBannerA() = runRange(0, 25)

    @Test fun decidedBannerB() = runRange(25, 50)

    @Test fun decidedBannerC() = runRange(50, 75)

    @Test fun decidedBannerD() = runRange(75, 100)

    private companion object {
        const val SEED_BASE = 56000
        const val OPS = 60
        const val CAP_PREFILL = 28
    }
}
