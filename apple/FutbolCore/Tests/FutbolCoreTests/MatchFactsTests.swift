// Port of the value checks in garmin/test/FitSchemaTest.mc (secU16, stoppageSec, the 255
// sentinel) plus the MatchFacts rules of design "Ports": etLen 0 and pens 255 until played,
// nil only without knockout fields, score nil without score fields. The FIT id, name, type and
// message tables are Garmin only and not ported.
import XCTest
@testable import FutbolCore

final class MatchFactsTests: XCTestCase {
    func testSecU16SaturatesAndClamps() {
        let ins: [Int64] = [0, 999, 1000, 59999, 65_535_999, 65_536_000, 70_000_000, -1500, Int64.max, Int64.min]
        XCTAssertEqual(ins.map(MatchFacts.secU16), [0, 0, 1, 59, 65535, 65535, 65535, 0, 65535, 0])
    }

    func testSentinels() {
        XCTAssertEqual(MatchFacts.penNotPlayed, 255)
        XCTAssertEqual(MatchFacts.etNotPlayed, 0)
        XCTAssertEqual(MatchFacts.uint16Max, 65535)
    }

    private func build(_ score: (home: Int, away: Int)?, _ knockout: Bool, _ et: Int?, _ pens: (home: Int, away: Int)?) -> MatchFacts {
        MatchFacts.of(
            period: 3, stoppageMs: 59_999, lapPlayingMs: 1_234_567, lapSidelineMs: -5, totalPlayingMs: 80_000_000,
            totalSidelineMs: 61_000, halfLen: 45, numPeriods: 2, position: 3, score: score, knockoutFields: knockout,
            etLenPlayed: et, pens: pens
        )
    }

    func testTimeFactsUseSecU16() {
        let f = build(nil, false, nil, nil)
        XCTAssertEqual(f.period, 3)
        XCTAssertEqual(f.stoppageSec, 59)
        XCTAssertEqual(f.lapPlayingSec, 1234)
        XCTAssertEqual(f.lapSidelineSec, 0)
        XCTAssertEqual(f.totalPlayingSec, 65535)
        XCTAssertEqual(f.totalSidelineSec, 61)
        XCTAssertEqual([f.halfLen, f.numPeriods, f.position], [45, 2, 3])
    }

    func testKnockoutOffGivesNilKnockoutFacts() {
        let f = build((2, 1), false, 15, (4, 3))
        XCTAssertNil(f.etLen)
        XCTAssertNil(f.penHome)
        XCTAssertNil(f.penAway)
        XCTAssertEqual(f.home, 2)
        XCTAssertEqual(f.away, 1)
    }

    func testKnockoutOnUsesSentinelsUntilPlayed() {
        let f = build(nil, true, nil, nil)
        XCTAssertEqual(f.etLen, 0)
        XCTAssertEqual(f.penHome, 255)
        XCTAssertEqual(f.penAway, 255)
        XCTAssertNil(f.home)
        XCTAssertNil(f.away)
    }

    func testKnockoutOnCarriesPlayedValues() {
        let f = build((1, 1), true, 15, (0, 0))
        XCTAssertEqual(f.etLen, 15)
        XCTAssertEqual(f.penHome, 0) // a 0-0 Shootout stays distinct from 255
        XCTAssertEqual(f.penAway, 0)
    }
}
