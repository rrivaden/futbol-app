import Foundation

/// Result of `HeatMap.compute` (design "Heat map", Requirement 20). Port of
/// android/core/src/main/kotlin/futbol/core/heat/HeatMapModel.kt.
public enum HeatMapModel: Equatable, Sendable {
    /// No selected route points: the detail shows "No route" (Requirement 20.5).
    case noRoute
    case grid(Grid)

    /// The grid. `cos` and `sin` are the main axis θ in fixed point (scale 10⁹, θ in (−90°, 90°]);
    /// the frame is `uMin`..`uMin`+`width` along u and `vMin`..`vMin`+`height` along v, in cm.
    /// `counts` has `HeatMap.rows` rows along v (row 0 at `vMin`) of `HeatMap.cols` columns along
    /// u (column 0 at `uMin`); `intensity` is `count·255 / max` per cell (integer division).
    public struct Grid: Equatable, Sendable {
        public var cos: Int64
        public var sin: Int64
        public var uMin: Int64
        public var vMin: Int64
        public var width: Int64
        public var height: Int64
        public var counts: [[Int]]
        public var max: Int
        public var intensity: [[Int]]

        public init(
            cos: Int64, sin: Int64, uMin: Int64, vMin: Int64, width: Int64, height: Int64,
            counts: [[Int]], max: Int, intensity: [[Int]]
        ) {
            self.cos = cos
            self.sin = sin
            self.uMin = uMin
            self.vMin = vMin
            self.width = width
            self.height = height
            self.counts = counts
            self.max = max
            self.intensity = intensity
        }
    }
}
