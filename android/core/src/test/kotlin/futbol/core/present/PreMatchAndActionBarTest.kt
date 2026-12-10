package futbol.core.present

import futbol.core.GpsQuality
import futbol.core.MatchState.Id
import futbol.core.Theme
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// PreMatchModel examples from garmin/source/ui/PreMatchView.mc onUpdate 120-147 (status rows,
// colours, "<Half Length> min × <Periods>"); ActionBarModel labels per state from design
// "Strings" (paragraph after list (c)).
class PreMatchAndActionBarTest {
    private fun rig() = ControllerRig().also { it.ctl.applyHalfLength(45) }

    @Test
    fun noFixAndNoHrShowDashesInMuted() {
        val r = rig()
        r.ctl.tick()
        val m = PreMatchModel.build(r.ctl, r.settings)
        assertEquals("Futbol", m.title)
        assertEquals("GPS --", m.gpsText)
        assertEquals(Theme.Role.MUTED, m.gpsIcon)
        assertEquals(Theme.Role.MUTED, m.gpsTextColor)
        assertEquals("HR --", m.hrText)
        assertFalse(m.hrOk)
        assertEquals("45 min × 2", m.halfText)
        assertNull(m.unsyncedText)
    }

    @Test
    fun weakAndOkStatusColours() {
        val r = rig()
        r.met.gps = GpsQuality.WEAK
        r.met.hrSensorOk = true
        r.ctl.tick()
        val weak = PreMatchModel.build(r.ctl, r.settings, unsyncedCount = 3)
        assertEquals("GPS weak", weak.gpsText)
        assertEquals(Theme.Role.STOPPAGE, weak.gpsIcon)
        assertEquals(Theme.Role.TEXT, weak.gpsTextColor)
        assertEquals("HR OK", weak.hrText)
        assertEquals(Theme.Role.ACCENT, weak.hrIcon)
        assertEquals("3 not synced", weak.unsyncedText)
        r.met.gps = GpsQuality.OK
        r.ctl.tick()
        val ok = PreMatchModel.build(r.ctl, r.settings)
        assertEquals("GPS OK", ok.gpsText)
        assertEquals(Theme.Role.ACCENT, ok.gpsIcon)
    }

    @Test
    fun actionBarPerState() {
        val r = ControllerRig().also { it.ctl.applyHalfLength(1); it.ctl.applyEtLength(1); it.ctl.applyKnockout(true) }
        val c = r.ctl
        fun label() = ActionBarModel.build(c)?.label
        assertEquals("Start", label())
        c.onButton()
        assertEquals(Id.PLAYING, c.getState())
        assertEquals("Sideline", label())
        r.run(60000)
        assertTrue(c.endHalfDue())
        assertEquals("Half time?", label())
        assertEquals("HalfPrompt", ActionBarModel.build(c)?.labelId)
        c.onButton() // Playing -> Paused (the prompt's Pause)
        assertEquals(Id.PAUSED, c.getState())
        assertEquals("On pitch", label())
        c.onEndHalfConfirmed()
        assertEquals(Id.HALFTIME, c.getState())
        assertEquals("2nd half", label())
        c.onButton()
        r.run(60000)
        assertEquals("Full time?", label())
        c.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, c.getState())
        assertEquals("Options", label())
        c.onExtraTimeChosen()
        assertEquals("1st ET half", label())
        c.onButton()
        r.run(60000)
        assertEquals("ET half time?", label())
        c.onEndHalfConfirmed()
        assertEquals("2nd ET half", label())
        c.onButton()
        r.run(60000)
        assertEquals("End of ET?", label())
        c.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, c.getState())
        c.onPenaltiesChosen()
        assertEquals(Id.SHOOTOUT, c.getState())
        assertEquals("End shootout", label())
        c.onEndShootoutConfirmed()
        assertEquals(Id.SUMMARY, c.getState())
        assertEquals("Options", label())
        c.onButton()
        assertEquals(Id.SAVE_MENU, c.getState())
        assertNull(ActionBarModel.build(c))
    }
}
