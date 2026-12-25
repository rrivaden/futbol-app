import Foundation
@testable import FutbolCore

/// Seeds of the Apple P3 records written to `shared/fixtures/match-record/generated/` and used by
/// the cross-core test.
let P3_FIXED_SEEDS: [UInt32] = [3001, 3002, 3003, 3004, 3005]

/// A random finished Match on the real controller, built with `MatchRecordBuilder`. The Match is
/// bounded to 6 h (rule 10) and lengths go through SettingsModel (rule 16 by its cap). The sample
/// log and the metrics deliberately include out-of-range values (HR 0...300, speed -2...20 m/s,
/// accuracy 0...80 m and nil, lat/lon slightly outside range, sample times before kickoff and
/// after the Summary entry, unsorted pairs), so P3 checks that the builder drops or nils them.
func p3Record(seed: UInt32) -> MatchRecord { p3Match(seed: seed).record }

/// `p3Record` with the rig left at Summary (or the Save menu), so a test can compare the record
/// with the live presenters at the moment it was built.
func p3Match(seed: UInt32) -> (rig: ControllerRig, record: MatchRecord) {
    let rng = Prng(Int(seed))
    let r = ControllerRig()
    RandomMatch.kickoff(r, rng)
    let kickoffEpoch = r.ctl.kickoffEpochMs() ?? 0
    var guardSteps = 0
    // Play until Summary, at most 6 h of Match time.
    while r.ctl.getState() != .summary && r.ctl.getState() != .saveMenu && guardSteps < 80 {
        guardSteps += 1
        if (r.time.nowMs() - (r.ctl.kickoffNowMs() ?? 0)) > 5 * 3_600_000 {
            if r.ctl.getState() == .paused { r.ctl.onStopTapped() } else if r.ctl.getState() == .playing { r.ctl.onButton(); r.ctl.onStopTapped() } else if r.ctl.getState() == .halftime { r.ctl.onEndMatchConfirmed() } else if r.ctl.getState() == .fullTime { r.ctl.onFullTimeEndMatch() } else if r.ctl.getState() == .shootout { r.ctl.onEndShootoutConfirmed() }
            continue
        }
        RandomMatch.step(r, rng, lost: true)
        if r.ctl.getState() == .preMatch { RandomMatch.kickoff(r, rng) }
        if rng.intIn(0, 25) == 0 && r.ctl.getState() == .paused { r.ctl.onStopTapped() }
    }
    if r.ctl.getState() != .summary && r.ctl.getState() != .saveMenu {
        if r.ctl.getState() == .playing { r.ctl.onButton() }
        if r.ctl.getState() == .paused { r.ctl.onStopTapped() } else { r.ctl.onRecorderLost() }
    }
    // Out-of-range metrics at the end: calories may be beyond 10,000.
    if rng.intIn(0, 4) == 0 { r.met.calories = rng.intIn(9000, 12000) }
    // Save happens with the Summary on screen, after at least one tick: the live page's
    // snapshot (per tick) then equals the last metrics read, which the builder reads.
    r.ctl.tick()
    let start = r.ctl.kickoffEpochMs() ?? kickoffEpoch
    let end = r.ctl.epochAt(r.ctl.summaryEntryNowMs() ?? 0) ?? start
    var route: [RoutePoint] = []
    var hr: [HrSample] = []
    let span = max(Int64(1), end - start)
    for _ in 0..<rng.intIn(0, 400) {
        let t = start - 60_000 + Int64(rng.intIn(0, Int(min(span + 120_000, 2_000_000_000))))
        let lat = Double(rng.intIn(-9100, 9100)) / 100
        let lon = Double(rng.intIn(-18100, 18100)) / 100
        let acc: Double? = rng.intIn(0, 9) == 0 ? nil : Double(rng.intIn(0, 80))
        let sp: Double? = rng.intIn(0, 5) == 0 ? nil : Double(rng.intIn(-20, 200)) / 10
        route.append(RoutePoint(epochMs: t, lat: lat, lon: lon, accuracyM: acc, speedMps: sp))
    }
    for _ in 0..<rng.intIn(0, 400) {
        let t = start - 60_000 + Int64(rng.intIn(0, Int(min(span + 120_000, 2_000_000_000))))
        hr.append(HrSample(epochMs: t, bpm: rng.intIn(0, 300)))
    }
    let id = String(format: "%08x-0000-4000-8000-%012x", seed, seed)
    guard let input = MatchRecordBuilder.Input.from(r.ctl, id: id, app: .watchos, appVersion: FutbolCore.version) else {
        fatalError("P3 generator: no Match_Record input for seed \(seed)")
    }
    return (r, MatchRecordBuilder.build(input, route: route, hr: hr))
}

func p3Records(seeds: [UInt32]) -> [MatchRecord] { seeds.map { p3Record(seed: $0) } }
