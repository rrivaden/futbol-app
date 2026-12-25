// Task 9.29, plan D6 and D8 (port of Android LiveClientTest.kt, task 6.30): the lease, the
// validation, seq order and the lastSeq reset after the 30 s timeout.
import FutbolCore
import XCTest
@testable import FutbolPhone

@MainActor
final class LiveClientTests: XCTestCase {
    private let time = FakeTime()
    private let lines = LogLines()
    private lazy var session: FakePhoneSession = {
        let s = FakePhoneSession()
        s.isReachable = true
        return s
    }()
    private lazy var client = LiveClient(session: session, time: time, log: lines.logger())

    private func status(_ seq: Int64, state: MatchState.Id = .playing, clockMs: Int64 = 600_000, onPitch: Bool = true) -> LiveStatus {
        LiveStatus(seq, state, 1, clockMs, state == .playing, false, 2_700_000, 0, 1, 0, clockMs, onPitch, 1234.0, 150)
    }

    private func advance(_ ms: Int64) {
        time.now += ms
        client.tick()
    }

    private func send(_ s: LiveStatus) {
        XCTAssertTrue(client.handle(.messageData(LiveStatusCodec.encode(s))))
    }

    private var words: [String] { session.messages.map { $0["live"] ?? "?" } }

    func testLeaseOpenAtStartAt10sAnd20sAndCloseOnStop() {
        client.start()
        XCTAssertEqual(session.messages, [["live": "open"]])
        advance(9_999)
        XCTAssertEqual(words.count, 1)
        advance(1)
        advance(10_000)
        XCTAssertEqual(words, ["open", "open", "open"])
        client.stop()
        XCTAssertEqual(words.last, "close")
        advance(30_000)
        XCTAssertEqual(words.count, 4, "no open after close")
    }

    func testNoMessageWhileNotReachable() {
        session.isReachable = false
        client.start()
        advance(10_000)
        client.stop()
        XCTAssertEqual(session.messages, [])
        session.isReachable = true
        client.start()
        XCTAssertEqual(words, ["open"])
    }

    func testSeqNotAboveIgnoredAndRejectedIgnored() {
        client.start()
        send(status(5, clockMs: 100_000))
        send(status(5, clockMs: 200_000))
        send(status(4, clockMs: 300_000))
        XCTAssertEqual(client.view().shownClockMs, 100_000)
        client.onStatus(Data("{\"schema\":1,\"seq\":9}".utf8))
        XCTAssertEqual(client.view().shownClockMs, 100_000)
        XCTAssertTrue(lines.all.contains { $0.hasPrefix("W/LiveClient: status ignored: state") })
        send(status(6, clockMs: 400_000))
        XCTAssertEqual(client.view().shownClockMs, 400_000)
    }

    func testThirtySecondsWithoutStatusIsNotConnectedOnTheMonotonicClock() {
        client.start()
        send(status(1, clockMs: 60_000))
        advance(29_999)
        XCTAssertTrue(client.view().connected)
        XCTAssertEqual(client.view().shownClockMs, 89_999)
        advance(1)
        let v = client.view()
        XCTAssertFalse(v.connected)
        XCTAssertEqual(v.notConnectedText, Strings.text("WatchNotConnected"))
        XCTAssertEqual(v.shownClockMs, 90_000)
    }

    func testSeqResetAfterTimeout() {
        client.start()
        send(status(50, clockMs: 100_000))
        advance(30_000)
        XCTAssertEqual(client.lastSeq, 0)
        send(status(1, clockMs: 5_000))
        XCTAssertEqual(client.view().shownClockMs, 5_000)
        XCTAssertTrue(client.view().connected)
        XCTAssertEqual(lines.with("I/LiveClient: lastSeq reset after timeout: 50").count, 1)
    }

    func testSeqResetAfterTimeoutWithoutATick() {
        client.start()
        send(status(50, clockMs: 100_000))
        time.now += 30_000
        send(status(1, clockMs: 5_000))
        XCTAssertEqual(client.view().shownClockMs, 5_000)
    }

    func testReopenResets() {
        client.start()
        send(status(50))
        client.stop()
        client.start()
        XCTAssertNil(client.view().shownClockMs)
        XCTAssertFalse(client.view().connected)
        send(status(1, clockMs: 7_000))
        XCTAssertEqual(client.view().shownClockMs, 7_000)
    }

    func testStatusWhileClosedIsTakenButDropped() {
        send(status(3))
        XCTAssertNil(client.view().shownClockMs)
        XCTAssertFalse(client.handle(.applicationContext([:])))
    }

    func testOnChangeRunsForEveryShownStatus() {
        var n = 0
        client.onChange = { n += 1 }
        client.start()
        send(status(1))
        send(status(1))
        send(status(2))
        XCTAssertEqual(n, 2)
    }

    func testSidelineAndBreakViews() {
        client.start()
        send(status(1, state: .paused, onPitch: false))
        XCTAssertEqual(client.view().pitchText, Strings.text("Sideline"))
        send(status(2, state: .halftime))
        XCTAssertEqual(client.view().periodLabel, LiveView.present(status(2, state: .halftime), 0).periodLabel)
    }

    func testDispatchedThroughPhoneSync() {
        let phone = PhoneSync(session: session, store: MatchStore(io: MemoryStoreIo(), log: lines.logger()),
                              scheduler: FakeScheduling(), log: lines.logger())
        phone.extensions.append { [client] m in client.handle(m) }
        client.start()
        phone.dispatch(.messageData(LiveStatusCodec.encode(status(4, clockMs: 1_000))))
        XCTAssertEqual(client.view().shownClockMs, 1_000)
        XCTAssertEqual(lines.with("D/PhoneSync: message ignored").count, 0)
    }

    /// Task 9.33: every status is logged at the dispatch, also one the client drops (screen closed,
    /// seq not above), and `stop` logs the closed line; sync-e2e reads both from the phone log.
    func testLiveRxAndClosedLines() {
        let phone = PhoneSync(session: session, store: MatchStore(io: MemoryStoreIo(), log: lines.logger()),
                              scheduler: FakeScheduling(), log: lines.logger())
        phone.extensions.append { [client] m in client.handle(m) }
        client.start()
        phone.dispatch(.messageData(LiveStatusCodec.encode(status(4))))
        phone.dispatch(.messageData(LiveStatusCodec.encode(status(4))))
        client.stop()
        phone.dispatch(.messageData(LiveStatusCodec.encode(status(5))))
        phone.dispatch(.messageData(Data(count: 7)))
        XCTAssertEqual(lines.with("I/PhoneSync: Futbol.Live rx seq=4").count, 2)
        XCTAssertEqual(lines.with("I/PhoneSync: Futbol.Live rx seq=5").count, 1)
        XCTAssertEqual(lines.with("I/PhoneSync: Futbol.Live rx rejected size=7").count, 1)
        XCTAssertEqual(lines.with("I/LiveClient: Futbol.Live closed").count, 1)
        client.stop()
        XCTAssertEqual(lines.with("I/LiveClient: Futbol.Live closed").count, 1, "only when it was open")
    }

    func testLogLinesCarryNoStatusContent() {
        client.start()
        send(status(1, clockMs: 600_000))
        client.onStatus(Data(count: 5000))
        XCTAssertFalse(lines.all.contains { $0.contains("150") || $0.contains("1234") || $0.contains("600000") })
        XCTAssertTrue(lines.all.contains { $0.hasPrefix("W/LiveClient: status ignored: size") })
    }
    /// Cleanup (h): opens and closes log whether they went out, and reachability changes are logged.
    func testOpenCloseAndReachabilityLines() {
        let phone = PhoneSync(session: session, store: MatchStore(io: MemoryStoreIo(), log: lines.logger()),
                              scheduler: FakeScheduling(), log: lines.logger())
        session.isReachable = false
        client.start()
        client.stop()
        XCTAssertEqual(lines.with("I/LiveClient: Futbol.Live open skipped: not reachable").count, 1)
        XCTAssertEqual(lines.with("I/LiveClient: Futbol.Live close skipped: not reachable").count, 1)
        phone.reachabilityChanged()
        session.isReachable = true
        phone.reachabilityChanged()
        client.start()
        client.stop()
        XCTAssertEqual(lines.with("I/LiveClient: Futbol.Live open sent reachable=true").count, 1)
        XCTAssertEqual(lines.with("I/LiveClient: Futbol.Live close sent reachable=true").count, 1)
        XCTAssertEqual(lines.with("I/PhoneSync: Futbol.Live reachable=false").count, 1)
        XCTAssertEqual(lines.with("I/PhoneSync: Futbol.Live reachable=true").count, 1)
    }
}
