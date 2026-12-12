import Foundation

/// Device unit system (Garmin System.UNIT_METRIC / UNIT_STATUTE).
public enum UnitSystem: Int, CaseIterable, Sendable {
    case metric, statute
}

/// Unit conversion for distance and speed, ported from garmin/source/core/Units.mc.
// shortcut: Double instead of Float, vectors compare within 0.001
public enum Units {
    public static let metresPerKm = 1000.0
    public static let metresPerMile = 1609.344
    public static let kmhPerMps = 3.6
    public static let mphPerMps = 2.2369363

    /// Metres -> km (metric) or mi (statute). Nil in, nil out.
    public static func distance(_ m: Double?, _ units: UnitSystem) -> Double? {
        guard let m else { return nil }
        return units == .statute ? m / metresPerMile : m / metresPerKm
    }

    /// m/s -> km/h (metric) or mph (statute). Nil in, nil out.
    public static func speed(_ mps: Double?, _ units: UnitSystem) -> Double? {
        guard let mps else { return nil }
        return units == .statute ? mps * mphPerMps : mps * kmhPerMps
    }
}
