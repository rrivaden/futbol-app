package futbol.core.heat

import futbol.core.heat.HeatMath.floorDiv
import futbol.core.heat.HeatMath.roundDiv
import futbol.core.heat.HeatMath.roundHalfAway
import futbol.core.record.MatchRecord

/**
 * Heat_Map of a Match_Record (design "Heat map" steps 1 to 5; Requirements 20.1, 20.3 to 20.6).
 * Computed on the phone only. After one projection step the algorithm is integer-based so the
 * Android_Core and the Apple_Core give the same grid. Numerics (plan D3, design question Q2):
 *
 * - Frame points are route items with `kickoffEpochMs ≤ t ≤ endEpochMs` of a Period; the origin,
 *   θ and the frame come from all of them, whatever the selection.
 * - Projection: `x = R·(lon − lon0)·cos(lat0·π/180)·π/180`, `y = R·(lat − lat0)·π/180` (m), times
 *   100 and rounded half away from zero to cm. Means and sums are Doubles in route order.
 * - θ = atan2(2·Sxy, Sxx − Syy)/2 with `StrictMath`, θ ≤ −π/2 gets +π; θ = 0 with fewer than 2
 *   distinct (x, y). `c`, `s` = cos θ, sin θ times 10⁹ rounded half away from zero;
 *   `u = roundDiv(x·c + y·s, 10⁹)`, `v = roundDiv(−x·s + y·c, 10⁹)`.
 * - Frame per axis: `pad = roundDiv(w0·5, 100)`, `W = max(w0 + 2·pad, min)` (2000 cm for u,
 *   1300 cm for v), `frameMin = floorDiv(min + max − W, 2)`. The axes are never swapped: for
 *   real routes u is the long side because θ maximises the spread along u, but this is not
 *   enforced, so a frame may be taller than wide.
 * - Cell: `col = floorDiv((u − uMin)·24, W)`, `row = floorDiv((v − vMin)·16, H)`, clamped.
 */
object HeatMap {
    const val COLS = 24
    const val ROWS = 16
    const val U_MIN_SIZE = 2000L
    const val V_MIN_SIZE = 1300L
    const val R_M = 6_371_008.8
    const val SCALE = 1_000_000_000L

    sealed class Selection {
        data object Whole : Selection()
        data class Period(val period: Int) : Selection()
    }

    /** A frame point in rotated cm coordinates, with the Period number it lies in. */
    internal data class Point(val u: Long, val v: Long, val period: Int)

    /** θ, frame and the projected frame points of a record. */
    internal data class Frame(
        val cos: Long, val sin: Long, val uMin: Long, val vMin: Long, val width: Long, val height: Long,
        val points: List<Point>,
    )

    fun compute(record: MatchRecord, selection: Selection): HeatMapModel {
        val f = frame(record) ?: return HeatMapModel.NoRoute
        val chosen = when (selection) {
            Selection.Whole -> f.points
            is Selection.Period -> f.points.filter { it.period == selection.period }
        }
        if (chosen.isEmpty()) return HeatMapModel.NoRoute
        val counts = Array(ROWS) { IntArray(COLS) }
        for (p in chosen) {
            counts[cell(p.v - f.vMin, f.height, ROWS)][cell(p.u - f.uMin, f.width, COLS)]++
        }
        val max = counts.maxOf { row -> row.max() }
        return HeatMapModel.Grid(
            cos = f.cos, sin = f.sin, uMin = f.uMin, vMin = f.vMin, width = f.width, height = f.height,
            counts = counts.map { it.toList() },
            max = max,
            intensity = counts.map { row -> row.map { it * 255 / max } },
        )
    }

    /** `floorDiv(d·n, size)` clamped to 0..n−1. */
    internal fun cell(d: Long, size: Long, n: Int): Int = floorDiv(d * n, size).coerceIn(0L, n - 1L).toInt()

    internal fun frame(record: MatchRecord): Frame? {
        data class Raw(val lat: Double, val lon: Double, val period: Int)
        val raw = ArrayList<Raw>()
        for (rp in record.route) {
            val p = record.periods.firstOrNull { rp.epochMs >= it.kickoffEpochMs && rp.epochMs <= it.endEpochMs } ?: continue
            raw += Raw(rp.lat, rp.lon, p.period)
        }
        if (raw.isEmpty()) return null
        val n = raw.size
        var sumLat = 0.0
        var sumLon = 0.0
        for (r in raw) {
            sumLat += r.lat
            sumLon += r.lon
        }
        val lat0 = sumLat / n
        val lon0 = sumLon / n
        val cosLat0 = StrictMath.cos(lat0 * Math.PI / 180)
        val xs = LongArray(n)
        val ys = LongArray(n)
        for ((i, r) in raw.withIndex()) {
            val x = R_M * (r.lon - lon0) * cosLat0 * Math.PI / 180
            val y = R_M * (r.lat - lat0) * Math.PI / 180
            xs[i] = roundHalfAway(x * 100)
            ys[i] = roundHalfAway(y * 100)
        }
        val (c, s) = axis(xs, ys)
        val us = LongArray(n) { roundDiv(xs[it] * c + ys[it] * s, SCALE) }
        val vs = LongArray(n) { roundDiv(-xs[it] * s + ys[it] * c, SCALE) }
        val (uMin, width) = side(us, U_MIN_SIZE)
        val (vMin, height) = side(vs, V_MIN_SIZE)
        return Frame(c, s, uMin, vMin, width, height, List(n) { Point(us[it], vs[it], raw[it].period) })
    }

    /** Fixed-point (cos θ, sin θ) of the main axis. */
    private fun axis(xs: LongArray, ys: LongArray): Pair<Long, Long> {
        val n = xs.size
        val distinct = (0 until n).any { xs[it] != xs[0] || ys[it] != ys[0] }
        if (!distinct) return SCALE to 0L
        var sx = 0.0
        var sy = 0.0
        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        for (i in 0 until n) {
            val x = xs[i].toDouble()
            val y = ys[i].toDouble()
            sx += x
            sy += y
            sxx += x * x
            syy += y * y
            sxy += x * y
        }
        val cxx = sxx - sx * sx / n
        val cyy = syy - sy * sy / n
        val cxy = sxy - sx * sy / n
        var theta = StrictMath.atan2(2 * cxy, cxx - cyy) / 2
        if (theta <= -Math.PI / 2) theta += Math.PI
        return roundHalfAway(StrictMath.cos(theta) * 1e9) to roundHalfAway(StrictMath.sin(theta) * 1e9)
    }

    /** (frameMin, size) of one axis. */
    private fun side(a: LongArray, minSize: Long): Pair<Long, Long> {
        val lo = a.min()
        val hi = a.max()
        val w0 = hi - lo
        val pad = roundDiv(w0 * 5, 100)
        val w = maxOf(w0 + 2 * pad, minSize)
        return floorDiv(lo + hi - w, 2) to w
    }
}
