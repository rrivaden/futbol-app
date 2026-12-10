package futbol.core.record

import futbol.core.MatchState
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.FakeTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

// MatchRecordBuilder from the real controller's read model plus a sample log, and the Wear
// route speed fallback (docs/match-record.md `route` items).
class MatchRecordBuilderTest {
    private val id = "5e1d0c4a-0000-4000-8000-0000000000aa"
    private val e0 = FakeTime.DEFAULT_EPOCH_MS

    private fun playRegulation(): ControllerRig {
        val r = ControllerRig(scoreOn = true)
        r.ctl.applyNumPeriods(2)
        r.ctl.applyHalfLength(1)
        r.met.hr = 150
        r.met.avgHr = 140
        r.met.maxHr = 170
        r.met.calories = 42
        r.ctl.onButton()
        r.time.advance(60000); r.ctl.tick()
        r.ctl.onGoal(true)
        r.ctl.onEndHalfConfirmed()
        r.time.advance(60000); r.ctl.tick()
        r.ctl.onButton()
        r.time.advance(60000); r.ctl.tick()
        r.ctl.onEndHalfConfirmed()
        assertEquals(MatchState.Id.SUMMARY, r.ctl.getState())
        return r
    }

    @Test
    fun buildsValidRecordFromController() {
        val r = playRegulation()
        val input = assertNotNull(MatchRecordBuilder.Input.from(r.ctl, id, MatchRecord.APP_WEAR, "0.1.0"))
        val route = listOf(
            RoutePoint(e0 + 1000, 10.0, -30.0, 5.0, null),
            RoutePoint(e0 + 2000, 10.00001, -30.0, 5.0, 2.5),
            RoutePoint(e0 - 5000, 10.0, -30.0, 5.0, 1.0), // before kickoff: dropped
            RoutePoint(e0 + 3000, 10.0, -30.0, 70.0, 1.0), // accuracy over 50 m: dropped
        )
        val hr = listOf(HrSample(e0 + 1000, 120), HrSample(e0 + 2000, 300), HrSample(e0 + 999_999, 130))
        val rec = MatchRecordBuilder.build(input, route, hr)

        assertEquals(e0, rec.startEpochMs)
        assertEquals(e0 + 180_000, rec.endEpochMs)
        assertEquals("FINISHED", rec.endReason)
        assertEquals(listOf(1, 2), rec.periods.map { it.period })
        assertEquals(listOf(e0, e0 + 120_000), rec.periods.map { it.kickoffEpochMs })
        assertEquals(listOf(e0 + 60_000, e0 + 180_000), rec.periods.map { it.endEpochMs })
        assertEquals(TeamScore(1, 0), rec.score)
        assertNull(rec.shootout)
        assertEquals(1, rec.settings.halfLen)
        assertEquals(rec.periods.sumOf { it.playingMs }, rec.totals.playingMs)
        assertEquals(42.0, rec.totals.calories)
        assertEquals(2, rec.route.size)
        assertNull(rec.route[0].speedMps, "first point has no previous fix")
        assertEquals(2.5, rec.route[1].speedMps)
        assertEquals(listOf(HrSample(e0 + 1000, 120)), rec.hr)

        val bytes = MatchRecordCodec.encode(rec)
        assertEquals(MatchRecordCodec.Decoded.Ok(rec), MatchRecordCodec.decode(bytes), "valid and round-trips")
    }

    @Test
    fun noInputBeforeSummary() {
        val r = ControllerRig()
        assertNull(MatchRecordBuilder.Input.from(r.ctl, id, MatchRecord.APP_WEAR, null))
        r.ctl.onButton()
        assertNull(MatchRecordBuilder.Input.from(r.ctl, id, MatchRecord.APP_WEAR, null))
    }

    @Test
    fun speedFallbackOrder() {
        val t = e0
        // 0.00005° of latitude is about 5.56 m.
        val pts = listOf(
            RoutePoint(t, 10.0, -30.0, 5.0, null),
            RoutePoint(t + 1000, 10.00005, -30.0, 5.0, 3.0),
            RoutePoint(t + 2000, 10.0001, -30.0, 5.0, null),
            RoutePoint(t + 8000, 10.00015, -30.0, 5.0, null),
            RoutePoint(t + 9000, 10.0002, -30.0, 5.0, Double.NaN),
        )
        val noSpeed = MatchRecordBuilder.fillSpeeds(pts, null).map { it.speedMps }
        assertNull(noSpeed[0], "first point")
        assertEquals(3.0, noSpeed[1], "own speed wins")
        assertEquals(5.56, noSpeed[2]!!, 0.01, "computed from the previous fix 1 s earlier")
        assertNull(noSpeed[3], "previous fix more than 5 s earlier")
        assertEquals(5.56, noSpeed[4]!!, 0.01, "NaN own speed falls back to computed")

        val samples = listOf(MatchRecordBuilder.SpeedSample(t + 2100, 4.0), MatchRecordBuilder.SpeedSample(t + 10_500, 9.0))
        val withSpeed = MatchRecordBuilder.fillSpeeds(pts, samples).map { it.speedMps }
        assertNull(withSpeed[0], "no SPEED sample within 2 s and no previous fix")
        assertEquals(3.0, withSpeed[1], "own speed before SPEED sample")
        assertEquals(4.0, withSpeed[2], "SPEED sample within 2 s before computed")
        assertNull(withSpeed[3], "sample 2.5 s away is too far")
        assertEquals(9.0, withSpeed[4], "SPEED sample 1.5 s away")

        val poorPrev = listOf(RoutePoint(t, 10.0, -30.0, 60.0, null), RoutePoint(t + 1000, 10.00005, -30.0, 5.0, null))
        assertNull(MatchRecordBuilder.fillSpeeds(poorPrev, null)[1].speedMps, "previous fix worse than 50 m")
        assertTrue(MatchRecordBuilder.haversineM(10.0, -30.0, 10.00005, -30.0) in 5.5..5.6)
    }
}
