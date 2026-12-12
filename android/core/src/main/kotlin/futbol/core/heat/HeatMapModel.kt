package futbol.core.heat

/** Result of [HeatMap.compute] (design "Heat map", Requirement 20). */
sealed class HeatMapModel {
    /** No selected route points: the detail shows "No route" (Requirement 20.5). */
    data object NoRoute : HeatMapModel()

    /**
     * The grid. [cos] and [sin] are the main axis θ in fixed point (scale 10⁹, θ in (−90°, 90°]);
     * the frame is [uMin]..[uMin]+[width] along u and [vMin]..[vMin]+[height] along v, in cm.
     * [counts] has [HeatMap.ROWS] rows along v (row 0 at [vMin]) of [HeatMap.COLS] columns along u
     * (column 0 at [uMin]); [intensity] is `count·255 / max` per cell (integer division).
     */
    data class Grid(
        val cos: Long,
        val sin: Long,
        val uMin: Long,
        val vMin: Long,
        val width: Long,
        val height: Long,
        val counts: List<List<Int>>,
        val max: Int,
        val intensity: List<List<Int>>,
    ) : HeatMapModel()
}
