package futbol.core.live

import futbol.core.MatchState.Id
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** LiveView labels, local clock and "Watch not connected" (task 6.23; design "Live match view"). */
class LiveViewTest {
    private val s = LiveStatus(3, Id.PLAYING, 1, 600_000, true, false, 2_700_000, 0, 1, 2, 600_000, true, 1234.5, 150)

    @Test
    fun labelsPerState() {
        fun label(st: Id, p: Int) = LiveView.present(s.copy(state = st, period = p), 0).periodLabel
        assertEquals("1H", label(Id.PLAYING, 1))
        assertEquals("2H", label(Id.PAUSED, 2))
        assertEquals("ET1", label(Id.PLAYING, 3))
        assertEquals("ET2", label(Id.PLAYING, 4))
        assertEquals("HALF TIME", label(Id.HALFTIME, 1))
        assertEquals("EXTRA TIME", label(Id.HALFTIME, 2))
        assertEquals("ET HALF TIME", label(Id.HALFTIME, 3))
        assertEquals("FULL TIME", label(Id.FULL_TIME, 2))
        assertEquals("PENALTIES", label(Id.SHOOTOUT, 4))
        assertEquals("Full time", label(Id.SUMMARY, 2))
        assertEquals("Full time", label(Id.SAVE_MENU, 2))
    }

    @Test
    fun valuesAsSent() {
        val v = LiveView.present(s.copy(onPitch = false, state = Id.PAUSED), 1000)
        assertTrue(v.connected)
        assertNull(v.notConnectedText)
        assertEquals("1", v.homeScoreText)
        assertEquals("2", v.awayScoreText)
        assertEquals("10:00", v.playingTimeText)
        assertEquals("Sideline", v.pitchText)
        assertEquals("1.23 km", v.distanceText)
        assertEquals("150", v.hrText)
        val off = LiveView.present(s.copy(home = null, away = null, distanceM = null, hr = null), 0)
        assertNull(off.homeScoreText)
        assertNull(off.awayScoreText)
        assertEquals("--", off.distanceText)
        assertEquals("--", off.hrText)
        assertEquals("On pitch", off.pitchText)
    }

    @Test
    fun clockAdvancesLocallyUntil30s() {
        assertEquals(600_000 + 29_999L, LiveView.present(s, 29_999).shownClockMs)
        assertEquals("10:29", LiveView.present(s, 29_999).clockText)
        val lost = LiveView.present(s, 30_000)
        assertFalse(lost.connected)
        assertEquals("Watch not connected", lost.notConnectedText)
        assertEquals(630_000L, lost.shownClockMs)
        assertEquals(630_000L, LiveView.present(s, 120_000).shownClockMs)
        // A stopped clock does not advance.
        assertEquals(600_000L, LiveView.present(s.copy(clockRunning = false), 20_000).shownClockMs)
    }

    @Test
    fun countDownAndStoppage() {
        val down = s.copy(countDown = true)
        assertEquals("35:00", LiveView.present(down, 0).clockText)
        assertNull(LiveView.present(down, 0).stoppageText)
        val late = s.copy(clockMs = 2_690_000, countDown = true)
        assertEquals("45:05", LiveView.present(late, 15_000).clockText)
        assertEquals("+00:05", LiveView.present(late, 15_000).stoppageText)
        assertNull(LiveView.present(late, 5_000).stoppageText)
    }

    @Test
    fun noStatus() {
        val v = LiveView.present(null, 0)
        assertFalse(v.connected)
        assertEquals("Watch not connected", v.notConnectedText)
        assertNull(v.shownClockMs)
        for (t in listOf(v.periodLabel, v.clockText, v.stoppageText, v.homeScoreText, v.awayScoreText, v.playingTimeText, v.pitchText, v.distanceText, v.hrText)) {
            assertEquals("--", t)
        }
    }
}
