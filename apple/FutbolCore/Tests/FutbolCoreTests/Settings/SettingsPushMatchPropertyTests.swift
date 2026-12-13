// Feature: multi-platform-watch-apps, Property 11: A push never alters a Match in progress
//
// For any intent sequence and a push received at any step between kickoff and Save or Discard,
// the read model at every step equals the one of the same sequence without the push, and after
// Save or Discard completes the settings equal the result of Property 10.
// Rig A runs the random sequence without a push. Rig B runs the same ops, receives the push after
// a random step from kickoff up to the step before Save or Discard, and calls
// PendingSettings.apply(settings, state, journalEmpty) after every step, as SettingsInbox does.
// Port of android/core/src/test/kotlin/futbol/core/settings/SettingsPushMatchPropertyTest.kt
// (same seeds, iteration count and step bound).
// **Validates: Requirements 18.5**
import Foundation
import XCTest
@testable import FutbolCore

final class SettingsPushMatchPropertyTests: XCTestCase {
    private let seedBase = 98_000
    private let iterations = 150
    private let maxRandomSteps = 120

    private struct ReadModel: Equatable {
        let state: MatchState.Id
        let period: Int
        let clockMs: Int64
        let periodLengthMs: Int64
        let stoppageMs: Int64
        let home: Int?
        let away: Int?
        let totalPlayingMs: Int64?
        let settings: SettingsPushGen.Values
        let numPeriods: Int
    }

    private func read(_ r: ControllerRig) -> ReadModel {
        let c = r.ctl
        return ReadModel(
            state: c.getState(), period: c.getPeriod(), clockMs: c.clockMs(), periodLengthMs: c.periodLengthMs(),
            stoppageMs: c.stoppageMs(), home: c.homeScore(), away: c.awayScore(), totalPlayingMs: c.totalPlayingMs(),
            settings: SettingsPushGen.of(r.settings), numPeriods: r.settings.numPeriods()
        )
    }

    private func check(_ ok: Bool, _ msg: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure("Property 11: " + msg()) }
    }

    func testProperty11PushWaitsForTheEndOfTheMatch() throws {
        var saves = 0
        var discards = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let driver = MatchDriver(rng)
            // Rig A: kickoff, random ops, then finish ops until PreMatch; ops and read models recorded.
            let a = ControllerRig()
            var ops: [MatchDriver.Op] = []
            var models: [ReadModel] = []
            func runA(_ op: MatchDriver.Op) {
                MatchDriver.run(a, op)
                ops.append(op)
                models.append(read(a))
            }
            runA(MatchDriver.Op(name: "button"))
            let randomSteps = rng.intIn(0, maxRandomSteps)
            while a.ctl.getState() != .preMatch && ops.count <= randomSteps { runA(driver.next()) }
            while a.ctl.getState() != .preMatch { runA(driver.finishOp(a.ctl.getState())) }
            if ops.last!.name == "save" { saves += 1 } else { discards += 1 }
            let endIdx = ops.count - 1
            let pushAt = rng.intIn(0, endIdx - 1)
            let push = SettingsPush(max(SettingsPushGen.seq(rng), 1), SettingsPushGen.values(rng, invalid: true))

            let b = ControllerRig()
            let ps = PendingSettings(FakeLogger())
            for (k, op) in ops.enumerated() {
                MatchDriver.run(b, op)
                if k == pushAt { ps.onPush(push) }
                let at = "seed=\(seed) step=\(k) op=\(op.name) pushAt=\(pushAt)"
                let got = read(b)
                try check(models[k] == got, "\(at): read model \(got) != \(models[k])")
                let before = SettingsPushGen.of(b.settings)
                let applied = ps.apply(b.settings, b.ctl.getState(), journalEmpty: b.journal.entries.isEmpty)
                if k < endIdx {
                    try check(applied == nil, "\(at): applied during the Match")
                } else {
                    guard let applied else { throw PropertyFailure("Property 11: \(at): not applied after the Match") }
                    let (want, ignored) = SettingsPushGen.oracle(before, push.values)
                    try check(want == SettingsPushGen.of(b.settings), "\(at): settings \(SettingsPushGen.of(b.settings)) want \(want)")
                    try check(ignored == applied.ignored, "\(at): ignored \(applied.ignored.sorted()) want \(ignored.sorted())")
                }
            }
        }
        try check(saves > 10 && discards > 10, "end coverage: saves=\(saves) discards=\(discards)")
    }
}
