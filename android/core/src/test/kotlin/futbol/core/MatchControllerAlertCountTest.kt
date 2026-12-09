package futbol.core

import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals

// Port of garmin/test/MatchControllerAlertCountTest.mc: alertCount() starts at 0, goes up by
// one each time tick() fires the end-of-half alert (with AlertPort.endOfHalf), does not change
// on later ticks and is never reset.
class MatchControllerAlertCountTest {
    @Test
    fun alertCountTracksEndOfHalfAlerts() {
        val r = ControllerRig()
        val ctl = r.ctl
        val halfMs = r.settings.halfLength() * 60000L
        assertEquals(0, ctl.alertCount(), "starts at 0")
        ctl.onButton()
        r.time.advance(halfMs - 1000)
        ctl.tick()
        assertEquals(0, ctl.alertCount(), "no alert before Half Length")
        r.time.advance(1000)
        ctl.tick()
        assertEquals(1, ctl.alertCount(), "1 after the alert fires")
        assertEquals(1, r.alr.endOfHalfCount, "alert port called once")
        r.time.advance(5000)
        ctl.tick()
        ctl.tick()
        assertEquals(1, ctl.alertCount(), "unchanged by later ticks")
        ctl.onEndHalfConfirmed()
        assertEquals(MatchState.Id.HALFTIME, ctl.getState(), "in Halftime")
        ctl.onButton()
        assertEquals(1, ctl.alertCount(), "not reset by the next Period")
        r.time.advance(halfMs)
        ctl.tick()
        assertEquals(2, ctl.alertCount(), "2 after the second half's alert")
        assertEquals(2, r.alr.endOfHalfCount, "alert port called twice")
    }
}
