// Feature: multi-platform-watch-apps, Property 9: Settings_Push round-trip
//
// For any partial map of valid settings values and any seq, decode(encode(push)) equals the push,
// and the same holds for any full report.
// Port of android/core/src/test/kotlin/futbol/core/settings/SettingsPushRoundTripPropertyTest.kt
// (same seeds and iteration count).
// **Validates: Requirements 18.7**
import Foundation
import XCTest
@testable import FutbolCore

final class SettingsPushRoundTripPropertyTests: XCTestCase {
    private let seedBase = 96_000
    private let iterations = 300

    private func check(_ ok: Bool, _ msg: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure(msg()) }
    }

    func testProperty9PushAndReportRoundTrip() throws {
        var empty = 0
        var full = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            // The first two iterations pin the empty and the full push.
            let v: [String: Stored?]
            switch i {
            case 0: v = [:]
            case 1:
                var all: [String: Stored?] = [:]
                for k in SettingsPushGen.keys { all[k] = .some(SettingsPushGen.valid(rng, k)) }
                v = all
            default: v = SettingsPushGen.values(rng, invalid: false)
            }
            let p = SettingsPush(SettingsPushGen.seq(rng), v)
            if p.values.isEmpty { empty += 1 }
            if p.values.count == SettingsPushGen.keys.count { full += 1 }
            let bytes = SettingsPushCodec.encodePush(p)
            let text = String(decoding: bytes, as: UTF8.self)
            try check(bytes.count <= SettingsPushCodec.maxBytes, "Property 9: seed=\(seed) step=push size \(bytes.count)")
            try check(SettingsPushCodec.decodePush(bytes) == .ok(p), "Property 9: seed=\(seed) step=push \(text)")

            var values: [String: Stored?] = [:]
            for k in SettingsPushCodec.reportKeys {
                values[k] = .some(k == "numPeriods" ? .int(2) : SettingsPushGen.valid(rng, k))
            }
            let r = SettingsReport(SettingsPushGen.seq(rng), values)
            let rb = SettingsPushCodec.encodeReport(r)
            try check(
                SettingsPushCodec.decodeReport(rb) == .ok(r),
                "Property 9: seed=\(seed) step=report \(String(decoding: rb, as: UTF8.self))"
            )
        }
        try check(empty > 0 && full > 0, "Property 9: generator coverage: empty=\(empty) full=\(full)")
    }
}
