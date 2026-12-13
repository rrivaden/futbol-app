import Foundation
import XCTest
@testable import FutbolCore

/// Port of android/core/src/test/kotlin/futbol/core/settings/SettingsPushCodecTest.kt:
/// SettingsPushCodec rules and value typing (task 9.20; design "Validation rules").
/// **Validates: Requirements 18.1, 18.6**
final class SettingsPushCodecTests: XCTestCase {
    private typealias Codec = SettingsPushCodec
    private struct Rejected: Error {}

    private func push(_ json: String, _ log: FakeLogger? = nil) -> Codec.Decoded<SettingsPush> {
        Codec.decodePush(Data(json.utf8), log)
    }

    private func report(_ json: String) -> Codec.Decoded<SettingsReport> { Codec.decodeReport(Data(json.utf8)) }

    private func rule<T>(_ d: Codec.Decoded<T>) -> String? {
        if case .rejected(let r) = d { return r }
        return nil
    }

    private func ok<T>(_ d: Codec.Decoded<T>, file: StaticString = #filePath, line: UInt = #line) throws -> T {
        guard case .ok(let m) = d else {
            XCTFail("rejected: \(rule(d) ?? "")", file: file, line: line)
            throw Rejected()
        }
        return m
    }

    private let fullReport =
        #"{"schema":1,"kind":"report","appliedSeq":5,"values":{"halfLen":40,"numPeriods":2,"etLen":15,"knockout":false,"clockDown":true,"position":3,"scoreOn":true,"maxHr":null}}"#

    func testEncodesInDesignKeyOrder() {
        let p = SettingsPush(1_793_000_000_000, ["maxHr": .int(185), "halfLen": .int(40)])
        XCTAssertEqual(
            #"{"schema":1,"kind":"push","seq":1793000000000,"values":{"halfLen":40,"maxHr":185}}"#,
            String(decoding: Codec.encodePush(p), as: UTF8.self)
        )
        let r = SettingsReport(7, [
            "maxHr": nil, "halfLen": .int(40), "numPeriods": .int(2), "etLen": .int(15),
            "knockout": .bool(false), "clockDown": .bool(true), "position": .int(3), "scoreOn": .bool(true),
        ])
        XCTAssertEqual(
            #"{"schema":1,"kind":"report","appliedSeq":7,"values":{"halfLen":40,"numPeriods":2,"etLen":15,"knockout":false,"clockDown":true,"position":3,"scoreOn":true,"maxHr":null}}"#,
            String(decoding: Codec.encodeReport(r), as: UTF8.self)
        )
    }

    func testRoundTrips() throws {
        let p = SettingsPush(42, ["halfLen": .int(40), "knockout": .bool(true), "maxHr": nil])
        XCTAssertEqual(.ok(p), Codec.decodePush(Codec.encodePush(p)))
        let d = try ok(report(fullReport))
        XCTAssertEqual(.ok(d), Codec.decodeReport(Codec.encodeReport(d)))
    }

    func testKeepsRawValueTypes() throws {
        let v = try ok(push(#"{"schema":1,"kind":"push","seq":1,"values":{"halfLen":"30","etLen":40.5,"position":4294967296,"maxHr":1e2,"knockout":true,"scoreOn":null}}"#)).values
        XCTAssertEqual(v["halfLen"], .some(.text("30")))
        XCTAssertEqual(v["etLen"], .some(.double(40.5)))
        XCTAssertEqual(v["position"], .some(.long(4_294_967_296)))
        XCTAssertEqual(v["maxHr"], .some(.double(100.0)))
        XCTAssertEqual(v["knockout"], .some(.bool(true)))
        XCTAssertTrue(v.keys.contains("scoreOn"))
        XCTAssertEqual(v["scoreOn"], .some(nil))
    }

    func testDropsUnknownKeysWithDebugLog() throws {
        let log = FakeLogger()
        let d = try ok(push(#"{"schema":1,"kind":"push","seq":1,"values":{"halfLen":40,"numPeriods":3,"remindOff":true}}"#, log))
        XCTAssertEqual(d.values, ["halfLen": .int(40)])
        XCTAssertEqual(log.lines, ["D/Settings: push key ignored: numPeriods", "D/Settings: push key ignored: remindOff"])
        // numPeriods is a report key.
        XCTAssertEqual(try ok(report(fullReport)).values["numPeriods"], .some(.int(2)))
    }

    func testRulesInOrder() {
        let big = #"{"schema":1,"kind":"push","seq":1,"values":{},"pad":""# + String(repeating: "x", count: 1000) + #""}"#
        XCTAssertEqual("size", rule(push(big)))
        XCTAssertEqual("utf8", rule(Codec.decodePush(Data([0x7B, 0xC3, 0x28, 0x7D]))))
        XCTAssertEqual("json", rule(push(#"{"schema":1"#)))
        XCTAssertEqual("json", rule(push("[1]")))
        XCTAssertEqual("schema", rule(push(#"{"kind":"push","seq":1,"values":{}}"#)))
        XCTAssertEqual("schema", rule(push(#"{"schema":2,"kind":"push","seq":1,"values":{}}"#)))
        XCTAssertEqual("schema", rule(push(#"{"schema":1.0,"kind":"push","seq":1,"values":{}}"#)))
        XCTAssertEqual("kind", rule(push(#"{"schema":1,"kind":"report","seq":1,"values":{}}"#)))
        XCTAssertEqual("kind", rule(report(#"{"schema":1,"kind":"push","appliedSeq":1,"values":{}}"#)))
        XCTAssertEqual("seq", rule(push(#"{"schema":1,"kind":"push","seq":-1,"values":{}}"#)))
        XCTAssertEqual("seq", rule(push(#"{"schema":1,"kind":"push","seq":4102444800001,"values":{}}"#)))
        XCTAssertEqual("seq", rule(push(#"{"schema":1,"kind":"push","seq":"1","values":{}}"#)))
        XCTAssertEqual("seq", rule(push(#"{"schema":1,"kind":"push","appliedSeq":1,"values":{}}"#)))
        XCTAssertEqual("appliedSeq", rule(report(#"{"schema":1,"kind":"report","seq":1,"values":{}}"#)))
        XCTAssertEqual("values", rule(push(#"{"schema":1,"kind":"push","seq":1}"#)))
        XCTAssertEqual("values", rule(push(#"{"schema":1,"kind":"push","seq":1,"values":[]}"#)))
        XCTAssertEqual("values", rule(push(#"{"schema":1,"kind":"push","seq":1,"values":{"halfLen":[40]}}"#)))
        XCTAssertEqual("values", rule(report(fullReport.replacingOccurrences(of: #","maxHr":null"#, with: ""))))
        // Limits are inclusive.
        XCTAssertNil(rule(push(#"{"schema":1,"kind":"push","seq":0,"values":{}}"#)))
        XCTAssertNil(rule(push(#"{"schema":1,"kind":"push","seq":4102444800000,"values":{}}"#)))
        let exact = #"{"schema":1,"kind":"push","seq":1,"values":{},"pad":""}"#
        let padded = exact.replacingOccurrences(
            of: #""pad":"""#, with: #""pad":""# + String(repeating: "x", count: Codec.maxBytes - exact.utf8.count) + "\""
        )
        XCTAssertEqual(Codec.maxBytes, padded.utf8.count)
        XCTAssertNil(rule(push(padded)))
    }
}
