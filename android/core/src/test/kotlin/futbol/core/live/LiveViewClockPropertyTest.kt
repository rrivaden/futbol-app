package futbol.core.live

// Feature: multi-platform-watch-apps, Property 14: Live view clock
//
// For any valid status and any time since receipt Δ, LiveView.present shows the clock at
// clockMs + Δ when clockRunning and clockMs otherwise while Δ < 30 s, and "Watch not connected"
// with the clock stopped when Δ ≥ 30 s; missing values show "--".
// **Validates: Requirements 19.4, 19.5**
import futbol.core.Format
import futbol.core.MatchState
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LiveViewClockPropertyTest {
    private companion object {
        const val SEED_BASE = 101000
        const val ITERATIONS = 2000
    }

    private fun status(rng: Prng): LiveStatus {
        val len = rng.intIn(1, 60) * 60_000L
        val clock = rng.intIn(0, 4 * 3600) * 1000L + rng.intIn(0, 999)
        val score = rng.bool()
        return LiveStatus(
            seq = rng.intIn(0, 100000).toLong(),
            state = rng.pick(MatchState.Id.entries.filter { it != MatchState.Id.PRE_MATCH }),
            period = rng.intIn(1, 4),
            clockMs = clock,
            clockRunning = rng.bool(),
            countDown = rng.bool(),
            periodLengthMs = len,
            stoppageMs = maxOf(0L, clock - len),
            home = if (score) rng.intIn(0, 255) else null,
            away = if (score) rng.intIn(0, 255) else null,
            playingMs = rng.intIn(0, 6 * 3600) * 1000L,
            onPitch = rng.bool(),
            distanceM = if (rng.intIn(0, 3) == 0) null else rng.intIn(0, 50000).toDouble(),
            hr = if (rng.intIn(0, 3) == 0) null else rng.intIn(20, 250),
        )
    }

    @Test
    fun clockAndConnection() {
        var lost = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val s = status(rng)
            assertTrue(LiveStatusCodec.decode(LiveStatusCodec.encode(s)) is LiveStatusCodec.Decoded.Ok, "seed=$seed step=valid")
            val d = when (rng.intIn(0, 4)) {
                0 -> rng.pick(listOf(0L, 29_999L, 30_000L, 30_001L))
                else -> rng.intIn(0, 120_000).toLong()
            }
            val v = LiveView.present(s, d)
            val where = "seed=$seed step=present delta=$d status=$s"
            val connected = d < 30_000
            assertEquals(connected, v.connected, where)
            assertEquals(if (connected) null else "Watch not connected", v.notConnectedText, where)
            val want = if (!s.clockRunning) s.clockMs else s.clockMs + minOf(d, 30_000L)
            assertEquals(want, v.shownClockMs, where)
            assertEquals(Format.mmss(Format.displayClockMs(want, s.periodLengthMs, s.countDown)), v.clockText, where)
            if (!connected) {
                lost++
                // Stopped: any later Δ shows the same clock.
                assertEquals(v.shownClockMs, LiveView.present(s, d + rng.intIn(0, 60_000)).shownClockMs, where)
            }
            assertEquals(s.distanceM == null, v.distanceText == "--", where)
            assertEquals(s.hr == null, v.hrText == "--", where)
            if (s.home == null) {
                assertNull(v.homeScoreText, where)
                assertNull(v.awayScoreText, where)
            } else {
                assertEquals(s.home.toString(), v.homeScoreText, where)
                assertEquals(s.away.toString(), v.awayScoreText, where)
            }
        }
        assertTrue(lost > ITERATIONS / 10, "lost $lost")
        val none = LiveView.present(null, 0)
        assertEquals("--", none.clockText)
        assertEquals("--", none.hrText)
        assertNull(none.shownClockMs)
    }
}
