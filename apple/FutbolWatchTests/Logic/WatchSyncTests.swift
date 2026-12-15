import FutbolCore
import XCTest
@testable import FutbolWatch

@MainActor
final class FakeWC: WCSessionLike {
    var isActivated = false
    var activations = 0
    var outstanding: Set<String> = []
    var transfers: [(url: URL, metadata: [String: String])] = []
    func activate() { activations += 1 }
    func outstandingTransferIds() -> Set<String> { outstanding }
    func transferFile(_ url: URL, metadata: [String: String]) { transfers.append((url, metadata)) }
}

@MainActor
final class WatchSyncTests: XCTestCase {
    private let id1 = MatchIds.string(MatchIds.fromKickoff(1_793_000_000_000))
    private let id2 = MatchIds.string(MatchIds.fromKickoff(1_793_000_100_000))
    private let id3 = MatchIds.string(MatchIds.fromKickoff(1_793_000_200_000))

    private func rig() -> (WatchSync, FakeWC, Outbox, LogLines, TempDir) {
        let dir = TempDir()
        let lines = LogLines()
        let o = Outbox(dir: dir.url, log: lines.logger())
        let wc = FakeWC()
        return (WatchSync(session: wc, outbox: o, log: lines.logger()), wc, o, lines, dir)
    }

    func testAnEmptyOutboxSendsNothingOnEveryTrigger() {
        let (s, wc, _, _, dir) = rig()
        defer { dir.remove() }
        wc.isActivated = true
        s.start()
        s.trigger("prematch")
        s.activationCompleted()
        XCTAssertEqual(wc.transfers.count, 0)
        XCTAssertEqual(wc.activations, 1)
    }

    func testEachTriggerSendsPendingAndSentRecordsWithNoOutstandingTransfer() {
        let (s, wc, o, _, dir) = rig()
        defer { dir.remove() }
        o.write(id1, Data("{}".utf8), .pending)
        o.write(id2, Data("{}".utf8), .held)
        o.write(id3, Data("{}".utf8), .pending)
        o.markRejected(id3)
        s.start()
        XCTAssertEqual(wc.transfers.count, 0, "not activated yet")
        wc.isActivated = true
        s.activationCompleted()
        XCTAssertEqual(wc.transfers.map(\.metadata), [["id": id1]])
        XCTAssertEqual(wc.transfers[0].url, o.fileURL(id1))
        XCTAssertEqual(o.state(id1), .sent)
        wc.outstanding = [id1]
        s.trigger("prematch")
        XCTAssertEqual(wc.transfers.count, 1, "an outstanding transfer is not repeated")
        wc.outstanding = []
        s.trigger("prematch")
        XCTAssertEqual(wc.transfers.count, 2, "a sent record with no outstanding transfer is sent again")
        s.start()
        XCTAssertEqual(wc.transfers.count, 3, "launch trigger")
    }

    func testAckDeletesAndRejectMarks() {
        let (s, _, o, _, dir) = rig()
        defer { dir.remove() }
        o.write(id1, Data("{}".utf8), .pending)
        o.write(id2, Data("{}".utf8), .pending)
        var changes = 0
        s.onChange = { changes += 1 }
        s.dispatch(.userInfo(SyncUserInfo(strings: ["ack": id1])))
        XCTAssertNil(o.state(id1))
        s.dispatch(.userInfo(SyncUserInfo(strings: ["reject": id2, "reason": "invalid: id"])))
        XCTAssertEqual(o.state(id2), .rejected)
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(o.unsyncedCount(), 0)
    }

    func testInvalidUserInfoIsIgnored() {
        let (s, _, o, lines, dir) = rig()
        defer { dir.remove() }
        o.write(id1, Data("{}".utf8), .pending)
        let cases: [SyncUserInfo] = [
            SyncUserInfo(strings: ["ack": id2]),
            SyncUserInfo(strings: ["ack": id1, "extra": "x"]),
            SyncUserInfo(strings: ["ack": id1], hasOtherValues: true),
            SyncUserInfo(strings: ["reject": id1]),
            SyncUserInfo(strings: ["reject": id1, "reason": String(repeating: "x", count: 201)]),
            SyncUserInfo(strings: ["ack": "not-a-uuid"]),
            SyncUserInfo(strings: [:]),
        ]
        for c in cases { s.dispatch(.userInfo(c)) }
        XCTAssertEqual(o.state(id1), .pending)
        XCTAssertEqual(lines.with("D/WatchSync").count, cases.count)
    }

    func testOtherMessagesGoToTheExtensionsOrAreIgnored() {
        let (s, _, _, lines, dir) = rig()
        defer { dir.remove() }
        s.dispatch(.applicationContext(["settingsPush": Data("{}".utf8)]))
        XCTAssertEqual(lines.with("D/WatchSync").count, 1)
        var got: [WCIncoming] = []
        s.extensions = [{ got.append($0); return true }]
        s.dispatch(.message(Data([1])))
        XCTAssertEqual(got, [.message(Data([1]))])
    }

    func testThePreMatchDisplayAndSaveTriggerSync() async {
        let dir = TempDir()
        defer { dir.remove() }
        let r = RecorderRig()
        defer { r.dir.remove() }
        let wc = FakeWC()
        wc.isActivated = true
        let host = r.hostWithSync(wc)
        host.launch()
        XCTAssertEqual(wc.transfers.count, 0)
        await r.toSaveMenu(host)
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(wc.transfers.count, 1, "back on PreMatch after Save")
        XCTAssertEqual(host.view.preMatch?.unsyncedCount, 1, "sent is still unsynced")
        host.foreground = false
        wc.outstanding = []
        host.foreground = true
        XCTAssertEqual(wc.transfers.count, 2, "PreMatch shown again")
    }
}

extension RecorderRig {
    func hostWithSync(_ wc: FakeWC) -> MatchHost {
        var env = WatchEnvironment(
            time: time, metrics: metrics, recorder: recorder, gps: FakeGps(), alerts: FakeAlerts(),
            store: store, journal: journal, log: lines.logger(), startGate: gate, ticker: ticker
        )
        env.outbox = outbox
        env.sync = WatchSync(session: wc, outbox: outbox, log: lines.logger())
        return MatchHost(env: env)
    }
}
