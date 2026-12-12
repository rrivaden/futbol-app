import Foundation

/// The values the Garmin app writes to its FIT developer fields (Garmin `FitSchema.mc`,
/// `docs/fit-schema.md`), as plain values without FIT ids (design "Ports").
///
/// - Time facts are seconds saturated as `secU16` (`FitSchema.secU16`).
/// - `home`/`away` are nil when the session has no score fields.
/// - `etLen`, `penHome`, `penAway` are nil only when the session has no knockout fields.
///   Otherwise `etLen` is `etNotPlayed` (0) until Extra time is chosen and `penHome`/`penAway`
///   are `penNotPlayed` (255) until a Shootout starts, as `MatchController._pushKnockoutFields`
///   writes them.
public struct MatchFacts: Equatable, Sendable {
    public var period: Int
    public var stoppageSec: Int
    public var lapPlayingSec: Int
    public var lapSidelineSec: Int
    public var totalPlayingSec: Int
    public var totalSidelineSec: Int
    public var halfLen: Int
    public var numPeriods: Int
    public var position: Int
    public var home: Int?
    public var away: Int?
    public var etLen: Int?
    public var penHome: Int?
    public var penAway: Int?

    /// Largest value of a uint16 field.
    public static let uint16Max = 65535
    /// `penHome`/`penAway` when no Shootout was played (FIT uint8 invalid), so 0-0 stays distinct.
    public static let penNotPlayed = 255
    /// `etLen` when Extra time was not played.
    public static let etNotPlayed = 0

    public init(
        period: Int, stoppageSec: Int, lapPlayingSec: Int, lapSidelineSec: Int,
        totalPlayingSec: Int, totalSidelineSec: Int, halfLen: Int, numPeriods: Int,
        position: Int, home: Int?, away: Int?, etLen: Int?, penHome: Int?, penAway: Int?
    ) {
        self.period = period
        self.stoppageSec = stoppageSec
        self.lapPlayingSec = lapPlayingSec
        self.lapSidelineSec = lapSidelineSec
        self.totalPlayingSec = totalPlayingSec
        self.totalSidelineSec = totalSidelineSec
        self.halfLen = halfLen
        self.numPeriods = numPeriods
        self.position = position
        self.home = home
        self.away = away
        self.etLen = etLen
        self.penHome = penHome
        self.penAway = penAway
    }

    /// Milliseconds to uint16 seconds: min(65535, ms / 1000), 0 for ms <= 0.
    public static func secU16(_ ms: Int64) -> Int {
        if ms <= 0 { return 0 }
        let s = ms / 1000
        return s > Int64(uint16Max) ? uint16Max : Int(s)
    }

    /// Facts from Core values, as the Garmin controller computes its field writes. `score` is
    /// nil without score fields. Without `knockoutFields` the knockout facts are nil; with them,
    /// `etLenPlayed` nil gives 0 and `pens` nil gives 255/255.
    public static func of(
        period: Int, stoppageMs: Int64, lapPlayingMs: Int64, lapSidelineMs: Int64,
        totalPlayingMs: Int64, totalSidelineMs: Int64, halfLen: Int, numPeriods: Int,
        position: Int, score: (home: Int, away: Int)?, knockoutFields: Bool,
        etLenPlayed: Int?, pens: (home: Int, away: Int)?
    ) -> MatchFacts {
        MatchFacts(
            period: period,
            stoppageSec: secU16(stoppageMs),
            lapPlayingSec: secU16(lapPlayingMs),
            lapSidelineSec: secU16(lapSidelineMs),
            totalPlayingSec: secU16(totalPlayingMs),
            totalSidelineSec: secU16(totalSidelineMs),
            halfLen: halfLen,
            numPeriods: numPeriods,
            position: position,
            home: score?.home,
            away: score?.away,
            etLen: knockoutFields ? (etLenPlayed ?? etNotPlayed) : nil,
            penHome: knockoutFields ? (pens?.home ?? penNotPlayed) : nil,
            penAway: knockoutFields ? (pens?.away ?? penNotPlayed) : nil
        )
    }
}
