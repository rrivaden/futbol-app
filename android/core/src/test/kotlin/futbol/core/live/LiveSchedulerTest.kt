package futbol.core.live

import futbol.core.MatchState.Id
import futbol.core.live.LiveScheduler.Snapshot
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** LiveScheduler lease, cadence and immediate events (task 6.23; design "Live match view"). */
class LiveSchedulerTest {
    private val playing = Snapshot(Id.PLAYING, 0, 0, true, 1, true, 0)

    @Test
    fun noSendWithoutLeaseOrMatch() {
        val s = LiveScheduler()
        assertNull(s.poll(playing, 0))
        s.onLease(true, 0)
        assertNull(s.poll(playing.copy(state = Id.PRE_MATCH, period = 0, periodOpen = false), 1000))
        assertEquals(1L, s.poll(playing, 2000))
    }

    @Test
    fun cadenceAndLeaseExpiry() {
        val s = LiveScheduler()
        s.onLease(true, 0)
        assertEquals(1L, s.poll(playing, 0))
        assertNull(s.poll(playing, 9999))
        assertEquals(2L, s.poll(playing, 10000))
        assertNull(s.poll(playing, 19999))
        assertEquals(3L, s.poll(playing, 20000))
        assertNull(s.poll(playing, 29999))
        // 30 s after the last open the lease has ended, even with an immediate event.
        assertNull(s.poll(playing.copy(home = 1), 30000))
        // A new open starts a new lease and sends at once.
        s.onLease(true, 31000)
        assertEquals(4L, s.poll(playing, 31000))
    }

    @Test
    fun keepaliveExtendsAndCloseEnds() {
        val s = LiveScheduler()
        s.onLease(true, 0)
        assertEquals(1L, s.poll(playing, 0))
        s.onLease(true, 5000)
        assertNull(s.poll(playing, 5000))
        assertEquals(2L, s.poll(playing, 34999))
        assertNull(s.poll(playing, 35000))
        s.onLease(true, 36000)
        s.onLease(false, 37000)
        assertNull(s.poll(playing.copy(home = 1), 37000))
        s.onLease(true, 38000)
        assertEquals(3L, s.poll(playing, 38000))
    }

    @Test
    fun immediateEvents() {
        val events = listOf(
            playing.copy(home = 1), playing.copy(away = 1), playing.copy(state = Id.PAUSED, onPitch = false),
            playing.copy(state = Id.HALFTIME, periodOpen = false), playing.copy(period = 2),
            playing.copy(state = Id.SHOOTOUT, periodOpen = false), playing.copy(kicks = 1),
            playing.copy(state = Id.SUMMARY, periodOpen = false),
        )
        for (e in events) {
            val s = LiveScheduler()
            s.onLease(true, 0)
            assertEquals(1L, s.poll(playing, 0))
            assertEquals(2L, s.poll(e, 1000), "event $e")
            assertNull(s.poll(e, 2000), "no change after $e")
        }
        // Summary to Save menu is not an event; nothing is sent after Save (PreMatch).
        val s = LiveScheduler()
        s.onLease(true, 0)
        val summary = playing.copy(state = Id.SUMMARY, periodOpen = false)
        assertEquals(1L, s.poll(summary, 0))
        assertNull(s.poll(summary.copy(state = Id.SAVE_MENU), 1000))
        assertNull(s.poll(summary.copy(state = Id.PRE_MATCH), 10000))
    }
}
