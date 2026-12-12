import Foundation
import FutbolCore

/// A HealthKit metadata value: every value is an integer `NSNumber`, except `FutbolMatchId`
/// and `FutbolEndReason`, which are strings (design "Health store mapping").
enum HealthValue: Equatable, Sendable {
    case int(Int)
    case text(String)
}

/// One `.segment` `HKWorkoutEvent` per Period, kickoff to end of Period, with its lap metadata.
struct HealthSegment: Equatable, Sendable {
    var startEpochMs: Int64
    var endEpochMs: Int64
    var metadata: [String: HealthValue]
}

/// Pure mapping from a Match to the HealthKit workout (design "Health store mapping"):
/// segments with the FIT lap fields, `.lap` events at each later kickoff, and the workout
/// metadata with the FIT session fields plus `FutbolMatchId` and `FutbolEndReason`. Absent keys
/// mean not applicable, as absent FIT fields do.
enum HealthMapping {
    static let period = "FutbolPeriod"
    static let stoppageSeconds = "FutbolStoppageSeconds"
    static let playingSeconds = "FutbolPlayingSeconds"
    static let sidelineSeconds = "FutbolSidelineSeconds"
    static let halfLength = "FutbolHalfLength"
    static let numPeriods = "FutbolNumPeriods"
    static let position = "FutbolPosition"
    static let homeScore = "FutbolHomeScore"
    static let awayScore = "FutbolAwayScore"
    static let etLength = "FutbolEtLength"
    static let penHome = "FutbolPenHome"
    static let penAway = "FutbolPenAway"
    static let totalPlayingSeconds = "FutbolTotalPlayingSeconds"
    static let totalSidelineSeconds = "FutbolTotalSidelineSeconds"
    static let matchId = "FutbolMatchId"
    static let endReason = "FutbolEndReason"

    /// One segment per Period of the record, with FIT lap fields 0, 1, 10 and 11.
    static func segments(_ r: MatchRecord) -> [HealthSegment] {
        r.periods.map { p in
            HealthSegment(startEpochMs: p.kickoffEpochMs, endEpochMs: p.endEpochMs, metadata: [
                period: .int(p.period),
                stoppageSeconds: .int(MatchFacts.secU16(p.stoppageMs)),
                playingSeconds: .int(MatchFacts.secU16(p.playingMs)),
                sidelineSeconds: .int(MatchFacts.secU16(p.sidelineMs)),
            ])
        }
    }

    /// `.lap` event times: each kickoff after the first (the live recorder adds them as they
    /// happen; a recovered workout gets them from the record).
    static func lapEpochs(_ r: MatchRecord) -> [Int64] {
        r.periods.dropFirst().map(\.kickoffEpochMs)
    }

    /// Workout metadata from the session facts (FIT session fields 2-9, 12, 13).
    static func workoutMetadata(_ f: MatchFacts, matchId id: String, endReason reason: String?) -> [String: HealthValue] {
        var m: [String: HealthValue] = [
            halfLength: .int(f.halfLen),
            numPeriods: .int(f.numPeriods),
            position: .int(f.position),
            totalPlayingSeconds: .int(f.totalPlayingSec),
            totalSidelineSeconds: .int(f.totalSidelineSec),
            matchId: .text(id),
        ]
        if let v = f.home { m[homeScore] = .int(v) }
        if let v = f.away { m[awayScore] = .int(v) }
        if let v = f.etLen { m[etLength] = .int(v) }
        if let v = f.penHome { m[penHome] = .int(v) }
        if let v = f.penAway { m[penAway] = .int(v) }
        if let reason { m[endReason] = .text(reason) }
        return m
    }

    /// The session facts a record implies, for a workout saved after recovery (no live facts):
    /// settings at kickoff, the score, `etLen` 0 until Extra time and the Shootout Score 255
    /// until a Shootout, both only with Knockout on at kickoff, as the Core pushes them.
    static func facts(from r: MatchRecord) -> MatchFacts {
        let n = r.settings.numPeriods
        let ko = r.settings.knockoutAtKickoff
        let etPlayed = r.periods.contains { Periods.isEt($0.period, n) }
        let last = r.periods.last
        return MatchFacts(
            period: last?.period ?? 0,
            stoppageSec: MatchFacts.secU16(last?.stoppageMs ?? 0),
            lapPlayingSec: MatchFacts.secU16(last?.playingMs ?? 0),
            lapSidelineSec: MatchFacts.secU16(last?.sidelineMs ?? 0),
            totalPlayingSec: MatchFacts.secU16(r.totals.playingMs),
            totalSidelineSec: MatchFacts.secU16(r.totals.sidelineMs),
            halfLen: r.settings.halfLen,
            numPeriods: n,
            position: r.settings.position,
            home: r.score?.home,
            away: r.score?.away,
            etLen: ko ? (etPlayed ? r.settings.etLen : MatchFacts.etNotPlayed) : nil,
            penHome: ko ? (r.shootout?.home ?? MatchFacts.penNotPlayed) : nil,
            penAway: ko ? (r.shootout?.away ?? MatchFacts.penNotPlayed) : nil
        )
    }
}
