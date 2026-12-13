import Foundation
import XCTest
@testable import FutbolCore

/// Port of android/core/src/test/kotlin/futbol/core/live/LiveViewTest.kt: LiveView labels, local
/// clock and "Watch not connected" (task 9.22; design "Live match view").
/// **Validates: Requirements 19.4, 19.5**
final class LiveViewTests: XCTestCase {
    private let s = LiveStatus(3, .playing, 1, 600_000, true, false, 2_700_000, 0, 1, 2, 600_000, true, 1234.5, 150)

    private func copy(_ edit: (inout LiveStatus) -> Void) -> LiveStatus {
        var c = s
        edit(&c)
        return c
    }

    func testLabelsPerState() {
        func label(_ st: MatchState.Id, _ p: Int) -> String {
            LiveView.present(copy { $0.state = st; $0.period = p }, 0).periodLabel
        }
        XCTAssertEqual(label(.playing, 1), "1H")
        XCTAssertEqual(label(.paused, 2), "2H")
        XCTAssertEqual(label(.playing, 3), "ET1")
        XCTAssertEqual(label(.playing, 4), "ET2")
        XCTAssertEqual(label(.halftime, 1), "HALF TIME")
        XCTAssertEqual(label(.halftime, 2), "EXTRA TIME")
        XCTAssertEqual(label(.halftime, 3), "ET HALF TIME")
        XCTAssertEqual(label(.fullTime, 2), "FULL TIME")
        XCTAssertEqual(label(.shootout, 4), "PENALTIES")
        XCTAssertEqual(label(.summary, 2), "Full time")
        XCTAssertEqual(label(.saveMenu, 2), "Full time")
    }

    func testValuesAsSent() {
        let v = LiveView.present(copy { $0.onPitch = false; $0.state = .paused }, 1000)
        XCTAssertTrue(v.connected)
        XCTAssertNil(v.notConnectedText)
        XCTAssertEqual(v.homeScoreText, "1")
        XCTAssertEqual(v.awayScoreText, "2")
        XCTAssertEqual(v.playingTimeText, "10:00")
        XCTAssertEqual(v.pitchText, "Sideline")
        XCTAssertEqual(v.distanceText, "1.23 km")
        XCTAssertEqual(v.hrText, "150")
        let off = LiveView.present(copy { $0.home = nil; $0.away = nil; $0.distanceM = nil; $0.hr = nil }, 0)
        XCTAssertNil(off.homeScoreText)
        XCTAssertNil(off.awayScoreText)
        XCTAssertEqual(off.distanceText, "--")
        XCTAssertEqual(off.hrText, "--")
        XCTAssertEqual(off.pitchText, "On pitch")
    }

    func testClockAdvancesLocallyUntil30s() {
        XCTAssertEqual(LiveView.present(s, 29_999).shownClockMs, Int64(600_000 + 29_999))
        XCTAssertEqual(LiveView.present(s, 29_999).clockText, "10:29")
        let lost = LiveView.present(s, 30_000)
        XCTAssertFalse(lost.connected)
        XCTAssertEqual(lost.notConnectedText, "Watch not connected")
        XCTAssertEqual(lost.shownClockMs, 630_000)
        XCTAssertEqual(LiveView.present(s, 120_000).shownClockMs, 630_000)
        // A stopped clock does not advance.
        XCTAssertEqual(LiveView.present(copy { $0.clockRunning = false }, 20_000).shownClockMs, 600_000)
    }

    func testCountDownAndStoppage() {
        let down = copy { $0.countDown = true }
        XCTAssertEqual(LiveView.present(down, 0).clockText, "35:00")
        XCTAssertNil(LiveView.present(down, 0).stoppageText)
        let late = copy { $0.clockMs = 2_690_000; $0.countDown = true }
        XCTAssertEqual(LiveView.present(late, 15_000).clockText, "45:05")
        XCTAssertEqual(LiveView.present(late, 15_000).stoppageText, "+00:05")
        XCTAssertNil(LiveView.present(late, 5_000).stoppageText)
    }

    func testNoStatus() {
        let v = LiveView.present(nil, 0)
        XCTAssertFalse(v.connected)
        XCTAssertEqual(v.notConnectedText, "Watch not connected")
        XCTAssertNil(v.shownClockMs)
        for t in [v.periodLabel, v.clockText, v.stoppageText, v.homeScoreText, v.awayScoreText, v.playingTimeText,
                  v.pitchText, v.distanceText, v.hrText] {
            XCTAssertEqual(t, "--")
        }
    }
}
