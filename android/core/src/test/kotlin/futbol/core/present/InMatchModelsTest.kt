package futbol.core.present

import futbol.core.GpsQuality
import futbol.core.HrZones
import futbol.core.MatchState.Id
import futbol.core.Periods
import futbol.core.Theme
import futbol.core.UnitSystem
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// DataPageModel (garmin/source/ui/DataPageView.mc `_drawPrimary` 205-244, `_drawRing` 248-268,
// `_drawSecondary` 330-353), SidelineModel (PausedView.mc onUpdate 120-160, `_drawPeriod`
// 163-182) and BreakModel (HalftimeView.mc onUpdate 89-149, `_refreshText` 152-163).
class InMatchModelsTest {
    private fun rig(scoreOn: Boolean = true) = ControllerRig(scoreOn = scoreOn).also { it.ctl.applyHalfLength(2) }

    @Test
    fun primaryPageMidHalf() {
        val r = rig()
        r.ctl.applyClockDown(false) // the default is count down
        r.met.gps = GpsQuality.OK
        r.met.distanceM = 1234.0
        r.met.hr = 150
        r.ctl.onButton()
        r.run(30000)
        r.ctl.onGoal(true)
        val p = DataPageModel.build(r.ctl, r.settings, zones = HrZones.fromMaxHr(190)).primary
        assertEquals(0.25, p.ringFraction, 1e-9)
        assertFalse(p.inStoppage)
        assertFalse(p.noGps)
        assertTrue(p.scoreShown)
        assertEquals("1", p.homeScoreText)
        assertEquals("0", p.awayScoreText)
        assertEquals("1H", p.periodLabel)
        assertEquals("00:30", p.clockText)
        assertFalse(p.countingDown)
        assertNull(p.stoppageText)
        assertEquals("1.23 km", p.distanceText)
        assertEquals("150", p.hrText)
        assertEquals(Theme.zoneColor(p.hrZone), p.hrZoneColor)
    }

    @Test
    fun primaryPageStoppageCountDownAndMissingValues() {
        val r = rig(scoreOn = false)
        r.ctl.applyClockDown(true)
        r.ctl.onButton()
        r.run(30000)
        var p = DataPageModel.build(r.ctl, r.settings).primary
        assertEquals("01:30", p.clockText) // remaining time before Half Length
        assertTrue(p.countingDown)
        assertEquals("left", p.countDownText)
        assertTrue(p.noGps)
        assertFalse(p.scoreShown)
        assertNull(p.homeScoreText)
        assertEquals("-- km", p.distanceText) // Garmin page 0 keeps the unit
        assertEquals("--", p.hrText)
        assertEquals(Theme.Role.MUTED, p.hrZoneColor)
        r.run(135000)
        p = DataPageModel.build(r.ctl, r.settings, distUnits = UnitSystem.STATUTE).primary
        assertTrue(p.inStoppage)
        assertEquals(1.0, p.ringFraction)
        assertFalse(p.countingDown)
        assertEquals("02:45", p.clockText)
        assertEquals("+00:45", p.stoppageText)
        assertEquals("-- mi", p.distanceText)
    }

    @Test
    fun secondaryPage() {
        val r = rig()
        r.met.speedMps = 5.0
        r.met.maxSpeedMps = 7.0
        r.met.calories = 321
        r.ctl.onButton()
        r.run(20000)
        r.ctl.setLocked(true)
        val s = DataPageModel.build(r.ctl, r.settings).secondary
        assertEquals("Playing Time", s.playingTimeLabel)
        assertEquals("00:20", s.playingTimeText)
        assertEquals("18.0", s.speedText)
        assertEquals("km/h", s.speedUnit)
        assertEquals("25.2", s.maxSpeedText)
        assertEquals("Max km/h", s.maxSpeedUnit)
        assertEquals("321", s.caloriesText)
        assertEquals("kcal", s.caloriesUnit)
        assertTrue(s.locked)
        val st = DataPageModel.build(r.ctl, r.settings, speedUnits = UnitSystem.STATUTE).secondary
        assertEquals("mph", st.speedUnit)
        assertEquals("11.2", st.speedText)
    }

    @Test
    fun sidelineScreen() {
        val r = rig()
        r.ctl.onButton()
        r.run(130000)
        r.ctl.onButton() // Paused
        assertEquals(Id.PAUSED, r.ctl.getState())
        val m = SidelineModel.build(r.ctl, r.settings)
        assertEquals("Sideline", m.title)
        assertEquals("1H", m.periodLabel)
        assertEquals("+00:10", m.stoppageText)
        assertFalse(m.countingDown)
        assertEquals("02:10", m.clockText)
        assertEquals("Resume", m.resumeLabel)
        assertEquals("Stop", m.stopLabel)
        assertEquals("End 1st half", m.endHalfLabel)
    }

    @Test
    fun breakScreens() {
        val r = rig()
        r.ctl.applyKnockout(true)
        r.met.distanceM = 3210.0
        r.met.hr = 140
        r.ctl.onButton()
        r.run(60000)
        r.ctl.onEndHalfConfirmed()
        r.run(5000)
        val b = BreakModel.build(r.ctl)
        assertEquals(Periods.BreakKind.BREAK_HALF_TIME, b.kind)
        assertEquals("HALF TIME", b.title)
        assertEquals("00:05", b.durationText)
        assertEquals("01:00", b.playingTimeText)
        assertEquals("00:00", b.sidelineText)
        assertEquals("avg", b.avgLabel)
        assertEquals("2nd half", b.nextPeriodName)
        assertNull(b.scoreText)
        r.ctl.onButton()
        r.ctl.onGoal(false)
        r.run(120000)
        r.ctl.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, r.ctl.getState())
        val ft = BreakModel.build(r.ctl)
        assertEquals("FULL TIME", ft.title)
        assertEquals("0-1", ft.scoreText)
        assertNull(ft.durationText)
        assertNull(ft.playingTimeText)
        assertNull(ft.nextPeriodName)
    }
}
