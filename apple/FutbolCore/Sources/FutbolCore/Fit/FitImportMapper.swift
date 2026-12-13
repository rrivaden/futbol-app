import Foundation
/// Maps a Garmin_App `FitActivity` to a `MatchRecord` (design "Garmin FIT import" step 4, the
/// mapping table; Requirements 21.2, 21.3; port of `android/core/.../fit/FitImportMapper.kt`). No
/// match rule runs and the mapper does not validate: the caller runs `MatchRecordValidator` on the
/// result (design step 5).
///
/// Check order: file type and session (`.failed`), then the Futbol check (`.notFutbol`), then the
/// `file_id` parts and the other required values (`.failed`).
///
/// - Futbol check: a `developer_data_id` with application id `garminAppId` and field descriptions
///   from that index for session field 2 `half_length` and lap field 0 `period`.
/// - Times: epoch ms = (FIT seconds + 631 065 600)·1000; durations round(seconds·1000) with the
///   Kotlin `Math.round` rule.
/// - Per-Period stats from the records with `kickoff ≤ t ≤ end`: distance = last − first non-nil
///   record distance, avgHr = (sum + n/2)/n, maxHr and maxSpeedMps the maxima; nil without values.
/// - `fitActivityId` = `<manufacturer>-<product>-<serial_number>-<time_created>` in decimal,
///   `time_created` as raw FIT seconds.
///
/// The input comes from an untrusted file, so the integer arithmetic wraps and narrowing to `Int`
/// truncates to 32 bits, as the Kotlin `Long` arithmetic and `Long.toInt()` do: no input traps,
/// and both cores give the same record.
public enum FitImportMapper {
    public static let garminAppId = "d5ab6c61-a7c3-46f6-9dad-a1ecb885baae"
    public static let fileTypeActivity = 4
    public static let fitEpochOffsetS: Int64 = 631_065_600
    public static let penNotPlayed: Int64 = 255

    // Developer field numbers (docs/fit-schema.md).
    public static let fPeriod = 0
    public static let fStoppage = 1
    public static let fHalfLength = 2
    public static let fNumPeriods = 3
    public static let fPosition = 4
    public static let fHomeScore = 5
    public static let fAwayScore = 6
    public static let fEtLength = 7
    public static let fPenHome = 8
    public static let fPenAway = 9
    public static let fPlaying = 10
    public static let fSideline = 11
    public static let fTotalPlaying = 12
    public static let fTotalSideline = 13

    public enum Result: Equatable, Sendable {
        case mapped(MatchRecord)
        /// "Not a Futbol activity".
        case notFutbol
        /// "Import failed"; `reason` names the missing or wrong value (for the W log).
        case failed(reason: String)
    }

    private struct Fail: Error {
        let reason: String
    }

    public static func epochMs(_ fitSeconds: Int64) -> Int64 { (fitSeconds &+ fitEpochOffsetS) &* 1000 }

    public static func degrees(_ semicircles: Int32) -> Double { Double(semicircles) * 180.0 / 2147483648.0 }

    private static func ms(_ seconds: Double) -> Int64 { javaRound(seconds * 1000) }

    /// Java `Math.round(double)`: nearest, ties toward positive infinity, NaN gives 0, saturating.
    static func javaRound(_ x: Double) -> Int64 {
        if x.isNaN { return 0 }
        let f = x.rounded(.down)
        let r = x - f >= 0.5 ? f + 1 : f
        if r >= 9_223_372_036_854_775_807.0 { return Int64.max }
        if r <= -9_223_372_036_854_775_808.0 { return Int64.min }
        return Int64(r)
    }

    /// Kotlin `Long.toInt()`.
    private static func int32(_ v: Int64) -> Int { Int(Int32(truncatingIfNeeded: v)) }

    /// Kotlin `List<Double>.maxOrNull()`: NaN when any value is NaN.
    private static func maxOrNil(_ xs: [Double]) -> Double? {
        if xs.contains(where: { $0.isNaN }) { return .nan }
        return xs.max()
    }

    /// The Garmin_App developer data index, or nil when the Futbol check fails.
    public static func futbolDevIndex(_ a: FitActivity) -> Int? {
        a.developerDataIds.first { d in
            d.applicationId?.lowercased() == garminAppId &&
                a.fieldDescriptions.contains { $0.devIndex == d.index && $0.fieldNumber == fHalfLength && $0.name == "half_length" } &&
                a.fieldDescriptions.contains { $0.devIndex == d.index && $0.fieldNumber == fPeriod && $0.name == "period" }
        }?.index
    }

    public static func map(
        _ activity: FitActivity, _ existingId: String?, newId: () -> String = { UUID().uuidString.lowercased() }
    ) -> Result {
        if activity.fileId.type != fileTypeActivity { return .failed(reason: "file_type") }
        guard let session = activity.sessions.first else { return .failed(reason: "session") }
        guard let dev = futbolDevIndex(activity) else { return .notFutbol }
        do {
            return .mapped(try record(activity, session, dev, existingId ?? newId()))
        } catch let f as Fail {
            return .failed(reason: f.reason)
        } catch {
            return .failed(reason: "\(error)")
        }
    }

    private static func record(_ a: FitActivity, _ s: FitSession, _ dev: Int, _ id: String) throws -> MatchRecord {
        let f = a.fileId
        guard let man = f.manufacturer, let prod = f.product, let serial = f.serialNumber, let created = f.timeCreated else {
            throw Fail(reason: "file_id")
        }
        func sDev(_ n: Int) -> Int64? { s.dev[FitActivity.DevKey(devIndex: dev, fieldNumber: n)] }
        guard let startS = s.startTime else { throw Fail(reason: "session.start_time") }
        guard let elapsedS = s.totalElapsedTimeS else { throw Fail(reason: "session.total_elapsed_time") }
        let start = epochMs(startS)
        let elapsed = ms(elapsedS)
        guard let halfLenV = sDev(fHalfLength) else { throw Fail(reason: "half_length") }
        let halfLen = int32(halfLenV)
        guard let numPeriodsV = sDev(fNumPeriods) else { throw Fail(reason: "num_periods") }
        let numPeriods = int32(numPeriodsV)
        guard let positionV = sDev(fPosition) else { throw Fail(reason: "position") }
        let position = int32(positionV)
        let home = sDev(fHomeScore)
        let away = sDev(fAwayScore)
        let et = sDev(fEtLength)
        let etLen: Int
        if let et, et > 0 { etLen = int32(et) } else { etLen = min(SettingsModel.defaultEtLen, halfLen) }

        let records: [(t: Int64, r: FitRecord)] = a.records.compactMap { r in r.timestamp.map { (epochMs($0), r) } }

        var periods: [MatchRecord.Period] = []
        for lap in a.laps {
            func lDev(_ n: Int) -> Int64? { lap.dev[FitActivity.DevKey(devIndex: dev, fieldNumber: n)] }
            guard let lapStart = lap.startTime else { throw Fail(reason: "lap.start_time") }
            let kickoff = epochMs(lapStart)
            guard let periodV = lDev(fPeriod) else { throw Fail(reason: "period") }
            let period = int32(periodV)
            let playing = lDev(fPlaying).map { $0 &* 1000 } ?? ms(lap.totalTimerTimeS ?? 0.0)
            let sideline = (lDev(fSideline) ?? 0) &* 1000
            let duration = playing &+ sideline
            let end = kickoff &+ duration
            let inside = records.filter { $0.t >= kickoff && $0.t <= end }.map(\.r)
            let dists = inside.compactMap(\.distanceM)
            let hrs = inside.compactMap(\.heartRate)
            let hrSum = hrs.reduce(Int64(0)) { $0 &+ Int64($1) }
            periods.append(MatchRecord.Period(
                period: period,
                kickoffEpochMs: kickoff,
                endEpochMs: end,
                durationMs: duration,
                stoppageMs: (lDev(fStoppage) ?? 0) &* 1000,
                playingMs: playing,
                sidelineMs: sideline,
                distanceM: dists.isEmpty ? nil : dists[dists.count - 1] - dists[0],
                avgHr: hrs.isEmpty ? nil : int32((hrSum &+ Int64(hrs.count / 2)) / Int64(hrs.count)),
                maxHr: hrs.max(),
                maxSpeedMps: maxOrNil(inside.compactMap(\.enhancedSpeedMps))
            ))
        }
        let ph = sDev(fPenHome)
        let pa = sDev(fPenAway)
        let route: [RoutePoint] = records.compactMap { e in
            guard let lat = e.r.latSemicircles, let lon = e.r.lonSemicircles,
                  periods.contains(where: { e.t >= $0.kickoffEpochMs && e.t <= $0.endEpochMs }) else { return nil }
            return RoutePoint(epochMs: e.t, lat: degrees(lat), lon: degrees(lon), accuracyM: e.r.gpsAccuracyM, speedMps: e.r.enhancedSpeedMps)
        }
        // Kotlin `first { }` cannot fail here: `dev` came from this list.
        let appVersion = a.developerDataIds.first { $0.index == dev }?.applicationVersion.map { String($0) }

        let shootout: MatchRecord.ShootoutResult?
        if let ph, let pa, ph != penNotPlayed, pa != penNotPlayed {
            shootout = MatchRecord.ShootoutResult(home: int32(ph), away: int32(pa), kicks: nil)
        } else {
            shootout = nil
        }
        let score: MatchRecord.TeamScore?
        if let home, let away { score = MatchRecord.TeamScore(home: int32(home), away: int32(away)) } else { score = nil }

        return MatchRecord(
            id: id,
            app: MatchRecord.App.garmin.rawValue,
            appVersion: appVersion,
            startEpochMs: start,
            endEpochMs: start &+ elapsed,
            endReason: nil,
            importRef: MatchRecord.ImportRef(fitActivityId: "\(man)-\(prod)-\(serial)-\(created)"),
            settings: MatchRecord.Settings(
                halfLen: halfLen,
                numPeriods: numPeriods,
                etLen: etLen,
                knockoutAtKickoff: et != nil,
                scoreOn: home != nil,
                position: position
            ),
            periods: periods,
            totals: MatchRecord.Totals(
                playingMs: sDev(fTotalPlaying).map { $0 &* 1000 } ?? periods.reduce(Int64(0)) { $0 &+ $1.playingMs },
                sidelineMs: sDev(fTotalSideline).map { $0 &* 1000 } ?? periods.reduce(Int64(0)) { $0 &+ $1.sidelineMs },
                elapsedMs: elapsed,
                distanceM: s.totalDistanceM,
                avgHr: s.avgHr,
                maxHr: s.maxHr,
                maxSpeedMps: s.enhancedMaxSpeedMps,
                calories: s.totalCalories
            ),
            score: score,
            shootout: shootout,
            route: route,
            hr: records.compactMap { e in e.r.heartRate.map { HrSample(epochMs: e.t, bpm: $0) } }
        )
    }
}
