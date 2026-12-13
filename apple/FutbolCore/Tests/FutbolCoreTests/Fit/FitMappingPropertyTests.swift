// Feature: multi-platform-watch-apps, Property 16: FIT mapping validity
//
// For any generated FitActivity with the Garmin_App developer data id and fields, FitImportMapper
// gives a record that passes MatchRecordValidator, has one Period per lap in lap order and the
// facts of the developer fields; for any activity without them it gives the "Not a Futbol
// activity" result. Activities have 2 to 4 laps in time order (with or without a Break between
// them), records at 1 Hz from the first kickoff to the end of the last Period, random developer
// values in range, optional score and knockout fields, and sometimes no fields 10 to 13.
// Port of android/core/src/test/kotlin/futbol/core/fit/FitMappingPropertyTest.kt: same seeds,
// iterations and draw order (task 9.27).
// **Validates: Requirements 21.2, 21.3**
import Foundation
import XCTest
@testable import FutbolCore

final class FitMappingPropertyTests: XCTestCase {
    private typealias S = FitTestSupport
    private let seedBase = 103_000
    private let iterations = 150

    private struct Gen {
        let a: FitActivity
        let halfLen: Int
        let position: Int
        let score: (Int, Int)?
        let et: Int?
        let pens: (Int, Int)?
    }

    private func generate(_ rng: Prng) -> Gen {
        // First draw: the low bits of later Prng draws are correlated with the earlier branches.
        let modern = (rng.next() >> 16) % 4 != 0
        let halfLen = rng.intIn(1, 60)
        let position = rng.intIn(0, 4)
        var score: (Int, Int)? = nil
        if rng.intIn(0, 3) != 0 {
            let h = rng.intIn(0, 20)
            score = (h, rng.intIn(0, 20))
        }
        let knockout = rng.bool()
        let et: Int? = knockout ? rng.intIn(0, halfLen) : nil
        var pens: (Int, Int)? = nil
        if knockout {
            if rng.bool() {
                let h = rng.intIn(0, 30)
                pens = (h, rng.intIn(0, 30))
            } else {
                pens = (255, 255)
            }
        }
        var laps: [FitLap] = []
        var t = S.t0
        var lastEnd = S.t0
        var totalPlaying: Int64 = 0
        var totalSideline: Int64 = 0
        let lapCount = rng.intIn(2, 4)
        for p in 1...lapCount {
            if p > 1 { t += rng.bool() ? 0 : Int64(rng.intIn(1, 900)) }
            let playing = rng.intIn(30, 900)
            let sideline = modern ? rng.intIn(0, 120) : 0
            let duration = playing + sideline
            var lapDev = S.dev((0, Int64(p)), (1, Int64(rng.intIn(0, min(300, duration)))))
            if modern { lapDev = lapDev + S.dev((10, Int64(playing)), (11, Int64(sideline))) }
            let timer = Double(modern ? duration + rng.intIn(0, 600) : playing)
            laps.append(FitLap(startTime: t, totalTimerTimeS: timer, dev: lapDev))
            totalPlaying += Int64(playing)
            totalSideline += Int64(sideline)
            t += Int64(duration)
            lastEnd = t
        }
        var sDev = S.dev((2, Int64(halfLen)), (3, 2), (4, Int64(position)))
        if let sc = score { sDev = sDev + S.dev((5, Int64(sc.0)), (6, Int64(sc.1))) }
        if let e = et, let pn = pens { sDev = sDev + S.dev((7, Int64(e)), (8, Int64(pn.0)), (9, Int64(pn.1))) }
        if modern { sDev = sDev + S.dev((12, totalPlaying), (13, totalSideline)) }
        var dist = 0.0
        // Kotlin Int: 32-bit wrapping, as the Kotlin generator.
        var lat = Int32(truncatingIfNeeded: rng.intIn(-700_000_000, 700_000_000))
        var lon = Int32(truncatingIfNeeded: rng.intIn(-2_000_000_000, 2_000_000_000))
        var records: [FitRecord] = []
        records.reserveCapacity(Int(lastEnd - S.t0) + 1)
        for s in S.t0...lastEnd {
            dist += Double(rng.intIn(0, 60)) / 10.0
            lat = lat &+ Int32(truncatingIfNeeded: rng.intIn(-300, 300))
            lon = lon &+ Int32(truncatingIfNeeded: rng.intIn(-300, 300))
            let noFix = rng.intIn(0, 19) == 0
            // Same argument evaluation order as the Kotlin constructor call.
            let distanceM: Double? = rng.intIn(0, 9) == 0 ? nil : dist
            let heartRate: Int? = rng.intIn(0, 9) == 0 ? nil : rng.intIn(60, 200)
            let speed: Double? = rng.intIn(0, 9) == 0 ? nil : Double(rng.intIn(0, 90)) / 10.0
            let accuracy: Double? = rng.intIn(0, 4) == 0 ? nil : Double(rng.intIn(1, 50))
            records.append(FitRecord(
                timestamp: s,
                latSemicircles: noFix ? nil : lat,
                lonSemicircles: noFix ? nil : lon,
                distanceM: distanceM,
                heartRate: heartRate,
                enhancedSpeedMps: speed,
                gpsAccuracyM: accuracy
            ))
        }
        let elapsed = Double(lastEnd - S.t0 + Int64(rng.intIn(0, 60)))
        let calories = Double(rng.intIn(100, 2000))
        let session = FitSession(
            startTime: S.t0, totalElapsedTimeS: elapsed, totalDistanceM: dist, avgHr: 140, maxHr: 200,
            enhancedMaxSpeedMps: 9.0, totalCalories: calories, dev: sDev
        )
        var fileId = S.fileId
        fileId.serialNumber = Int64(rng.next())
        fileId.timeCreated = S.t0 + Int64(rng.intIn(0, 100))
        let a = FitActivity(
            fileId: fileId, sessions: [session], laps: laps, records: records,
            developerDataIds: S.futbolDevData, fieldDescriptions: shuffled(S.futbolFields, rng)
        )
        return Gen(a: a, halfLen: halfLen, position: position, score: score, et: et, pens: pens)
    }

    private func shuffled<T>(_ l: [T], _ rng: Prng) -> [T] {
        var m = l
        for i in stride(from: m.count - 1, through: 0, by: -1) {
            let j = rng.intIn(0, i)
            m.swapAt(i, j)
        }
        return m
    }

    private func check(_ ok: Bool, _ message: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure(message()) }
    }

    func testMappingIsValid() throws {
        var shootouts = 0
        var older = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let g = generate(rng)
            let w = "seed=\(seed) step=map"
            let result = FitImportMapper.map(g.a, nil, newId: { "00000000-0000-4000-8000-" + String(format: "%012d", seed) })
            guard case .mapped(let r) = result else { throw PropertyFailure("\(w): expected mapped, got \(result)") }
            let v = MatchRecordValidator.validate(MatchRecordCodec.encode(r))
            try check(v == .valid, "\(w) validator \(v)")
            try check(g.a.laps.count == r.periods.count, "\(w) periods \(r.periods.count) laps \(g.a.laps.count)")
            for (k, lap) in g.a.laps.enumerated() {
                let want = Int(lap.dev[FitActivity.DevKey(devIndex: S.devIndex, fieldNumber: 0)]!)
                try check(want == r.periods[k].period, "\(w) period[\(k)] \(r.periods[k].period) want \(want)")
                let ko = FitImportMapper.epochMs(lap.startTime!)
                try check(ko == r.periods[k].kickoffEpochMs, "\(w) kickoff[\(k)] \(r.periods[k].kickoffEpochMs) want \(ko)")
            }
            let s = r.settings
            try check(
                [s.halfLen, s.numPeriods, s.position] == [g.halfLen, 2, g.position],
                "\(w) settings \([s.halfLen, s.numPeriods, s.position]) want \([g.halfLen, 2, g.position])"
            )
            try check(s.scoreOn == (g.score != nil), "\(w) scoreOn \(s.scoreOn)")
            let wantScore = g.score.map { MatchRecord.TeamScore(home: $0.0, away: $0.1) }
            try check(r.score == wantScore, "\(w) score \(String(describing: r.score)) want \(String(describing: wantScore))")
            try check(s.knockoutAtKickoff == (g.et != nil), "\(w) knockoutAtKickoff \(s.knockoutAtKickoff)")
            let wantEt: Int
            if let e = g.et, e > 0 { wantEt = e } else { wantEt = min(15, g.halfLen) }
            try check(s.etLen == wantEt, "\(w) etLen \(s.etLen) want \(wantEt)")
            var wantShootout: MatchRecord.ShootoutResult? = nil
            if let pn = g.pens, pn.0 != 255 { wantShootout = MatchRecord.ShootoutResult(home: pn.0, away: pn.1, kicks: nil) }
            try check(
                r.shootout == wantShootout,
                "\(w) shootout \(String(describing: r.shootout)) want \(String(describing: wantShootout))"
            )
            if wantShootout != nil { shootouts += 1 }
            if g.a.laps[0].dev.count == 2 { older += 1 }
            // Without the Garmin_App developer data id and fields: Not a Futbol activity.
            var noDev = g.a
            noDev.developerDataIds = []
            var otherApp = g.a
            otherApp.developerDataIds = [FitActivity.DevDataId(
                index: 0, applicationId: String(format: "%08x", seed) + "-0000-4000-8000-000000000000", applicationVersion: 1
            )]
            let drop = rng.bool() ? "half_length" : "period"
            var noField = g.a
            noField.fieldDescriptions = g.a.fieldDescriptions.filter { $0.name != drop }
            for (name, x) in [("no developer data id", noDev), ("other app id", otherApp), ("no \(drop) description", noField)] {
                let got = FitImportMapper.map(x, nil)
                try check(got == .notFutbol, "\(w) \(name): expected notFutbol, got \(got)")
            }
        }
        try check(shootouts > 10 && older > 10, "coverage shootouts=\(shootouts) older=\(older)")
    }
}
