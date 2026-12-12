// Feature: multi-platform-watch-apps, Property 8: Text parity
// Property 8 (design "Correctness Properties" and "Strings"): every id in Strings_Table list (a)
// has the text of the same id in strings.xml, no id of list (b) is defined in Strings, every id
// of list (c) has its table text, and every strings.xml id is in list (a) or (b). The lists are
// hard-coded from design "Strings". strings.xml is read with a small scanner (single-line
// `<string id="...">text</string>` entries and comments; the five XML entities decoded), so
// FoundationXML is not needed.
// **Validates: Requirements 2.1, 2.5, 11.7**
import Foundation
import XCTest
@testable import FutbolCore

final class StringsParityTests: XCTestCase {
    private let listA = [
        "AppName", "StatusOk", "StatusWeak", "HalfFormat", "Sideline", "Resume", "Stop", "AvgLabel",
        "Half1st", "Half2nd", "PeriodFormat", "EtHalf1st", "EtHalf2nd", "DpPlayingTime", "DpMax",
        "DpKm", "DpMi", "DpKmh", "DpMph", "DpKcal", "EndHalfFormat", "Settings", "Lock", "UndoGoal",
        "EndHalfConfirmFormat", "EndMatch", "EndMatchConfirm", "HalfPrompt", "FullPrompt",
        "EtHalfPrompt", "EndOfEtPrompt", "Pause", "ExtraTimePrompt", "PenaltiesPrompt", "ExtraTime",
        "Penalties", "UndoKick", "EndShootout", "EndShootoutConfirm", "NoKicks", "Save", "Discard",
        "DiscardConfirm", "Saved", "NoGoals", "CantStart", "SaveFailed", "DiscardFailed", "NotSaved",
        "NextMatch", "HalfLength", "Position", "ScoreTracking", "CountDown", "EtLength", "Knockout",
        "ClockLeft", "MinFormat", "PosNone", "PosGK", "PosDEF", "PosMID", "PosFWD", "FullTime",
        "SumPlay", "SumElapsed", "SumDist", "SumHr", "SumMaxSpd", "SumCal", "GoalFlash",
        "HalfTimeBanner", "FullTimeBanner", "ExtraTimeTitle", "EtHalfTimeBanner", "EndOfEtBanner",
        "PenaltiesTitle", "HomeWinsFormat", "AwayWinsFormat", "Home", "Away",
    ]
    private let listB = ["PressToStart", "NextPeriodHint", "OptionsHint", "RecordingTip", "RecordingTipText", "PlayLabel", "DpZone"]
    private let listC: [(String, String)] = [
        ("ActStart", "Start"), ("ActOnPitch", "On pitch"), ("ActOptions", "Options"),
        ("MatchRecovered", "Match recovered"), ("RecorderLost", "Recording ended by the watch"),
        ("PermissionsNeeded", "Permissions needed"), ("HealthAccessNeeded", "Health access needed"),
        ("AnotherWorkout", "Another workout is active"), ("UnsyncedFormat", "$1$ not synced"), ("MaxHr", "Max HR"),
        ("MaxHrOff", "Off"), ("NoRoute", "No route"), ("NotInHealthConnect", "Not in Health Connect"), ("Retry", "Retry"),
        ("WatchNotConnected", "Watch not connected"), ("ImportFailed", "Import failed"),
        ("NotFutbolActivity", "Not a Futbol activity"), ("ImportedFromGarmin", "Imported from Garmin"),
    ]

    static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// strings.xml as (id, text) in file order.
    private func garminStrings() throws -> [(String, String)] {
        let file = try SharedPaths.repoDir().appendingPathComponent("garmin/resources/strings/strings.xml")
        let text = try String(contentsOf: file, encoding: .utf8)
        var out: [(String, String)] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("<string ") else {
                XCTAssertFalse(line.contains("<string"), "unsupported strings.xml line: \(line)")
                continue
            }
            guard let idStart = line.range(of: "id=\""), let idEnd = line.range(of: "\"", range: idStart.upperBound..<line.endIndex),
                  let gt = line.range(of: ">", range: idEnd.upperBound..<line.endIndex),
                  let close = line.range(of: "</string>", options: .backwards) else {
                XCTFail("unparsed strings.xml line: \(line)")
                continue
            }
            out.append((String(line[idStart.upperBound..<idEnd.lowerBound]), Self.decodeEntities(String(line[gt.upperBound..<close.lowerBound]))))
        }
        return out
    }

    func testProperty8TextParity() throws {
        let xml = try garminStrings()
        let xmlMap = Dictionary(xml, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(xmlMap.count, xml.count, "duplicate id in strings.xml")
        XCTAssertEqual(xml.count, 88, "strings.xml has 88 ids: 81 of list (a) and 7 of list (b)")
        XCTAssertEqual(listA.count, 81)
        XCTAssertEqual(listB.count, 7)
        XCTAssertEqual(listC.count, 18)
        XCTAssertTrue(Set(listA).isDisjoint(with: listB) && Set(listA).isDisjoint(with: listC.map(\.0)) && Set(listB).isDisjoint(with: listC.map(\.0)))
        // (a): same ids, in design order, with the strings.xml text.
        XCTAssertEqual(Strings.listAOrdered.map(\.0), listA, "Strings list (a) ids in design order")
        for id in listA {
            XCTAssertEqual(Strings.listA[id], xmlMap[id], "list (a) \(id)")
        }
        // (b): defined in strings.xml, absent from Strings.
        for id in listB {
            XCTAssertNotNil(xmlMap[id], "list (b) \(id) not in strings.xml")
            XCTAssertFalse(Strings.ids().contains(id), "list (b) \(id) is in Strings")
        }
        // (c): new-platform ids with their design text, not in strings.xml; "No route" included.
        XCTAssertEqual(Strings.listCOrdered.map(\.0), listC.map(\.0))
        for (id, text) in listC {
            XCTAssertEqual(Strings.listC[id], text, "list (c) \(id)")
            XCTAssertNil(xmlMap[id], "list (c) \(id) is in strings.xml")
        }
        XCTAssertEqual(Strings.text("NoRoute"), "No route")
        // Every strings.xml id is in (a) or (b).
        let known = Set(listA).union(listB)
        for (id, _) in xml { XCTAssertTrue(known.contains(id), "strings.xml id \(id) in neither list (a) nor (b)") }
        XCTAssertEqual(Strings.ids().count, 99)
        print("Property 8: \(listA.count) list (a) ids equal, \(listB.count) list (b) ids absent, \(listC.count) list (c) ids present")
    }

    func testEntitiesAndFormat() {
        XCTAssertEqual(Self.decodeEntities("a &gt; b &amp;&lt;&quot;&apos;"), "a > b &<\"'")
        XCTAssertEqual(Strings.format("HalfFormat", 45, 2), "45 min × 2")
        XCTAssertEqual(Strings.format("UnsyncedFormat", 3), "3 not synced")
        XCTAssertEqual(Strings.format("HomeWinsFormat", "4-3"), "HOME WINS 4-3")
    }
}
