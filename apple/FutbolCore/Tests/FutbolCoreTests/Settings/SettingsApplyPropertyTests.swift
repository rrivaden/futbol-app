// Feature: multi-platform-watch-apps, Property 10: Settings apply
//
// For any store, any push with a random mix of valid and invalid values, and any set of keys
// changed on the watch after the push was received, PendingSettings.apply leaves every invalid key
// and every watch-changed key at its previous value, sets every other key to the pushed value
// (with the ET cap rule applied after Half Length), and the resulting settings pass SettingsModel
// validation and equal the report.
// Port of android/core/src/test/kotlin/futbol/core/settings/SettingsApplyPropertyTest.kt
// (same seeds and iteration count).
// **Validates: Requirements 18.4, 18.6**
import Foundation
import XCTest
@testable import FutbolCore

final class SettingsApplyPropertyTests: XCTestCase {
    private let seedBase = 97_000
    private let iterations = 400

    private func check(_ ok: Bool, _ msg: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure("Property 10: " + msg()) }
    }

    /// A random stored value for `key`: valid, wrong type, out of range or absent.
    private func storeValue(_ rng: Prng, _ key: String) -> Stored? {
        switch rng.intIn(0, 3) {
        case 0: return nil
        case 1: return SettingsPushGen.invalid(rng, key)
        default: return SettingsPushGen.valid(rng, key)
        }
    }

    private func show(_ m: [String: Stored?]) -> String {
        SettingsPushGen.keys.filter { m[$0] != nil }.map { "\($0)=\(String(describing: m[$0]!))" }.joined(separator: ", ")
    }

    func testProperty10ApplyMatchesOracle() throws {
        var ignoredSeen = 0
        var watchSeen = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let store = MemoryStore()
            for k in SettingsPushGen.keys {
                if let s = storeValue(rng, k) { store.data[k] = s }
            }
            let model = SettingsModel(store)
            model.load()
            let prev = SettingsPushGen.of(model)
            let push = SettingsPush(max(SettingsPushGen.seq(rng), 1), SettingsPushGen.values(rng, invalid: true))
            let watch = SettingsPushGen.keys.filter { _ in rng.intIn(0, 3) == 0 }
            let ps = PendingSettings(FakeLogger())
            ps.onPush(push)
            for k in watch { ps.onWatchChange(k) }
            guard let applied = ps.apply(model, .preMatch, journalEmpty: true) else {
                throw PropertyFailure("Property 10: seed=\(seed) step=apply: nothing applied")
            }
            var remaining = push.values
            for k in watch { remaining.removeValue(forKey: k) }
            let (want, wantIgnored) = SettingsPushGen.oracle(prev, remaining)
            let got = SettingsPushGen.of(model)
            let at = "seed=\(seed) step=apply push=[\(show(push.values))] watch=\(watch)"
            try check(want == got, "\(at): want \(want) got \(got)")
            try check(wantIgnored == applied.ignored, "\(at): ignored want \(wantIgnored.sorted()) got \(applied.ignored.sorted())")
            for k in watch where k != "etLen" {
                try check(prev.get(k) == got.get(k), "\(at) watch-changed \(k)")
            }
            if !wantIgnored.isEmpty { ignoredSeen += 1 }
            if watch.contains(where: { push.values[$0] != nil }) { watchSeen += 1 }
            // Validation: in range, ET Length within Half Length, and the store reloads the same.
            try check(
                SettingsModel.validHalfLength(got.get("halfLen")) && SettingsModel.validEtLength(got.get("etLen"), got.halfLen) &&
                    SettingsModel.validPosition(got.get("position")) && SettingsModel.validMaxHr(got.get("maxHr")),
                "\(at): invalid settings \(got)"
            )
            let reloaded = SettingsModel(store)
            reloaded.load()
            try check(got == SettingsPushGen.of(reloaded), "\(at) reload")
            // The report equals the settings.
            try check(push.seq == applied.appliedSeq, "\(at): appliedSeq \(applied.appliedSeq)")
            try check(PendingSettings.report(model, push.seq) == applied.report, "\(at): report")
            for k in SettingsPushGen.keys {
                guard let rv = applied.report.values[k] else { throw PropertyFailure("Property 10: \(at) report lacks \(k)") }
                try check(got.get(k) == rv, "\(at) report \(k)")
            }
            try check(applied.report.values["numPeriods"] == .some(.int(2)), "\(at): report numPeriods")
        }
        try check(
            ignoredSeen > iterations / 4 && watchSeen > iterations / 10,
            "coverage ignored=\(ignoredSeen) watch=\(watchSeen)"
        )
    }
}
