package futbol.core.present

import futbol.core.MatchState.Id
import futbol.core.Theme
import futbol.core.record.MatchRecord
import futbol.core.record.RecordPeriod
import futbol.core.record.RecordSettings
import futbol.core.record.RecordTotals
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

// ShootoutModel (garmin/source/ui/ShootoutView.mc `_drawMatchScore` 211-226, `_drawMarks`
// 266-305), SummaryModel (SummaryView.mc `_drawTotals` 146-167, `_drawHeader` 172-197,
// `_drawPeriod` 224-271), HealthNotes (design "Health store mapping") and Theme (port of
// garmin/test/ThemeColoursTest.mc).
class EndModelsTest {
    private fun knockoutRig() = ControllerRig(scoreOn = true).also {
        it.ctl.applyHalfLength(2)
        it.ctl.applyEtLength(1)
        it.ctl.applyKnockout(true)
    }

    private fun ControllerRig.toShootout() {
        repeat(2) {
            ctl.onButton()
            run(60000)
            ctl.onEndHalfConfirmed()
        }
        ctl.onPenaltiesChosen()
    }

    @Test
    fun shootoutMarksShowLastFiveAndHiddenCount() {
        val r = knockoutRig()
        r.toShootout()
        assertEquals(Id.SHOOTOUT, r.ctl.getState())
        var m = ShootoutModel.build(r.ctl)
        assertEquals("PENALTIES", m.title)
        assertEquals("0-0", m.matchScoreText)
        assertEquals("0", m.homeScoreText)
        assertEquals(emptyList(), m.home.kicks)
        // 6 rounds: home misses round 2, away misses rounds 2 and 6 (4-4 after 5, decided in round 6).
        val awayPattern = listOf(true, false, true, true, true, false)
        for (i in 0 until 6) {
            r.ctl.onKick(true, i != 1)
            r.ctl.onKick(false, awayPattern[i])
        }
        m = ShootoutModel.build(r.ctl)
        assertEquals("Home", m.homeLabel)
        assertEquals("Away", m.awayLabel)
        assertEquals("5", m.homeScoreText)
        assertEquals("4", m.awayScoreText)
        assertTrue(m.decided)
        assertEquals(listOf(false, true, true, true, true), m.home.kicks)
        assertEquals(1, m.home.hidden)
        assertEquals("+1", m.home.hiddenText)
        assertEquals(listOf(false, true, true, true, false), m.away.kicks)
    }

    @Test
    fun summaryPagesAfterShootout() {
        val r = knockoutRig()
        r.met.avgHr = 140
        r.met.maxHr = 170
        r.met.calories = 400
        r.ctl.onButton()
        r.ctl.onGoal(true)
        r.run(130000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onButton()
        r.ctl.onGoal(false)
        r.run(60000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onPenaltiesChosen()
        r.ctl.onKick(true, true)
        r.ctl.onEndShootoutConfirmed()
        assertEquals(Id.SUMMARY, r.ctl.getState())
        val s = SummaryModel.build(r.ctl, r.settings)
        assertEquals(3, s.pages.size)
        val t = assertIs<SummaryModel.TotalsPage>(s.pages[0])
        assertEquals(SummaryModel.Header.ScoreLine("1-1 (1-0 pen)"), t.header)
        assertEquals(listOf("Play", "Sideline", "Elapsed", "Dist", "HR", "Max", "Cal"), t.rows.map { it.label })
        assertEquals("03:10", t.rows[0].value)
        assertEquals("00:00", t.rows[1].value)
        assertEquals("--", t.rows[3].value) // no distance, no unit
        assertEquals("140/170", t.rows[4].value)
        assertEquals("400", t.rows[6].value)
        val p1 = assertIs<SummaryModel.PeriodPage>(s.pages[1])
        assertEquals("1st half", p1.title)
        assertEquals("02:10", p1.durationText)
        assertEquals("+00:10", p1.stoppageText)
        assertEquals(1.0, p1.playBar)
        assertNull(p1.distanceBar)
        val p2 = assertIs<SummaryModel.PeriodPage>(s.pages[2])
        assertEquals("2nd half", p2.title)
        assertNull(p2.stoppageText)
        assertEquals(60.0 / 130.0, p2.playBar!!, 1e-9)
    }

    @Test
    fun summaryHeaderWithoutShootout() {
        val off = ControllerRig(scoreOn = false).also { it.ctl.applyHalfLength(1) }
        off.ctl.onButton()
        off.run(5000)
        off.ctl.onButton()
        off.ctl.onStopTapped()
        assertEquals(Id.SUMMARY, off.ctl.getState())
        assertEquals(SummaryModel.Header.FullTime("Full time"), (SummaryModel.build(off.ctl, off.settings).pages[0] as SummaryModel.TotalsPage).header)
        val on = ControllerRig(scoreOn = true).also { it.ctl.applyHalfLength(1) }
        on.ctl.onButton()
        on.ctl.onGoal(true)
        on.ctl.onButton()
        on.ctl.onStopTapped()
        assertEquals(SummaryModel.Header.Scoreboard("1", "0"), (SummaryModel.build(on.ctl, on.settings).pages[0] as SummaryModel.TotalsPage).header)
    }

    @Test
    fun healthNotesLines() {
        fun period(p: Int, play: Long, side: Long, stop: Long) =
            RecordPeriod(p, 0L, 0L, play + side, stop, play, side)
        val rec = MatchRecord(
            id = "m1", app = MatchRecord.APP_WEAR, startEpochMs = 0L, endEpochMs = 1L,
            settings = RecordSettings(45, 2, 15, true, true, 0),
            periods = listOf(period(1, 2_640_000, 60_000, 135_000), period(2, 2_700_000, 0, 0),
                period(3, 900_000, 0, 61_000)),
            totals = RecordTotals(6_240_000, 60_000, 6_500_000),
            route = emptyList(), hr = emptyList(),
        )
        assertEquals(
            "1st half: Play 44:00, Sideline 01:00, Stoppage +02:15\n" +
                "2nd half: Play 45:00, Sideline 00:00, Stoppage +00:00\n" +
                "1st ET half: Play 15:00, Sideline 00:00, Stoppage +01:01\n" +
                "Total: Play 104:00, Sideline 01:00",
            HealthNotes.format(rec),
        )
    }

    @Test
    fun themeColoursAsGarmin() {
        for (team in listOf(Theme.Role.HOME, Theme.Role.AWAY)) {
            assertTrue(Theme.luma(team.rgb) >= 128, "$team readable on black")
            assertEquals(Theme.Role.BG, Theme.onColor(team))
            assertTrue(team.rgb !in listOf(Theme.Role.STOPPAGE, Theme.Role.ACCENT, Theme.Role.BAD, Theme.Role.BG).map { it.rgb })
        }
        assertEquals(Theme.Role.TEXT, Theme.onColor(Theme.Role.ACCENT))
        assertEquals(Theme.Role.TEXT, Theme.onColor(Theme.Role.BAD))
        assertEquals(0xFFAA00, Theme.Role.STOPPAGE.rgb)
        assertEquals(0x00AA55, Theme.Role.ACCENT.rgb)
        assertEquals(0xAA0000, Theme.Role.BAD.rgb)
        for (role in Theme.Role.entries) {
            for (ch in listOf(role.rgb shr 16, role.rgb shr 8, role.rgb).map { it and 0xFF }) {
                assertTrue(ch in listOf(0x00, 0x55, 0xAA, 0xFF), "$role palette channel")
            }
        }
        assertEquals(Theme.Role.MUTED, Theme.zoneColor(null))
        assertEquals(Theme.Role.ZONE_2, Theme.zoneColor(2))
        assertEquals(Theme.Role.MUTED, Theme.zoneColor(6))
    }
}
