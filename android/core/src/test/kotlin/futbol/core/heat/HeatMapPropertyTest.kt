package futbol.core.heat

// Feature: multi-platform-watch-apps, Property 15: Heat_Map invariants
//
// For any Match_Record with route items and Periods, the counts of a selection sum to the number
// of route items inside the selected Periods, the whole-Match grid equals the cell-wise sum of the
// per-Period grids, every frame point lies inside the frame, and the frame (size and θ) is the
// same for every selection. Records have 1 to 4 Periods (sometimes touching, sometimes with a
// Break between them) and route points scattered over a randomly rotated 120 × 80 m area around a
// random origin, some outside every Period; every record passes MatchRecordValidator.
// **Validates: Requirements 20.1, 20.3, 20.4**
import futbol.core.heat.HeatMap.Selection
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.core.record.MatchRecordValidator
import futbol.core.record.RecordPeriod
import futbol.core.record.RecordSettings
import futbol.core.record.RecordTotals
import futbol.core.record.RoutePoint
import futbol.core.testfakes.Prng
import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

class HeatMapPropertyTest {
    private companion object {
        const val SEED_BASE = 102000
        const val ITERATIONS = 200
        const val START = 1_750_000_000_000L
    }

    private fun record(rng: Prng, seed: Int): MatchRecord {
        val k = rng.intIn(1, 4)
        val periods = ArrayList<RecordPeriod>()
        var t = START
        for (p in 1..k) {
            t += if (rng.intIn(0, 3) == 0) 0L else rng.intIn(1, 600) * 1000L
            val d = rng.intIn(60, 2700) * 1000L
            periods += RecordPeriod(p, t, t + d, d, 0, d, 0)
            t += d
        }
        val end = t + rng.intIn(0, 300) * 1000L
        val lat0 = rng.intIn(-60_000, 60_000) / 1000.0
        val lon0 = rng.intIn(-170_000, 170_000) / 1000.0
        val angle = rng.intIn(0, 359) * Math.PI / 180
        val n = if (rng.intIn(0, 9) == 0) rng.intIn(0, 3) else rng.intIn(1, 400)
        val times = (0 until n).map { START + (rng.next().toLong() % (end - START + 1)) }.sorted()
        val route = times.map { time ->
            val a = rng.intIn(-6000, 6000) / 100.0
            val b = rng.intIn(-4000, 4000) / 100.0
            val dx = a * cos(angle) - b * sin(angle)
            val dy = a * sin(angle) + b * cos(angle)
            RoutePoint(time, lat0 + dy / 111_320.0, lon0 + dx / (111_320.0 * cos(lat0 * Math.PI / 180)), rng.intIn(0, 50).toDouble(), null)
        }
        return MatchRecord(
            id = "00000000-0000-4000-8000-%012d".format(seed),
            app = MatchRecord.APP_WEAR,
            startEpochMs = START,
            endEpochMs = end,
            endReason = "FINISHED",
            settings = RecordSettings(45, 2, 15, false, false, 0),
            periods = periods,
            totals = RecordTotals(periods.sumOf { it.playingMs }, 0, end - START),
            route = route,
            hr = emptyList(),
        )
    }

    @Test
    fun invariants() {
        var grids = 0
        var emptyPeriods = 0
        var outside = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val r = record(rng, seed)
            val where = "seed=$seed step=check"
            assertIs<MatchRecordValidator.Result.Valid>(MatchRecordValidator.validateBytes(MatchRecordCodec.encode(r)), where)
            fun inPeriod(t: Long, p: RecordPeriod) = t >= p.kickoffEpochMs && t <= p.endEpochMs
            // A point on a touching boundary belongs to the earlier Period (the first that holds it).
            val owner = r.route.map { pt -> r.periods.firstOrNull { inPeriod(pt.epochMs, it) }?.period }
            outside += owner.count { it == null }
            val whole = HeatMap.compute(r, Selection.Whole)
            val inMatch = owner.count { it != null }
            if (inMatch == 0) {
                assertEquals(HeatMapModel.NoRoute, whole, where)
                continue
            }
            val w = assertIs<HeatMapModel.Grid>(whole, where)
            grids++
            assertEquals(inMatch, w.counts.sumOf { it.sum() }, "$where whole sum")
            val acc = Array(HeatMap.ROWS) { IntArray(HeatMap.COLS) }
            for (p in r.periods) {
                val want = owner.count { it == p.period }
                val g = HeatMap.compute(r, Selection.Period(p.period))
                if (want == 0) {
                    emptyPeriods++
                    assertEquals(HeatMapModel.NoRoute, g, "$where period ${p.period}")
                    continue
                }
                val pg = assertIs<HeatMapModel.Grid>(g, "$where period ${p.period}")
                assertEquals(want, pg.counts.sumOf { it.sum() }, "$where period ${p.period} sum")
                assertEquals(listOf(w.cos, w.sin, w.uMin, w.vMin, w.width, w.height),
                    listOf(pg.cos, pg.sin, pg.uMin, pg.vMin, pg.width, pg.height), "$where period ${p.period} frame")
                assertEquals(pg.counts.maxOf { it.max() }, pg.max, where)
                for (row in 0 until HeatMap.ROWS) for (col in 0 until HeatMap.COLS) {
                    acc[row][col] += pg.counts[row][col]
                    assertEquals(pg.counts[row][col] * 255 / pg.max, pg.intensity[row][col], where)
                }
            }
            assertEquals(w.counts, acc.map { it.toList() }, "$where whole = sum of Periods")
            assertTrue(w.width >= HeatMap.U_MIN_SIZE && w.height >= HeatMap.V_MIN_SIZE, where)
            val f = HeatMap.frame(r)!!
            assertEquals(inMatch, f.points.size, where)
            for (p in f.points) {
                assertTrue(p.u >= f.uMin && p.u <= f.uMin + f.width, "$where u ${p.u} outside ${f.uMin}+${f.width}")
                assertTrue(p.v >= f.vMin && p.v <= f.vMin + f.height, "$where v ${p.v} outside ${f.vMin}+${f.height}")
            }
            val c = w.cos.toDouble() / HeatMap.SCALE
            val s = w.sin.toDouble() / HeatMap.SCALE
            assertTrue(w.cos >= 0 && kotlin.math.abs(c * c + s * s - 1) < 1e-8, "$where axis ${w.cos}, ${w.sin}")
        }
        assertTrue(grids > ITERATIONS / 2 && emptyPeriods > 5 && outside > 100, "coverage grids=$grids emptyPeriods=$emptyPeriods outside=$outside")
    }
}
