import Foundation

/// Integer helpers of the Heat_Map (design "Heat map" step 3; the same rules as the Android_Core,
/// design question Q2). Port of android/core/src/main/kotlin/futbol/core/heat/HeatMath.kt.
public enum HeatMath {
    /// Rounds half away from zero, never half to even: `floor(|x| + 0.5)` with the sign of `x`,
    /// the same expression as Kotlin (not `.rounded()`, which differs for the Double just below
    /// 0.5, where `|x| + 0.5` rounds up to 1.0).
    public static func roundHalfAway(_ x: Double) -> Int64 {
        let r = floor(abs(x) + 0.5)
        return Int64(x < 0 ? -r : r)
    }

    /// ⌊a / b⌋ for b > 0 (Java `Math.floorDiv`).
    public static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let q = a / b
        return (a % b != 0 && ((a < 0) != (b < 0))) ? q - 1 : q
    }

    /// a / b rounded half up, for b > 0: ⌊(a + b/2) / b⌋.
    public static func roundDiv(_ a: Int64, _ b: Int64) -> Int64 { floorDiv(a + b / 2, b) }
}
