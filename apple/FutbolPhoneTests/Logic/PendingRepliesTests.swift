// Task 9.1, plan D7 and spike S7: replies wait until isActivated && isPaired && isWatchAppInstalled,
// flush on activation and on sessionWatchStateDidChange, and are queued again on WCErrorDomain 7006.
import FutbolCore
import XCTest
@testable import FutbolPhone
@MainActor
final class PendingRepliesTests: XCTestCase {
    private let id = "5e1d0c4a-0000-4000-8000-000000000001"
    private let id2 = "5e1d0c4a-0000-4000-8000-000000000004"
    private let regulation = Fixture.bytes("valid-regulation")
    private let lines = LogLines()
    private let e7006 = TransferError(domain: "WCErrorDomain", code: 7006)
    private lazy var session = FakePhoneSession()
    private lazy var scheduler = FakeScheduling()
    private lazy var store = MatchStore(io: MemoryStoreIo(), log: lines.logger())
    private lazy var sync = PhoneSync(session: session, store: store, scheduler: scheduler, log: lines.logger())
    private func receive(_ id: String? = nil) {
        sync.dispatch(.file(Incoming(id: id ?? self.id, bytes: regulation)))
    }
    func testAckIsHeldUntilPairedAndInstalledThenFlushedOnWatchStateChange() {
        session.isPaired = false
        session.isWatchAppInstalled = false
        receive()
        XCTAssertTrue(store.has(id), "stored even while the reply waits")
        XCTAssertEqual(session.sent, [])
        session.isPaired = true
        sync.watchStateChanged()
        XCTAssertEqual(session.sent, [], "still not installed")
        session.isWatchAppInstalled = true
        sync.watchStateChanged()
        XCTAssertEqual(session.sent, [["ack": id]])
    }
    func testHeldUntilActivatedThenFlushedOnActivationCompletion() {
        session.isActivated = false
        receive()
        XCTAssertEqual(session.sent, [])
        session.isActivated = true
        sync.activationCompleted()
        XCTAssertEqual(session.sent, [["ack": id]])
        sync.activationCompleted()
        XCTAssertEqual(session.sent.count, 1, "a sent reply is not sent again")
    }
    func testOneReplyPerKindAndIdAtATime() {
        session.isPaired = false
        receive()
        receive() // duplicate while the first ack waits
        XCTAssertEqual(sync.replies.waiting, [.ack(id)])
        session.isPaired = true
        sync.watchStateChanged()
        receive() // duplicate while the ack is in flight
        XCTAssertEqual(session.sent, [["ack": id]])
        sync.userInfoTransferFinished(["ack": id], error: nil)
        XCTAssertEqual(sync.replies.outstanding, 0)
        receive() // after it finished, a re-sent record is acked again
        XCTAssertEqual(session.sent, [["ack": id], ["ack": id]])
    }
    func test7006RequeuesAtMostFourAttempts() {
        receive()
        for attempt in 1...4 {
            XCTAssertEqual(session.sent.count, attempt)
            sync.userInfoTransferFinished(["ack": id], error: e7006)
            sync.activationCompleted() // the next flush trigger
        }
        XCTAssertEqual(session.sent.count, 4, "dropped after the 4th failed send")
        XCTAssertEqual(sync.replies.waiting, [])
        XCTAssertEqual(sync.replies.outstanding, 0)
        XCTAssertTrue(lines.with("W/Replies").contains { $0.contains("dropped after 4 attempts") })
        XCTAssertEqual(scheduler.pending.count, 0, "no watch state change, so no timed retry")
    }
    func test7006AfterAWatchStateChangeRetriesAfterTwoSeconds() {
        receive()
        XCTAssertEqual(session.sent.count, 1)
        sync.watchStateChanged() // the state settles while the transfer is in flight
        sync.userInfoTransferFinished(["ack": id], error: e7006)
        XCTAssertEqual(session.sent.count, 1)
        XCTAssertEqual(scheduler.pending.map(\.ms), [2000])
        scheduler.run()
        XCTAssertEqual(session.sent, [["ack": id], ["ack": id]])
    }
    func testOtherErrorsDropTheReply() {
        receive()
        sync.userInfoTransferFinished(["ack": id], error: TransferError(domain: "WCErrorDomain", code: 7007))
        sync.activationCompleted()
        XCTAssertEqual(session.sent.count, 1)
        XCTAssertEqual(sync.replies.waiting, [])
        XCTAssertTrue(lines.with("W/Replies").contains { $0.contains("WCErrorDomain 7007") })
    }
    func testUnknownFinishedTransfersAreIgnored() {
        receive()
        sync.userInfoTransferFinished(["ack": id2], error: e7006)
        sync.userInfoTransferFinished(["other": id], error: e7006)
        XCTAssertEqual(sync.replies.outstanding, 1)
    }
    func testRejectAndAckOfDifferentIdsAreSentInOrder() throws {
        session.isPaired = false
        let bad = Fixture.bytes("invalid-schema")
        sync.dispatch(.file(Incoming(id: id2, bytes: bad)))
        receive()
        session.isPaired = true
        sync.watchStateChanged()
        XCTAssertEqual(session.sent.count, 2)
        XCTAssertEqual(Set(session.sent[0].keys), ["reject", "reason"])
        XCTAssertEqual(session.sent[0]["reject"], id2)
        XCTAssertEqual(session.sent[1], ["ack": id])
    }
}
