import Foundation
import XCTest
@testable import FutbolCore

/// Port of android/core/src/test/kotlin/futbol/core/live/LiveStatusCodecTest.kt: LiveStatusCodec
/// rules and round trip (task 9.22; design "Validation rules" row Live_Status).
/// **Validates: Requirements 19.7, 19.8**
final class LiveStatusCodecTests: XCTestCase {
    private let example = LiveStatus(42, .playing, 2, 1_520_000, true, true, 2_700_000, 0, 1, 0, 2_610_000, true, 5230.0, 152)

    private func text(_ s: LiveStatus) -> String { String(decoding: LiveStatusCodec.encode(s), as: UTF8.self) }

    private func rule(_ json: String) -> String? {
        if case .rejected(let r) = LiveStatusCodec.decode(Data(json.utf8)) { return r }
        return nil
    }

    /// The encoded example with `key` replaced (in place) or added (at the end), or removed for nil.
    private func with(_ key: String, _ value: String?) -> String {
        var base = text(example)
        base.removeFirst()
        base.removeLast()
        var m: [(String, String)] = base.split(separator: ",").map { part in
            let kv = part.split(separator: ":", maxSplits: 1)
            return (kv[0].trimmingCharacters(in: CharacterSet(charactersIn: "\"")), String(kv[1]))
        }
        if let i = m.firstIndex(where: { $0.0 == key }) {
            if let value { m[i].1 = value } else { m.remove(at: i) }
        } else if let value {
            m.append((key, value))
        }
        return "{" + m.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",") + "}"
    }

    func testEncodesDesignExample() {
        XCTAssertEqual(
            #"{"schema":1,"seq":42,"state":"PLAYING","period":2,"clockMs":1520000,"clockRunning":true,"countDown":true,"periodLengthMs":2700000,"stoppageMs":0,"home":1,"away":0,"playingMs":2610000,"onPitch":true,"distanceM":5230.0,"hr":152}"#,
            text(example)
        )
        var off = example
        off.home = nil
        off.away = nil
        off.distanceM = nil
        off.hr = nil
        XCTAssertEqual(
            #"{"schema":1,"seq":42,"state":"PLAYING","period":2,"clockMs":1520000,"clockRunning":true,"countDown":true,"periodLengthMs":2700000,"stoppageMs":0,"playingMs":2610000,"onPitch":true,"distanceM":null,"hr":null}"#,
            text(off)
        )
        XCTAssertEqual(LiveStatusCodec.decode(LiveStatusCodec.encode(example)), .ok(example))
        XCTAssertEqual(LiveStatusCodec.decode(LiveStatusCodec.encode(off)), .ok(off))
    }

    func testScoreNullCountsAsAbsentAndUnknownKeysIgnored() {
        var noScore = example
        noScore.home = nil
        noScore.away = nil
        let json = with("home", "null").replacingOccurrences(of: "\"away\":0", with: "\"away\":null")
        XCTAssertEqual(LiveStatusCodec.decode(Data(json.utf8)), .ok(noScore))
        XCTAssertEqual(LiveStatusCodec.decode(Data(with("extra", "[1]").utf8)), .ok(example))
    }

    func testEachRule() {
        XCTAssertEqual(rule(with("pad", "\"" + String(repeating: "x", count: 4096) + "\"")), "size")
        if case .rejected(let r) = LiveStatusCodec.decode(Data([0x7B, 0xFF, 0x7D])) {
            XCTAssertEqual(r, "utf8")
        } else {
            XCTFail("invalid UTF-8 accepted")
        }
        XCTAssertEqual(rule("{"), "json")
        XCTAssertEqual(rule("42"), "json")
        let cases: [(String, String?)] = [
            ("schema", nil), ("schema", "2"),
            ("seq", "-1"), ("seq", "1.0"), ("seq", nil),
            ("state", "\"PLAYIN\""), ("state", "3"),
            ("period", "0"), ("period", "5"),
            ("clockMs", "-1"), ("clockMs", "21600001"),
            ("clockRunning", "\"true\""), ("countDown", nil),
            ("periodLengthMs", "59999"), ("periodLengthMs", "3600001"),
            ("stoppageMs", "1520001"), ("stoppageMs", "-1"),
            ("playingMs", "21600001"), ("onPitch", "1"),
            ("distanceM", "-0.5"), ("distanceM", "50000.1"), ("distanceM", nil), ("distanceM", "\"1\""),
            ("hr", "19"), ("hr", "251"), ("hr", "150.5"), ("hr", nil),
        ]
        for (k, v) in cases { XCTAssertEqual(rule(with(k, v)), k, "\(k) = \(v ?? "absent")") }
        XCTAssertEqual(rule(with("home", nil)), "score")
        XCTAssertEqual(rule(with("away", "256")), "score")
        XCTAssertEqual(rule(with("home", "-1")), "score")
        // Limits are inclusive.
        var edge = example
        edge.clockMs = 21_600_000
        edge.stoppageMs = 21_600_000
        edge.periodLengthMs = 60000
        edge.playingMs = 21_600_000
        edge.home = 255
        edge.away = 0
        edge.distanceM = 50000.0
        edge.hr = 20
        edge.period = 4
        edge.seq = 0
        XCTAssertEqual(LiveStatusCodec.decode(LiveStatusCodec.encode(edge)), .ok(edge))
    }
}
