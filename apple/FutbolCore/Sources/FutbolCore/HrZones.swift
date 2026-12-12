import Foundation

/// HR-zone lookup, ported from garmin/source/core/HrZones.mc. Zone array:
/// [zone1 min, zone1 max, zone2 max, zone3 max, zone4 max, zone5 max].
/// New on watchOS: `fromMaxHr`, because there is no profile zone API (design F10).
public enum HrZones {
    public static let zoneCount = 5
    public static let maxHrMin = 100
    public static let maxHrMax = 230

    /// Zone 1..5 with zones[z-1] <= hr <= zones[z], the lowest such z on a boundary; 5 above
    /// zones[5]. Nil for nil hr, invalid zones, or hr < zones[0].
    public static func zoneFor(_ hr: Int?, _ zones: [Int]?) -> Int? {
        guard let hr, let zones, isValid(zones) else { return nil }
        if hr < zones[0] { return nil }
        for i in 1...zoneCount where hr <= zones[i] {
            return i
        }
        return zoneCount
    }

    /// True for exactly zoneCount + 1 values with zones[i] <= zones[i+1].
    public static func isValid(_ zones: [Int]?) -> Bool {
        guard let zones, zones.count == zoneCount + 1 else { return false }
        for i in 0..<zoneCount where zones[i] > zones[i + 1] {
            return false
        }
        return true
    }

    /// Zones from the Max HR setting (multi-platform-watch-apps Property 5, Requirement 6.3):
    /// [(50m+50)/100, (60m+50)/100, (70m+50)/100, (80m+50)/100, (90m+50)/100, m], integer
    /// division. Nil outside 100..230 (the setting's range).
    public static func fromMaxHr(_ max: Int) -> [Int]? {
        if max < maxHrMin || max > maxHrMax { return nil }
        return [
            (50 * max + 50) / 100,
            (60 * max + 50) / 100,
            (70 * max + 50) / 100,
            (80 * max + 50) / 100,
            (90 * max + 50) / 100,
            max,
        ]
    }
}
