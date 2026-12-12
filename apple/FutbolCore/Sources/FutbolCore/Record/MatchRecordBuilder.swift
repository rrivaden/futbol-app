import Foundation

/// Builds a watch Match_Record from the controller's final read model plus the sample log
/// (design "Read model for the Match_Record builder"; "Invariants and their owners": a record
/// built by the Core is valid, whatever the sample log holds). The builder never edits the
/// controller; `Input.from` copies what it needs, so tests can also build an `Input` directly.
///
/// Validity rules (the same as the Android_Core, so both build the same record):
/// - `start = kickoffEpochMs`, `end = max(start, epochAt(summaryEntryNowMs))`. Each Period's
///   `kickoffEpochMs` is clamped into `start...end`, its `endEpochMs` (the Summary entry for the
///   open Period) into `kickoffEpochMs...end`.
/// - Period stats: `distanceM` outside 0...50,000 and `maxSpeedMps` outside 0...15 become nil;
///   `avgHr` and `maxHr` are a pair: if either is nil or outside 20...250, or `avgHr > maxHr`,
///   both become nil (rules 24, 25).
/// - `totals`: Playing and Sideline summed; `elapsedMs` the frozen Elapsed (or `end − start`
///   when nil), at least 0; `distanceM` the sum of the Period distances (nil if none, nil
///   outside 0...50,000); `avgHr` the Period values weighted by `playingMs`, rounded half away
///   from zero (plain mean when the weight is 0), nil outside 20...250; `maxHr` and
///   `maxSpeedMps` the maxima of the Period values; `calories` from the last metrics, nil
///   outside 0...10,000.
/// - `shootout`: counted from the scored kicks, `kicks` always present (rules 30, 31).
/// - `score`: present iff `scoreOn` at kickoff, `{0, 0}` without a goal (rule 27).
/// - Route: points with `epochMs` in `start...end` and non-nil `accuracyM` (rule 36), sorted by
///   `epochMs` (stable), then points with lat outside −90...90, lon outside −180...180 or
///   `accuracyM` outside 0...50 dropped; a non-finite speed or one outside 0...15 becomes nil;
///   the first 30,000 kept.
/// - HR: samples with `epochMs` in `start...end` and `bpm` in 20...250, sorted (stable), the
///   first 30,000 kept.
/// - Rule 10 (Match ≤ 6 h) is not enforced here, as in the Android_Core.
public enum MatchRecordBuilder {
    /// The read model at Summary. Times are controller `nowMs` unless named epoch.
    public struct Input: Equatable, Sendable {
        public var id: String
        public var app: MatchRecord.App
        public var appVersion: String?
        public var endReason: MatchState.EndReason
        public var kickoffNowMs: Int64
        public var kickoffEpochMs: Int64
        /// Last entry into Summary (after a Resume, the later one).
        public var summaryEntryNowMs: Int64
        public var settings: KickoffSettings
        public var periodTimes: [PeriodTimes]
        public var periodStats: [PeriodStats]
        /// Nil when the score was off at kickoff.
        public var score: MatchRecord.TeamScore?
        public var shootoutPlayed: Bool
        public var shootoutKicks: [Shootout.Kick]
        /// Wall-clock elapsed at Summary; nil falls back to the Match span.
        public var elapsedMs: Int64?
        public var lastMetrics: MetricsSnapshot

        public init(
            id: String, app: MatchRecord.App, appVersion: String?, endReason: MatchState.EndReason,
            kickoffNowMs: Int64, kickoffEpochMs: Int64, summaryEntryNowMs: Int64, settings: KickoffSettings,
            periodTimes: [PeriodTimes], periodStats: [PeriodStats], score: MatchRecord.TeamScore?,
            shootoutPlayed: Bool, shootoutKicks: [Shootout.Kick], elapsedMs: Int64?, lastMetrics: MetricsSnapshot
        ) {
            self.id = id
            self.app = app
            self.appVersion = appVersion
            self.endReason = endReason
            self.kickoffNowMs = kickoffNowMs
            self.kickoffEpochMs = kickoffEpochMs
            self.summaryEntryNowMs = summaryEntryNowMs
            self.settings = settings
            self.periodTimes = periodTimes
            self.periodStats = periodStats
            self.score = score
            self.shootoutPlayed = shootoutPlayed
            self.shootoutKicks = shootoutKicks
            self.elapsedMs = elapsedMs
            self.lastMetrics = lastMetrics
        }

        /// Copies the read model of `c`. Nil before the first kickoff, before Summary was
        /// entered, or with no end reason.
        public static func from(_ c: MatchController, id: String, app: MatchRecord.App, appVersion: String?) -> Input? {
            guard let kNow = c.kickoffNowMs(), let kEpoch = c.kickoffEpochMs(), let sNow = c.summaryEntryNowMs(),
                  let ks = c.kickoffSettings(), let reason = c.endReason() else { return nil }
            return Input(
                id: id, app: app, appVersion: appVersion, endReason: reason, kickoffNowMs: kNow,
                kickoffEpochMs: kEpoch, summaryEntryNowMs: sNow, settings: ks, periodTimes: c.periodTimes(),
                periodStats: c.periodStats(),
                score: c.score().map { MatchRecord.TeamScore(home: $0.home(), away: $0.away()) },
                shootoutPlayed: c.shootout() != nil, shootoutKicks: c.shootoutKicks(),
                elapsedMs: c.summaryElapsedMs() ?? c.lastMetrics().elapsedTimeMs, lastMetrics: c.lastMetrics()
            )
        }
    }

    /// The record for the controller's read model and the sample log; nil without a finished
    /// Match (see `Input.from`). `id` is written in lower case, as the design example.
    public static func build(
        controller: MatchController, id: UUID, app: MatchRecord.App = .watchos, appVersion: String?,
        route: [RoutePoint], hr: [HrSample]
    ) -> MatchRecord? {
        guard let input = Input.from(controller, id: id.uuidString.lowercased(), app: app, appVersion: appVersion) else {
            return nil
        }
        return build(input, route: route, hr: hr)
    }

    public static func build(_ input: Input, route: [RoutePoint], hr: [HrSample]) -> MatchRecord {
        func epoch(_ t: Int64) -> Int64 { input.kickoffEpochMs + (t - input.kickoffNowMs) }
        let start = input.kickoffEpochMs
        let end = max(start, epoch(input.summaryEntryNowMs))
        var statsBy: [Int: PeriodStats] = [:]
        for s in input.periodStats { statsBy[s.period] = s }
        let periods: [MatchRecord.Period] = stableSorted(input.periodTimes, by: { Int64($0.period) }).map { pt in
            let s = statsBy[pt.period] ?? PeriodStats(period: pt.period)
            let k = clamp(epoch(pt.kickoffNowMs), start, end)
            let avg = inRange(s.avgHr, 20, 250)
            let mx = inRange(s.maxHr, 20, 250)
            let hrOk = avg != nil && mx != nil && (avg ?? 0) <= (mx ?? 0)
            return MatchRecord.Period(
                period: pt.period,
                kickoffEpochMs: k,
                endEpochMs: clamp(epoch(pt.endNowMs ?? input.summaryEntryNowMs), k, end),
                durationMs: s.durationMs,
                stoppageMs: s.stoppageMs,
                playingMs: s.playingMs,
                sidelineMs: s.sidelineMs,
                distanceM: inRange(s.distanceM, 0, 50_000),
                avgHr: hrOk ? avg : nil,
                maxHr: hrOk ? mx : nil,
                maxSpeedMps: inRange(s.maxSpeedMps, 0, 15)
            )
        }
        let kicks = input.shootoutKicks.map { MatchRecord.Kick(home: $0.home, scored: $0.scored) }
        let shootout = input.shootoutPlayed
            ? MatchRecord.ShootoutResult(
                home: kicks.filter { $0.home && $0.scored }.count,
                away: kicks.filter { !$0.home && $0.scored }.count,
                kicks: kicks
            )
            : nil
        let ks = input.settings
        let routeOut = stableSorted(route.filter { $0.epochMs >= start && $0.epochMs <= end && $0.accuracyM != nil }, by: \.epochMs)
            .filter { p in
                let acc = p.accuracyM ?? -1
                return p.lat >= -90 && p.lat <= 90 && p.lon >= -180 && p.lon <= 180 && acc >= 0 && acc <= 50
            }
            .map { p -> RoutePoint in
                var q = p
                q.speedMps = inRange(p.speedMps, 0, 15)
                return q
            }
            .prefix(MatchRecordValidator.maxItems)
        let hrOut = stableSorted(hr.filter { $0.epochMs >= start && $0.epochMs <= end && $0.bpm >= 20 && $0.bpm <= 250 }, by: \.epochMs)
            .prefix(MatchRecordValidator.maxItems)
        return MatchRecord(
            id: input.id,
            app: input.app.rawValue,
            appVersion: input.appVersion,
            startEpochMs: start,
            endEpochMs: end,
            endReason: input.endReason.garminName,
            settings: MatchRecord.Settings(
                halfLen: ks.halfLen, numPeriods: ks.numPeriods, etLen: ks.etLen,
                knockoutAtKickoff: ks.knockoutAtKickoff, scoreOn: ks.scoreOn, position: ks.position
            ),
            periods: periods,
            totals: totals(periods, input, end - start),
            score: ks.scoreOn ? (input.score ?? MatchRecord.TeamScore(home: 0, away: 0)) : nil,
            shootout: shootout,
            route: Array(routeOut),
            hr: Array(hrOut)
        )
    }

    private static func totals(_ periods: [MatchRecord.Period], _ input: Input, _ spanMs: Int64) -> MatchRecord.Totals {
        let dist = periods.compactMap(\.distanceM)
        let withHr = periods.filter { $0.avgHr != nil }
        let weight = withHr.reduce(Int64(0)) { $0 + $1.playingMs }
        var avgHr: Int?
        if !withHr.isEmpty {
            let mean: Double
            if weight == 0 {
                mean = Double(withHr.reduce(Int64(0)) { $0 + Int64($1.avgHr ?? 0) }) / Double(withHr.count)
            } else {
                mean = Double(withHr.reduce(Int64(0)) { $0 + Int64($1.avgHr ?? 0) * $1.playingMs }) / Double(weight)
            }
            avgHr = Int(mean.rounded(.toNearestOrAwayFromZero))
        }
        return MatchRecord.Totals(
            playingMs: periods.reduce(0) { $0 + $1.playingMs },
            sidelineMs: periods.reduce(0) { $0 + $1.sidelineMs },
            elapsedMs: max(0, input.elapsedMs ?? spanMs),
            distanceM: dist.isEmpty ? nil : inRange(dist.reduce(0, +), 0, 50_000),
            avgHr: inRange(avgHr, 20, 250),
            maxHr: periods.compactMap(\.maxHr).max(),
            maxSpeedMps: periods.compactMap(\.maxSpeedMps).max(),
            calories: inRange(input.lastMetrics.calories.map(Double.init), 0, 10_000)
        )
    }

    private static func clamp(_ v: Int64, _ lo: Int64, _ hi: Int64) -> Int64 { min(max(v, lo), hi) }

    private static func inRange(_ v: Double?, _ lo: Double, _ hi: Double) -> Double? {
        guard let v, v.isFinite, v >= lo, v <= hi else { return nil }
        return v
    }

    private static func inRange(_ v: Int?, _ lo: Int, _ hi: Int) -> Int? {
        guard let v, v >= lo, v <= hi else { return nil }
        return v
    }

    /// Sort by key, keeping the input order of equal keys.
    private static func stableSorted<T>(_ a: [T], by key: (T) -> Int64) -> [T] {
        a.enumerated().sorted { x, y in
            let kx = key(x.element)
            let ky = key(y.element)
            return kx != ky ? kx < ky : x.offset < y.offset
        }.map(\.element)
    }
}
