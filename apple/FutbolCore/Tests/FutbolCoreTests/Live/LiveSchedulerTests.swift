import Foundation
import XCTest
@testable import FutbolCore

/// Port of android/core/src/test/kotlin/futbol/core/live/LiveSchedulerTest.kt: LiveScheduler
/// lease, cadence and immediate events (task 9.22; design "Live match view").
/// **Validates: Requirements 19.1, 19.2**
final class LiveSchedulerTests: XCTestCase {
    private typealias Snapshot = LiveScheduler.Snapshot
    private let playing = Snapshot(.playing, 0, 0, true, 1, true, 0)

    private func copy(_ s: Snapshot, _ edit: (inout Snapshot) -> Void) -> Snapshot {
        var c = s
        edit(&c)
        return c
    }

    func testNoSendWithoutLeaseOrMatch() {
        let s = LiveScheduler()
        XCTAssertNil(s.poll(playing, 0))
        s.onLease(true, 0)
        XCTAssertNil(s.poll(copy(playing) { $0.state = .preMatch; $0.period = 0; $0.periodOpen = false }, 1000))
        XCTAssertEqual(s.poll(playing, 2000), 1)
    }

    func testCadenceAndLeaseExpiry() {
        let s = LiveScheduler()
        s.onLease(true, 0)
        XCTAssertEqual(s.poll(playing, 0), 1)
        XCTAssertNil(s.poll(playing, 9999))
        XCTAssertEqual(s.poll(playing, 10000), 2)
        XCTAssertNil(s.poll(playing, 19999))
        XCTAssertEqual(s.poll(playing, 20000), 3)
        XCTAssertNil(s.poll(playing, 29999))
        // 30 s after the last open the lease has ended, even with an immediate event.
        XCTAssertNil(s.poll(copy(playing) { $0.home = 1 }, 30000))
        // A new open starts a new lease and sends at once.
        s.onLease(true, 31000)
        XCTAssertEqual(s.poll(playing, 31000), 4)
    }

    func testKeepaliveExtendsAndCloseEnds() {
        let s = LiveScheduler()
        s.onLease(true, 0)
        XCTAssertEqual(s.poll(playing, 0), 1)
        s.onLease(true, 5000)
        XCTAssertNil(s.poll(playing, 5000))
        XCTAssertEqual(s.poll(playing, 34999), 2)
        XCTAssertNil(s.poll(playing, 35000))
        s.onLease(true, 36000)
        s.onLease(false, 37000)
        XCTAssertNil(s.poll(copy(playing) { $0.home = 1 }, 37000))
        s.onLease(true, 38000)
        XCTAssertEqual(s.poll(playing, 38000), 3)
    }

    func testImmediateEvents() {
        let events = [
            copy(playing) { $0.home = 1 }, copy(playing) { $0.away = 1 },
            copy(playing) { $0.state = .paused; $0.onPitch = false },
            copy(playing) { $0.state = .halftime; $0.periodOpen = false }, copy(playing) { $0.period = 2 },
            copy(playing) { $0.state = .shootout; $0.periodOpen = false }, copy(playing) { $0.kicks = 1 },
            copy(playing) { $0.state = .summary; $0.periodOpen = false },
        ]
        for e in events {
            let s = LiveScheduler()
            s.onLease(true, 0)
            XCTAssertEqual(s.poll(playing, 0), 1)
            XCTAssertEqual(s.poll(e, 1000), 2, "event \(e)")
            XCTAssertNil(s.poll(e, 2000), "no change after \(e)")
        }
        // Summary to Save menu is not an event; nothing is sent after Save (PreMatch).
        let s = LiveScheduler()
        s.onLease(true, 0)
        let summary = copy(playing) { $0.state = .summary; $0.periodOpen = false }
        XCTAssertEqual(s.poll(summary, 0), 1)
        XCTAssertNil(s.poll(copy(summary) { $0.state = .saveMenu }, 1000))
        XCTAssertNil(s.poll(copy(summary) { $0.state = .preMatch }, 10000))
    }
}
