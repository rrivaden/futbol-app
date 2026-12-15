// Task 9.28: LiveSender in MatchHost over a fake WCSession wrapper (the Android 6.29 LiveSender
// cases: lease, cadence, immediate send, expiry, close, drop on error, not reachable, idle lease).
import FutbolCore
import XCTest
@testable import FutbolWatch

@MainActor
final class FakeLiveSession: LiveSessionLike {
    var isReachable = true
    var failSends = false
    var sent: [Data] = []
    private var errors: [@MainActor @Sendable (String) -> Void] = []
    func sendMessageData(_ data: Data, onError: @escaping @MainActor @Sendable (String) -> Void) {
        sent.append(data)
        if failSends { errors.append(onError) }
    }
    /// WatchConnectivity calls the error handlers later.
    func deliverErrors() {
        let e = errors
        errors = []
        for f in e { f("WCErrorDomain 7007") }
    }
    var seqs: [Int64] {
        sent.compactMap { d in
            if case .ok(let s) = LiveStatusCodec.decode(d) { return s.seq }
            return nil
        }
    }
}

@MainActor
final class LiveSenderTests: XCTestCase {
    private let open: WCIncoming = .messageDict(["live": "open"])
    private let close: WCIncoming = .messageDict(["live": "close"])

    private func rig() -> (HostRig, FakeLiveSession, MatchHost, LiveSender) {
        let rig = HostRig()
        let session = FakeLiveSession()
        var env = rig.environment()
        env.liveSession = session
        let host = MatchHost(env: env)
        return (rig, session, host, host.liveSender!)
    }

    private func startMatch(_ host: MatchHost) async {
        host.pressStart()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .playing)
    }

    private func tick(_ rig: HostRig, _ ms: Int64) {
        rig.time.advance(ms)
        rig.ticker.fire()
    }

    func testALeaseDuringAMatchSendsAStatusAtOnceThenEveryTenSeconds() async {
        let (rig, s, host, live) = rig()
        await startMatch(host)
        XCTAssertTrue(live.handle(open))
        XCTAssertEqual(s.seqs, [1])
        if case .ok(let st) = LiveStatusCodec.decode(s.sent[0]) {
            XCTAssertEqual(st.state, .playing)
        } else { XCTFail("status not valid") }
        tick(rig, 5_000)
        XCTAssertEqual(s.seqs, [1], "before the 10 s cadence")
        tick(rig, 5_000)
        XCTAssertEqual(s.seqs, [1, 2])
    }

    func testAGoalIsSentImmediately() async {
        let (_, s, host, live) = rig()
        await startMatch(host)
        _ = live.handle(open)
        host.controller.onGoal(true)
        XCTAssertEqual(s.seqs, [1, 2], "the score change is sent without waiting for the cadence")
    }

    func testTheLeaseExpiresAfterThirtySecondsWithoutRenewal() async {
        let (rig, s, host, live) = rig()
        await startMatch(host)
        _ = live.handle(open)
        for _ in 0..<3 { tick(rig, 10_000) }
        let count = s.sent.count
        XCTAssertFalse(live.leaseValid())
        tick(rig, 10_000)
        XCTAssertEqual(s.sent.count, count, "no status after the lease expired")
        _ = live.handle(open)
        XCTAssertEqual(s.sent.count, count + 1, "a renewed lease sends at once")
    }

    func testCloseStopsTheStream() async {
        let (rig, s, host, live) = rig()
        await startMatch(host)
        _ = live.handle(open)
        _ = live.handle(close)
        tick(rig, 10_000)
        host.controller.onGoal(true)
        XCTAssertEqual(s.seqs, [1])
    }

    func testNothingIsSentWhileThePhoneIsNotReachable() async {
        let (rig, s, host, live) = rig()
        await startMatch(host)
        s.isReachable = false
        _ = live.handle(open)
        tick(rig, 10_000)
        XCTAssertEqual(s.sent.count, 0)
        XCTAssertEqual(live.dropped, 2)
        s.isReachable = true
        tick(rig, 10_000)
        XCTAssertEqual(s.seqs, [3], "no queue: the dropped statuses are not sent later")
    }

    func testAFailedSendIsDroppedAndNotRetried() async {
        let (rig, s, host, live) = rig()
        await startMatch(host)
        s.failSends = true
        _ = live.handle(open)
        s.deliverErrors()
        XCTAssertEqual(live.dropped, 1)
        XCTAssertEqual(rig.lines.with("D/LiveSender: live status 1 dropped").count, 1)
        s.failSends = false
        tick(rig, 1_000)
        XCTAssertEqual(s.seqs, [1], "no retry before the next due status")
        tick(rig, 9_000)
        XCTAssertEqual(s.seqs, [1, 2])
    }

    func testALeaseWithNoMatchIsKeptUntilKickoff() async {
        let (_, s, host, live) = rig()
        _ = live.handle(open)
        XCTAssertEqual(s.sent.count, 0, "PreMatch: nothing to show")
        XCTAssertTrue(live.leaseValid())
        await startMatch(host)
        XCTAssertEqual(s.seqs, [1])
    }

    func testOtherMessagesAreNotTakenAndBadLeasesAreLogged() {
        let (rig, s, _, live) = rig()
        XCTAssertFalse(live.handle(.message(Data([1]))))
        XCTAssertFalse(live.handle(.messageDict(["other": "open"])))
        XCTAssertFalse(live.handle(.applicationContext([:])))
        XCTAssertTrue(live.handle(.messageDict(["live": "maybe"])))
        XCTAssertTrue(live.handle(.messageDict(["live": "open", "x": "y"])))
        XCTAssertEqual(rig.lines.with("W/LiveSender").count, 2)
        XCTAssertFalse(live.leaseValid())
        XCTAssertEqual(s.sent.count, 0)
    }

    func testTheWatchSyncDelegateDispatchesTheLeaseToTheSender() async {
        let rig = HostRig()
        let dir = TempDir()
        defer { dir.remove() }
        let session = FakeLiveSession()
        let sync = WatchSync(session: FakeWC(), outbox: Outbox(dir: dir.url, log: rig.lines.logger()), log: rig.lines.logger())
        var env = rig.environment()
        env.sync = sync
        env.liveSession = session
        let host = MatchHost(env: env)
        await startMatch(host)
        sync.dispatch(open)
        XCTAssertEqual(session.seqs, [1])
        XCTAssertEqual(rig.lines.with("D/WatchSync: message ignored").count, 0)
    }
}
