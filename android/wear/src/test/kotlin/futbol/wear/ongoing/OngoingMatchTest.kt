package futbol.wear.ongoing

import android.app.NotificationManager
import org.robolectric.RuntimeEnvironment
import androidx.wear.ongoing.OngoingActivity
import androidx.wear.ongoing.Status
import futbol.core.MatchState
import futbol.wear.MainActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

/**
 * Requirements 4.1, 4.3: the Ongoing Activity carries a chronometer status for the Match Clock
 * (count up or down per settings, stopped outside Playing/Paused), opens MainActivity and is
 * updated only when the chip would change.
 */
@RunWith(RobolectricTestRunner::class)
class OngoingMatchTest {
    private val ctx = RuntimeEnvironment.getApplication()
    private val nowRt = 5_000_000L

    private fun clockPart(s: ClockStatus) = OngoingMatch.status(s).getPart("clock") as Status.TimerOrStopwatchPart

    @Test
    fun countUpStatusPerState() {
        val m = TestMatch(clockDown = false)
        m.c.onButton()
        m.advance(61_000)
        var s = ClockStatus.of(m.c, false, nowRt)
        assertEquals(MatchState.Id.PLAYING, m.c.getState())
        assertEquals("1H", s.label)
        assertTrue(s.running)
        assertFalse(s.countDown)
        assertEquals(61_000L, s.valueMs)
        var p = clockPart(s)
        assertFalse(p.isCountDown)
        assertFalse(p.isPaused)
        assertEquals(nowRt - 61_000, p.timeZeroMillis)

        m.c.onButton() // Paused = Sideline: the Match Clock keeps running
        assertEquals(MatchState.Id.PAUSED, m.c.getState())
        assertTrue(ClockStatus.of(m.c, false, nowRt).running)

        m.c.onButton()
        m.c.onEndHalfConfirmed() // Halftime: clock stopped
        assertEquals(MatchState.Id.HALFTIME, m.c.getState())
        s = ClockStatus.of(m.c, false, nowRt)
        assertFalse(s.running)
        p = clockPart(s)
        assertTrue(p.isPaused)
        assertEquals(nowRt, p.pausedAtMillis)
        assertEquals(61_000L, p.pausedAtMillis - p.timeZeroMillis)

        m.c.onButton() // second half
        assertEquals("2H", ClockStatus.of(m.c, false, nowRt).label)
    }

    @Test
    fun countDownUntilThePeriodLengthThenUp() {
        val m = TestMatch(clockDown = true, halfLen = 45)
        m.c.onButton()
        m.advance(10 * 60_000L)
        var s = ClockStatus.of(m.c, true, nowRt)
        assertTrue(s.countDown)
        assertEquals(35 * 60_000L, s.valueMs)
        val p = clockPart(s)
        assertTrue(p.isCountDown)
        assertEquals(nowRt + 35 * 60_000L, p.timeZeroMillis)

        m.advance(36 * 60_000L) // 46:00, in stoppage
        s = ClockStatus.of(m.c, true, nowRt)
        assertFalse(s.countDown)
        assertEquals(46 * 60_000L, s.valueMs)
        assertFalse(clockPart(s).isCountDown)
    }

    @Test
    fun sameAsIgnoresTheTickButNotChanges() {
        val a = ClockStatus("1H", false, true, nowRt, 61_000)
        assertTrue(a.sameAs(a.copy(nowMs = nowRt + 1_000, valueMs = 62_000))) // same time zero
        assertFalse(a.sameAs(a.copy(running = false)))
        assertFalse(a.sameAs(a.copy(countDown = true)))
        assertFalse(a.sameAs(a.copy(label = "2H")))
        val stopped = a.copy(running = false)
        assertTrue(stopped.sameAs(stopped.copy(nowMs = nowRt + 5_000)))
        assertFalse(a.sameAs(null))
    }

    @Test
    fun notificationCarriesTheOngoingActivityAndOpensMainActivity() {
        val om = OngoingMatch(ctx)
        val s = ClockStatus("1H", false, true, nowRt, 0)
        val n = om.notification(s)
        assertTrue(n.flags and android.app.Notification.FLAG_ONGOING_EVENT != 0)
        val open = shadowOf(n.contentIntent).savedIntent
        assertEquals(MainActivity::class.java.name, open.component?.className)
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.notify(OngoingMatch.NOTIFICATION_ID, n) // what startForeground posts

        val oa = OngoingActivity.recoverOngoingActivity(ctx)
        assertNotNull(oa)
        assertEquals(MainActivity::class.java.name, shadowOf(oa!!.touchIntent).savedIntent.component?.className)
        assertEquals(nowRt, (oa.status!!.getPart("clock") as Status.TimerOrStopwatchPart).timeZeroMillis)

        // A tick with the same time zero does not re-post; a state change does.
        assertFalse(om.update(s.copy(nowMs = nowRt + 1_000, valueMs = 1_000)))
        val halftime = s.copy(running = false, nowMs = nowRt + 2_000, valueMs = 2_000)
        assertTrue(om.update(halftime))
        val part = OngoingActivity.recoverOngoingActivity(ctx)!!.status!!.getPart("clock") as Status.TimerOrStopwatchPart
        assertTrue(part.isPaused)

        om.stop()
        assertFalse(om.update(s.copy(label = "2H"))) // nothing to update after the Match ended
    }
}
