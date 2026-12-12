package futbol.core.heat

import futbol.core.heat.HeatMap.Selection
import futbol.core.record.MatchRecord
import futbol.core.record.RecordPeriod
import futbol.core.record.RecordSettings
import futbol.core.record.RecordTotals
import futbol.core.record.RoutePoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs

/**
 * Hand-computed Heat_Map cases (task 6.25, plan D4 and design question Q8): a 4-point rectangle,
 * one point, points outside every Period, an empty Period, the edge clamp and the rounding helpers.
 * The values follow design "Heat map" and plan D3 by hand:
 * rectangle at lat ±0.0003°, lon ±0.0005° around (0, 0): x = R·0.0005·π/180 = 55.597 m → ±5560 cm,
 * y = R·0.0003·π/180 = 33.358 m → ±3336 cm; Sxy = 0 and Sxx > Syy, so θ = 0. Frame u: w0 = 11120,
 * pad = 556, width 12232, uMin = −6116; v: w0 = 6672, pad = 334, height 7340, vMin = −3670.
 * Columns ⌊556·24/12232⌋ = 1 and ⌊11676·24/12232⌋ = 22; rows ⌊334·16/7340⌋ = 0 and ⌊7006·16/7340⌋ = 15.
 */
class HeatMapTest {
    companion object {
        /** A record with only the fields HeatMap reads filled in meaningfully. */
        fun record(periods: List<Pair<Long, Long>>, route: List<Triple<Long, Double, Double>>) = MatchRecord(
            id = "00000000-0000-4000-8000-000000000001",
            app = MatchRecord.APP_WEAR,
            startEpochMs = periods.first().first,
            endEpochMs = periods.last().second,
            settings = RecordSettings(45, 2, 15, false, true, 0),
            periods = periods.mapIndexed { i, (a, b) -> RecordPeriod(i + 1, a, b, b - a, 0, b - a, 0) },
            totals = RecordTotals(0, 0, 0),
            route = route.map { (t, lat, lon) -> RoutePoint(t, lat, lon, 5.0) },
            hr = emptyList(),
        )

        fun nonZero(g: HeatMapModel.Grid): List<Triple<Int, Int, Int>> =
            g.counts.flatMapIndexed { r, row -> row.mapIndexedNotNull { c, v -> if (v > 0) Triple(r, c, v) else null } }
    }

    private val rectangle = listOf(
        Triple(1000L, 0.0003, -0.0005), Triple(2000L, 0.0003, 0.0005),
        Triple(3000L, -0.0003, -0.0005), Triple(4000L, -0.0003, 0.0005),
    )

    @Test
    fun axisAlignedRectangle() {
        val g = assertIs<HeatMapModel.Grid>(HeatMap.compute(record(listOf(0L to 10_000L), rectangle), Selection.Whole))
        assertEquals(1_000_000_000L, g.cos)
        assertEquals(0L, g.sin)
        assertEquals(listOf(-6116L, -3670L, 12232L, 7340L), listOf(g.uMin, g.vMin, g.width, g.height))
        assertEquals(listOf(Triple(0, 1, 1), Triple(0, 22, 1), Triple(15, 1, 1), Triple(15, 22, 1)), nonZero(g))
        assertEquals(1, g.max)
        assertEquals(255, g.intensity[0][1])
        assertEquals(0, g.intensity[0][0])
        assertEquals(16, g.counts.size)
        assertEquals(24, g.counts[0].size)
    }

    @Test
    fun onePoint() {
        val g = assertIs<HeatMapModel.Grid>(HeatMap.compute(record(listOf(0L to 10_000L), listOf(Triple(1000L, 51.5, -0.1))), Selection.Whole))
        assertEquals(1_000_000_000L to 0L, g.cos to g.sin)
        assertEquals(listOf(-1000L, -650L, 2000L, 1300L), listOf(g.uMin, g.vMin, g.width, g.height))
        assertEquals(listOf(Triple(8, 12, 1)), nonZero(g))
    }

    @Test
    fun pointsOutsideEveryPeriod() {
        // Before kickoff, in the Break, after the end.
        val r = record(listOf(1000L to 2000L, 5000L to 6000L), listOf(Triple(500L, 1.0, 1.0), Triple(3000L, 1.0, 1.0), Triple(7000L, 1.0, 1.0)))
        assertEquals(HeatMapModel.NoRoute, HeatMap.compute(r, Selection.Whole))
        assertEquals(HeatMapModel.NoRoute, HeatMap.compute(r, Selection.Period(1)))
        assertEquals(HeatMapModel.NoRoute, HeatMap.compute(record(listOf(0L to 1L), emptyList()), Selection.Whole))
    }

    @Test
    fun emptyPeriodWhileWholeHasPoints() {
        val r = record(listOf(0L to 10_000L, 20_000L to 30_000L), rectangle)
        assertEquals(HeatMapModel.NoRoute, HeatMap.compute(r, Selection.Period(2)))
        assertEquals(HeatMapModel.NoRoute, HeatMap.compute(r, Selection.Period(3)))
        val whole = assertIs<HeatMapModel.Grid>(HeatMap.compute(r, Selection.Whole))
        assertEquals(whole, HeatMap.compute(r, Selection.Period(1)))
    }

    @Test
    fun periodBoundsAreInclusive() {
        val r = record(listOf(1000L to 4000L), rectangle)
        assertEquals(4, nonZero(assertIs(HeatMap.compute(r, Selection.Whole))).size)
    }

    @Test
    fun edgeClamp() {
        // A point on the frame's upper edge (u = uMin + width) would be column 24: clamped to 23.
        assertEquals(23, HeatMap.cell(12232, 12232, 24))
        assertEquals(15, HeatMap.cell(7340, 7340, 16))
        assertEquals(0, HeatMap.cell(0, 7340, 16))
        assertEquals(0, HeatMap.cell(-1, 7340, 16))
        assertEquals(22, HeatMap.cell(11676, 12232, 24))
    }

    @Test
    fun rounding() {
        assertEquals(3L, HeatMath.roundHalfAway(2.5))
        assertEquals(-3L, HeatMath.roundHalfAway(-2.5))
        assertEquals(2L, HeatMath.roundHalfAway(2.4999))
        assertEquals(2L, HeatMath.roundDiv(15, 10))
        assertEquals(-1L, HeatMath.roundDiv(-15, 10))
        assertEquals(-2L, HeatMath.roundDiv(-16, 10))
        assertEquals(-2L, HeatMath.floorDiv(-3, 2))
    }
}
