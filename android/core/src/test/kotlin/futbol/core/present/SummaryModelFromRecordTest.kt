package futbol.core.present

import futbol.core.MatchState.Id
import futbol.core.UnitSystem
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordBuilder
import futbol.core.record.MatchRecordCodec
import futbol.core.testfakes.ControllerRig
import java.io.File
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.fail

// Task 6.4a: SummaryModel.fromRecord gives the Summary pages of a stored Match_Record. For a
// Match played on the controller, fromRecord(record built by MatchRecordBuilder) equals the
// live SummaryModel.build at Summary.
class SummaryModelFromRecordTest {
    private val id = "5e1d0c4a-0000-4000-8000-0000000000bb"

    private fun recordOf(r: ControllerRig): MatchRecord {
        assertEquals(Id.SUMMARY, r.ctl.getState())
        val input = assertNotNull(MatchRecordBuilder.Input.from(r.ctl, id, MatchRecord.APP_WEAR, "0.1.0"))
        return MatchRecordBuilder.build(input, emptyList(), emptyList())
    }

    /**
     * Equal pages, except three totals rows: live, Dist, HR and Max read the device snapshot,
     * while the record's totals are derived from the Periods (MatchRecordBuilder.totals). Those
     * rows must equal the record's own totals rendered with the same Labels.
     */
    private fun assertSameAsLive(r: ControllerRig, units: UnitSystem = UnitSystem.METRIC) {
        val live = SummaryModel.build(r.ctl, r.settings, units)
        val record = recordOf(r)
        val stored = SummaryModel.fromRecord(record, units)
        assertEquals(live.pages.drop(1), stored.pages.drop(1))
        val lt = live.pages[0] as SummaryModel.TotalsPage
        val st = stored.pages[0] as SummaryModel.TotalsPage
        assertEquals(lt.header, st.header)
        val derived = setOf(SummaryModel.RowId.DISTANCE, SummaryModel.RowId.HR, SummaryModel.RowId.MAX_SPEED)
        assertEquals(lt.rows.filter { it.id !in derived }, st.rows.filter { it.id !in derived })
        val t = record.totals
        assertEquals(
            listOf(Labels.distanceText(t.distanceM, units), Labels.hrText(t.avgHr, t.maxHr), Labels.speedText(t.maxSpeedMps, units)),
            st.rows.filter { it.id in derived }.map { it.value },
        )
        assertEquals(lt.rows.map { it.id to it.label }, st.rows.map { it.id to it.label })
    }

    private fun ControllerRig.step(ms: Long, metresPerS: Double) {
        var left = ms
        while (left > 0) {
            val s = minOf(1000L, left)
            met.distanceM = (met.distanceM ?: 0.0) + metresPerS * s / 1000.0
            time.advance(s)
            ctl.tick()
            left -= s
        }
    }

    @Test
    fun regulationMatchEqualsLive() {
        val r = ControllerRig(scoreOn = true)
        r.ctl.applyNumPeriods(2)
        r.ctl.applyHalfLength(1)
        r.met.avgHr = 140
        r.met.maxHr = 170
        r.met.maxSpeedMps = 6.5
        r.met.calories = 42
        r.ctl.onButton()
        r.step(70000, 3.0)
        r.ctl.onGoal(true)
        r.ctl.onEndHalfConfirmed()
        r.step(30000, 0.0)
        r.ctl.onButton()
        r.step(60000, 2.0)
        r.ctl.onEndHalfConfirmed()
        assertSameAsLive(r)
        assertSameAsLive(r, UnitSystem.STATUTE)
        val s = SummaryModel.fromRecord(recordOf(r))
        assertEquals(3, s.pages.size)
        assertEquals(SummaryModel.Header.Scoreboard("1", "0"), (s.pages[0] as SummaryModel.TotalsPage).header)
    }

    @Test
    fun knockoutShootoutEqualsLive() {
        val r = ControllerRig(scoreOn = true)
        r.ctl.applyHalfLength(2)
        r.ctl.applyEtLength(1)
        r.ctl.applyKnockout(true)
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
        assertSameAsLive(r)
        val t = SummaryModel.fromRecord(recordOf(r)).pages[0] as SummaryModel.TotalsPage
        assertEquals(SummaryModel.Header.ScoreLine("1-1 (1-0 pen)"), t.header)
    }

    @Test
    fun scoreOffStoppedEqualsLive() {
        val r = ControllerRig(scoreOn = false).also { it.ctl.applyHalfLength(1) }
        r.ctl.onButton()
        r.step(5000, 1.0)
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertSameAsLive(r)
        val t = SummaryModel.fromRecord(recordOf(r)).pages[0] as SummaryModel.TotalsPage
        assertEquals(SummaryModel.Header.FullTime("Full time"), t.header)
    }

    /** Property: for random two-half Matches (lengths, goals, pace), fromRecord equals build. */
    @Test
    fun randomMatchesEqualLive() {
        val rnd = Random(64)
        repeat(25) {
            val r = ControllerRig(scoreOn = rnd.nextBoolean())
            r.ctl.applyNumPeriods(2)
            r.ctl.applyHalfLength(1 + rnd.nextInt(3))
            r.met.avgHr = 120 + rnd.nextInt(40)
            r.met.maxHr = 170 + rnd.nextInt(20)
            r.met.calories = rnd.nextInt(500)
            r.ctl.onButton()
            repeat(2) { half ->
                if (half == 1) {
                    r.step(rnd.nextLong(1000, 20000), 0.0)
                    r.ctl.onButton()
                }
                r.step(rnd.nextLong(30000, 200000), rnd.nextDouble(0.0, 5.0))
                if (r.ctl.scoreEnabled() && rnd.nextBoolean()) r.ctl.onGoal(rnd.nextBoolean())
                r.ctl.onEndHalfConfirmed()
            }
            assertSameAsLive(r)
        }
    }

    private fun fixture(name: String): MatchRecord {
        val shared = System.getProperty("futbol.shared") ?: fail("system property futbol.shared is not set")
        val d = MatchRecordCodec.decode(File(shared, "fixtures/match-record/$name").readBytes())
        return assertIs<MatchRecordCodec.Decoded.Ok>(d).record
    }

    @Test
    fun fixturesPagesAndHeaders() {
        val labels = listOf("Play", "Sideline", "Elapsed", "Dist", "HR", "Max", "Cal")
        val cases = mapOf(
            "valid-regulation.json" to (3 to "Scoreboard"),
            "valid-knockout-et-shootout.json" to (5 to "ScoreLine"),
            "valid-pitch-loop.json" to (3 to "FullTime"),
            "valid-lost.json" to (2 to "Scoreboard"),
            "valid-imported-fit.json" to (5 to "ScoreLine"),
            "valid-score-off.json" to (3 to "FullTime"),
        )
        for ((name, exp) in cases) {
            val s = SummaryModel.fromRecord(fixture(name))
            assertEquals(exp.first, s.pages.size, name)
            val t = assertIs<SummaryModel.TotalsPage>(s.pages[0])
            assertEquals(exp.second, t.header::class.simpleName, name)
            assertEquals(labels, t.rows.map { it.label }, name)
            assertEquals(SummaryModel.RowId.entries, t.rows.map { it.id }, name)
            for (p in s.pages.drop(1)) {
                assertEquals(5, assertIs<SummaryModel.PeriodPage>(p).rows.size, name)
            }
        }
    }

    @Test
    fun regulationFixtureTexts() {
        val s = SummaryModel.fromRecord(fixture("valid-regulation.json"))
        val t = s.pages[0] as SummaryModel.TotalsPage
        assertEquals(SummaryModel.Header.Scoreboard("2", "1"), t.header)
        assertEquals("83:00", t.rows[0].value)
        assertEquals("12:00", t.rows[1].value)
        assertEquals("110:00", t.rows[2].value)
        assertEquals("156/186", t.rows[4].value)
        assertEquals("1210", t.rows[6].value)
        val p1 = s.pages[1] as SummaryModel.PeriodPage
        assertEquals("1st half", p1.title)
        val p2 = s.pages[2] as SummaryModel.PeriodPage
        assertEquals("2nd half", p2.title)
        assertEquals(1.0, p2.playBar)
    }

    @Test
    fun scoreOffFixtureNullsRenderDashes() {
        val t = SummaryModel.fromRecord(fixture("valid-score-off.json")).pages[0] as SummaryModel.TotalsPage
        assertEquals("--/--", t.rows[4].value)
        assertEquals("--", t.rows[6].value)
        val k = SummaryModel.fromRecord(fixture("valid-knockout-et-shootout.json"))
        assertEquals(SummaryModel.Header.ScoreLine("2-2 (4-3 pen)"), (k.pages[0] as SummaryModel.TotalsPage).header)
        assertEquals("1st ET half", (k.pages[3] as SummaryModel.PeriodPage).title)
    }
}
