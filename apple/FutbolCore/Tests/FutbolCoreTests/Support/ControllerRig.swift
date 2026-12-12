import Foundation
@testable import FutbolCore

/// A MatchController wired to the fakes, as the Garmin test rigs (`ScoreRig`, `P1Rig`, ...) do:
/// FakeTime at `startMs`, loaded settings on an empty store, update and state-change counters.
/// `scoreOn` nil keeps the default setting.
final class ControllerRig {
    let time: FakeTime
    let rec: FakeRecorder
    let met: FakeMetrics
    let gps = FakeGps()
    let alr = FakeAlerts()
    let store = MemoryStore()
    let settings: SettingsModel
    let journal = FakeJournal()
    let logger = FakeLogger()
    let ctl: MatchController
    private(set) var updates = 0
    private(set) var stateChanges = 0

    init(_ scoreOn: Bool? = nil, _ startMs: Int64 = 1000) {
        time = FakeTime(startMs)
        rec = FakeRecorder(time)
        met = FakeMetrics(rec)
        settings = SettingsModel(store)
        settings.load()
        if let scoreOn { settings.setScoreEnabled(.bool(scoreOn)) }
        ctl = MatchController(
            recorder: rec, metrics: met, gps: gps, alerts: alr, time: time, settings: settings,
            journal: journal, logger: logger
        )
        ctl.setOnUpdate { [unowned self] in self.updates += 1 }
        ctl.setOnStateChange { [unowned self] in self.stateChanges += 1 }
    }

    convenience init(scoreOn: Bool?, startMs: Int64 = 1000) { self.init(scoreOn, startMs) }
    convenience init(startMs: Int64) { self.init(nil, startMs) }

    /// Lifecycle calls, fact updates and goal ticks so far, for "nothing happened" checks.
    func mark() -> [Int] { [rec.calls.count, rec.updateFactsCount, alr.goalTickCount] }

    func unchangedSince(_ m: [Int]) -> Bool { mark() == m }

    /// Advances time by `ms` in 1 s ticks (plus a final partial step), ticking after each.
    func run(_ ms: Int64) {
        var left = ms
        while left > 0 {
            let step: Int64 = left >= 1000 ? 1000 : left
            time.advance(step)
            ctl.tick()
            left -= step
        }
    }
}
