// Task 7.4: strict parsing of the Vector_Runner on inline JSON, the pending rule, the match
// executor's new-Core do values, and the present comparison rules.
import Foundation
import XCTest
@testable import FutbolCore

final class JSONValueTests: XCTestCase {
    func testLiteralsEscapesAndNumbers() throws {
        let v = try JSONValue.parse(#"{"a":[true,false,null,1,1.0,-2e3,"x\u00e9\ud83d\ude00\n"],"a2":{}}"#)
        let a = try XCTUnwrap(v["a"]?.arrayValue)
        XCTAssertEqual(a[0], .bool(true))
        XCTAssertEqual(a[2], .null)
        XCTAssertEqual(a[3].numberValue?.literal, "1")
        XCTAssertEqual(a[4].numberValue?.literal, "1.0", "the literal is kept")
        XCTAssertTrue(a[3].numberValue?.isIntegerLiteral ?? false)
        XCTAssertFalse(a[4].numberValue?.isIntegerLiteral ?? true)
        XCTAssertEqual(a[4].numberValue?.integral, 1)
        XCTAssertEqual(a[5].numberValue?.double, -2000)
        XCTAssertEqual(a[6].stringValue, "xé😀\n")
        XCTAssertEqual(try JSONValue.parse(v.serialized()), v, "writer round trip")
    }

    func testErrorsCarryPointer() {
        XCTAssertThrowsError(try JSONValue.parse(#"{"a":{"b":[1,tru]}}"#)) { e in
            XCTAssertEqual((e as? JSONValue.ParseError)?.pointer, "/a/b/1")
        }
        for bad in ["", "{", "[1,]", "01", "1.", "\"\\x\"", "\"\\ud800\"", "{} x", "nul"] {
            XCTAssertThrowsError(try JSONValue.parse(bad), bad)
        }
        XCTAssertThrowsError(try JSONValue.parse(Data([0x22, 0xFF, 0x22])), "invalid UTF-8")
    }
}

final class VectorLoaderTests: XCTestCase {
    private func load(_ files: [(String, String)]) -> [VectorLoader.Entry] {
        var seen: [String: String] = [:]
        return files.flatMap { VectorLoader.loadFile($0.0, Data($0.1.utf8), &seen) }
    }

    private func run(_ files: [(String, String)], pending: [String: Int] = [:]) -> VectorRunnerTests.Report {
        VectorRunnerTests.run(load(files), pending: pending)
    }

    private let okMatch = #"{"id":"m-1","title":"t","targets":["apple"],"kind":"match","steps":[{"t":0,"do":"button","expect":{"state":"PLAYING"}}]}"#

    func testStrictKeysAndPointers() {
        var rep = run([("a.json", "[" + okMatch.replacingOccurrences(of: #""kind":"match""#, with: #""kind":"match","extra":1"#) + "]")])
        XCTAssertEqual(rep.failures, [#"a.json#0 malformed: /0/extra unknown key "extra" (allowed: final, id, journal, kind, steps, store, targets, title)"#])
        rep = run([("b.json", #"{"id":"p-1","title":"t","targets":["apple"],"kind":"periods","cases":[{"p":1,"n":2,"expct":{}}]}"#)])
        XCTAssertEqual(rep.failures.count, 1)
        XCTAssertTrue(rep.failures[0].hasPrefix("b.json malformed: /cases/0/expct unknown key"), rep.failures[0])
    }

    func testDuplicateIdAcrossFilesAndTimeBackwards() {
        var rep = run([("a.json", okMatch), ("b.json", okMatch)])
        XCTAssertEqual(rep.ran, 1)
        XCTAssertTrue(rep.failures.first?.contains(#"duplicate id "m-1" (first in a.json)"#) ?? false, "\(rep.failures)")
        let back = #"{"id":"m-2","title":"t","targets":["apple"],"kind":"match","steps":[{"t":5,"do":"button"},{"t":4,"do":"tick"}]}"#
        rep = run([("c.json", back)])
        XCTAssertTrue(rep.failures.first?.contains("t goes backwards") ?? false, "\(rep.failures)")
    }

    func testReturnsAndArgumentsOnlyWithTheirDo() {
        let ret = #"{"id":"m-3","title":"t","targets":["apple"],"kind":"match","steps":[{"t":0,"do":"button","expect":{"returns":true}}]}"#
        XCTAssertTrue(run([("a.json", ret)]).failures.first?.contains("returns nothing") ?? false)
        let arg = #"{"id":"m-4","title":"t","targets":["apple"],"kind":"match","steps":[{"t":0,"do":"button","home":true}]}"#
        XCTAssertTrue(run([("a.json", arg)]).failures.first?.contains(#""home" is not allowed with do "button""#) ?? false)
        let jf = #"{"id":"m-5","title":"t","targets":["apple"],"kind":"match","steps":[{"t":0,"do":"journalFails","expect":{"returns":true}}]}"#
        XCTAssertTrue(run([("a.json", jf)]).failures.first?.contains("returns nothing") ?? false)
    }

    func testMismatchReportedAndAllCasesRun() {
        let wrong = okMatch.replacingOccurrences(of: #""PLAYING""#, with: #""PAUSED""#)
        XCTAssertEqual(run([("a.json", wrong)]).failures, [#"a.json / m-1 step 0 state: expected "PAUSED" got "PLAYING""#])
        let tbl = #"{"id":"s-1","title":"t","targets":["apple"],"kind":"scoreLine","cases":[{"home":1,"away":0,"penHome":null,"penAway":null,"expect":"1-1"},{"home":null,"away":null,"penHome":null,"penAway":null,"expect":"x"}]}"#
        let rep = run([("t.json", tbl)])
        XCTAssertEqual(rep.failures.count, 2, "every case mismatch reported: \(rep.failures)")
        XCTAssertTrue(rep.failures[1].contains("case 1"))
    }

    func testGpsQualityMapping() {
        XCTAssertEqual(MatchExecutor.gpsQuality(nil), .none)
        XCTAssertEqual(MatchExecutor.gpsQuality(1), .none)
        XCTAssertEqual(MatchExecutor.gpsQuality(2), .weak)
        XCTAssertEqual(MatchExecutor.gpsQuality(3), .ok)
        XCTAssertEqual(MatchExecutor.gpsQuality(4), .ok)
    }

    func testPendingRule() {
        let wrong = okMatch.replacingOccurrences(of: #""PLAYING""#, with: #""PAUSED""#)
        var rep = run([("a.json", wrong)], pending: ["m-1": 8])
        XCTAssertEqual(rep.failures, [])
        XCTAssertEqual(rep.pending, ["m-1"])
        rep = run([("a.json", okMatch)], pending: ["m-1": 8])
        XCTAssertTrue(rep.failures.first?.contains("passes but is listed as pending") ?? false)
        rep = run([("a.json", okMatch)], pending: ["gone-1": 8])
        XCTAssertTrue(rep.failures.contains("pendingImplementation lists gone-1, which is in no vector file"))
    }

    /// Every kind has an executor since task 9.24 (the phase 9 stub is gone): an empty heatMap case
    /// is reported as malformed, and a vector without the apple target is skipped.
    func testMalformedHeatMapCaseFailsAndSkippedTargets() {
        let heat = #"{"id":"h-1","title":"t","targets":["apple"],"kind":"heatMap","cases":[{}]}"#
        let garmin = #"{"id":"g-1","title":"t","targets":["garmin"],"kind":"match","steps":[{"t":0,"do":"button"}]}"#
        let rep = run([("a.json", heat), ("b.json", garmin)])
        XCTAssertEqual(rep.failures, [#"a.json malformed: /cases/0 missing key "expect""#])
        XCTAssertEqual(rep.skipped, ["g-1"])
    }

    func testNewCoreDoValuesAndJournalKeys() {
        let v = #"{"id":"j-1","title":"t","targets":["apple"],"kind":"match","steps":[{"t":0,"do":"button"},{"t":5000,"metrics":{"hr":120},"do":"goal","home":true},{"t":9000,"do":"restore","expect":{"returns":true,"state":"PLAYING","home":1,"recorder":[],"alerts":{"endOfHalf":0},"journal":["button","goal"]}},{"t":9000,"do":"endRecovered","expect":{"returns":true,"state":"SUMMARY","endReason":"STOPPED","journal":[]}}]}"#
        XCTAssertEqual(run([("a.json", v)]).failures, [])
        let seeded = #"{"id":"j-2","title":"t","targets":["apple"],"kind":"match","journal":[{"t":0,"do":"button","settings":{"halfLen":1},"epochMs":1793000000000},{"t":1000,"do":"goal","args":{"home":false}}],"steps":[{"t":2000,"do":"restore","expect":{"returns":true,"away":0,"state":"PLAYING","journal":["button","goal"]}}]}"#
        let rep = run([("a.json", seeded)])
        XCTAssertEqual(rep.failures, ["a.json / j-2 step 0 away: expected 0 got 1"], "the seeded journal is replayed (score on by default)")
        let badJ = #"{"id":"j-3","title":"t","targets":["apple"],"kind":"match","journal":[{"t":5,"do":"button","settings":{}},{"t":1,"do":"goal"}],"steps":[{"t":2000,"do":"tick"}]}"#
        XCTAssertTrue(run([("a.json", badJ)]).failures.first?.contains("t goes backwards") ?? false)
    }

    func testPresentComparisonRules() {
        func present(_ model: String, _ args: String, _ expect: String, steps: String = #""steps":[{"t":0,"do":"button"}],"#) -> [String] {
            let v = #"{"id":"p-1","title":"t","targets":["apple"],"kind":"present","cases":[{"#
                + steps + #""model":""# + model + #"","# + args + #""expect":"# + expect + "}]}"
            return run([("a.json", v)]).failures
        }
        XCTAssertEqual(present("SidelineModel", "", #"{"title":"Sideline"}"#, steps: #""steps":[{"t":0,"do":"button"},{"t":1,"do":"button"}],"#), [])
        let wrongField = present("SidelineModel", "", #"{"nope":1}"#)
        XCTAssertTrue(wrongField.first?.contains("no such field (has clockText, countDownText") ?? false, "\(wrongField)")
        XCTAssertTrue(present("HealthNotes", "", #"{"text":"x"}"#).first?.contains("HealthNotes is Android only") ?? false)
        let summaryType = present("SummaryModel", #""args":{"page":0},"#, #"{"type":"PeriodPage"}"#, steps: #""steps":[{"t":0,"do":"button"},{"t":1,"do":"button"},{"t":2,"do":"stopTap"}],"#)
        XCTAssertEqual(summaryType, [#"a.json / p-1 case 0 type: expected "PeriodPage" got "TotalsPage""#])
        let nullText = present("DataPageModel", #""args":{"page":0},"#, #"{"periodLabel":null}"#)
        XCTAssertEqual(nullText, [#"a.json / p-1 case 0 periodLabel: expected "null" got ""1H"""#])
        XCTAssertEqual(present("ActionBarModel", "", #"{"isNull":true}"#, steps: #""steps":[{"t":0,"do":"button"},{"t":1,"do":"button"},{"t":2,"do":"stopTap"},{"t":3,"do":"summaryDone"}],"#), [])
    }
}
