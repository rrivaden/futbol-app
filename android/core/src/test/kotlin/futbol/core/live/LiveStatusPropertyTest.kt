package futbol.core.live

// Feature: multi-platform-watch-apps, Property 12: Live_Status from the read model, round-trip and valid
//
// For any reachable Match state, the status built by LiveStatusBuilder has the Period, clock,
// Stoppage, score, Playing Time, Sideline flag, distance and HR of the watch's read model and
// DataPageModel inputs at that moment, passes the Live_Status validation rules, and
// decode(encode(s)) == s; every mutated status outside a limit is rejected (with that field's rule).
// **Validates: Requirements 19.7, 19.8**
import futbol.core.MatchState
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.MatchDriver
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class LiveStatusPropertyTest {
    private companion object {
        const val SEED_BASE = 99000
        const val ITERATIONS = 120
        const val STEPS = 150
    }

    /** One field outside its limit and the rule that must reject it. */
    private fun mutate(rng: Prng, s: LiveStatus): Pair<LiveStatus, String> = when (rng.intIn(0, 10)) {
        0 -> s.copy(seq = -1L - rng.intIn(0, 9)) to "seq"
        1 -> s.copy(period = rng.pick(listOf(0, 5, -1))) to "period"
        2 -> s.copy(clockMs = rng.pick(listOf(-1L, LiveStatus.MAX_MS + 1))) to "clockMs"
        3 -> s.copy(periodLengthMs = rng.pick(listOf(59_999L, 3_600_001L, 0L))) to "periodLengthMs"
        4 -> s.copy(stoppageMs = s.clockMs + 1 + rng.intIn(0, 1000)) to "stoppageMs"
        5 -> s.copy(stoppageMs = -1) to "stoppageMs"
        6 -> (if (rng.bool()) s.copy(home = 256, away = s.away ?: 0) else s.copy(home = s.home ?: 0, away = -1)) to "score"
        7 -> s.copy(playingMs = rng.pick(listOf(-1L, LiveStatus.MAX_MS + 1))) to "playingMs"
        8 -> s.copy(distanceM = rng.pick(listOf(-0.5, 50_000.5))) to "distanceM"
        9 -> s.copy(hr = rng.pick(listOf(19, 251, 0))) to "hr"
        else -> s.copy(home = s.home ?: 1, away = null) to "score"
    }

    @Test
    fun statusMatchesReadModel() {
        var built = 0
        val states = HashSet<MatchState.Id>()
        var nullHr = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val driver = MatchDriver(rng)
            val r = ControllerRig(scoreOn = rng.intIn(0, 3) != 0)
            r.settings.setClockDown(rng.bool())
            r.settings.setHalfLength(rng.intIn(1, 45))
            r.settings.setKnockout(rng.bool())
            for (step in 0 until STEPS) {
                val st = r.ctl.getState()
                val op = when {
                    st == MatchState.Id.PRE_MATCH -> MatchDriver.Op("button")
                    rng.intIn(0, 9) == 0 -> driver.finishOp(st)
                    else -> driver.next()
                }
                MatchDriver.run(r, op)
                val c = r.ctl
                if (c.getState() == MatchState.Id.PRE_MATCH) continue
                val where = "seed=$seed step=$step op=${op.name} state=${c.getState()}"
                val s = LiveStatusBuilder.build(c, r.settings, step.toLong())
                built++
                states += s.state
                val snap = c.snapshot()
                assertEquals(c.getState(), s.state, where)
                assertEquals(c.getPeriod(), s.period, where)
                assertEquals(c.clockMs(), s.clockMs, where)
                assertEquals(c.clockRunning(), s.clockRunning, where)
                assertEquals(r.settings.clockDown(), s.countDown, where)
                assertEquals(c.periodLengthMs(), s.periodLengthMs, where)
                assertEquals(c.stoppageMs(), s.stoppageMs, where)
                assertEquals(if (c.scoreEnabled()) c.homeScore() else null, s.home, where)
                assertEquals(if (c.scoreEnabled()) c.awayScore() else null, s.away, where)
                assertEquals(c.totalPlayingMs(), s.playingMs, where)
                assertEquals(c.getState() != MatchState.Id.PAUSED, s.onPitch, where)
                assertEquals(snap.distanceM, s.distanceM, where)
                assertEquals(snap.hr?.takeIf { it in 20..250 }, s.hr, where)
                if (s.hr == null) nullHr++
                val bytes = LiveStatusCodec.encode(s)
                assertEquals(LiveStatusCodec.Decoded.Ok(s), LiveStatusCodec.decode(bytes), "$where ${String(bytes)}")
                val (bad, rule) = mutate(rng, s)
                assertEquals(LiveStatusCodec.Decoded.Rejected(rule), LiveStatusCodec.decode(LiveStatusCodec.encode(bad)), "$where mutated $bad")
            }
        }
        assertTrue(built > ITERATIONS * 50, "built $built")
        assertTrue(states.containsAll(MatchState.Id.entries - MatchState.Id.PRE_MATCH), "states $states")
        assertTrue(nullHr > 0, "no null HR")
    }
}
