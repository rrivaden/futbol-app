package futbol.core.live

// Feature: multi-platform-watch-apps, Property 13: Live scheduling
//
// For any timeline of ticks, intents and lease open/close messages, LiveScheduler sends only while
// a Match is in progress and the lease is valid, sends at every immediate event (score, Sideline
// flag, Period start or end, Kick, Summary entry) and whenever 10 s passed since the last send,
// and never otherwise. The oracle below is written from design "Live match view" (Scheduling),
// reading the controller directly.
// **Validates: Requirements 19.1, 19.2**
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.MatchDriver
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class LiveSchedulerPropertyTest {
    private companion object {
        const val SEED_BASE = 100000
        const val ITERATIONS = 150
        const val STEPS = 250
    }

    /** Independent model of the scheduling rules. */
    private class Oracle {
        var openAt: Long? = null
        var closed = false
        var sentThisLease = false
        var lastSendAt = 0L
        var last: List<Any?>? = null
        var seq = 0L
        val reasons = HashMap<String, Int>()

        fun valid(now: Long) = openAt != null && !closed && now - openAt!! < 30_000

        fun lease(open: Boolean, now: Long) {
            if (open) {
                if (!valid(now)) sentThisLease = false
                openAt = now
                closed = false
            } else closed = true
        }

        private fun facts(c: MatchController): List<Any?> {
            val st = c.getState()
            return listOf(c.homeScore(), c.awayScore(), st == MatchState.Id.PAUSED, c.getPeriod(),
                st == MatchState.Id.PLAYING || st == MatchState.Id.PAUSED, c.shootoutKicks().size)
        }

        fun poll(c: MatchController, now: Long): Long? {
            val st = c.getState()
            if (st == MatchState.Id.PRE_MATCH || !valid(now)) return null
            val f = facts(c)
            val prev = last
            val reason = when {
                !sentThisLease || prev == null -> "lease"
                prev.subList(0, 6) != f -> "event"
                st == MatchState.Id.SUMMARY && prev[6] != MatchState.Id.SUMMARY -> "summary"
                now - lastSendAt >= 10_000 -> "cadence"
                else -> return null
            }
            reasons[reason] = (reasons[reason] ?: 0) + 1
            sentThisLease = true
            lastSendAt = now
            last = f + st
            return ++seq
        }
    }

    @Test
    fun schedulerMatchesOracle() {
        val total = HashMap<String, Int>()
        var refused = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val driver = MatchDriver(rng)
            val r = ControllerRig(scoreOn = rng.intIn(0, 4) != 0)
            r.settings.setHalfLength(rng.intIn(1, 5))
            r.settings.setKnockout(rng.bool())
            val sched = LiveScheduler()
            val oracle = Oracle()
            for (step in 0 until STEPS) {
                val st = r.ctl.getState()
                val op = when {
                    st == MatchState.Id.PRE_MATCH -> if (rng.intIn(0, 2) == 0) MatchDriver.Op("button") else MatchDriver.Op("tick", ms = rng.intIn(1, 15) * 1000L)
                    rng.intIn(0, 7) == 0 -> driver.finishOp(st)
                    else -> driver.next()
                }
                MatchDriver.run(r, op)
                val now = r.time.nowMs()
                when (rng.intIn(0, 9)) {
                    0, 1, 2 -> { sched.onLease(true, now); oracle.lease(true, now) }
                    3 -> if (rng.intIn(0, 3) == 0) { sched.onLease(false, now); oracle.lease(false, now) }
                }
                val want = oracle.poll(r.ctl, now)
                val got = sched.poll(LiveScheduler.Snapshot.of(r.ctl), now)
                assertEquals(want, got, "seed=$seed step=$step op=${op.name} t=$now state=${r.ctl.getState()}")
                if (want == null && r.ctl.getState() != MatchState.Id.PRE_MATCH) refused++
            }
            for ((k, v) in oracle.reasons) total[k] = (total[k] ?: 0) + v
        }
        for (k in listOf("lease", "event", "summary", "cadence")) assertTrue((total[k] ?: 0) > 10, "coverage $k: $total")
        assertTrue(refused > 100, "refused $refused")
    }
}
