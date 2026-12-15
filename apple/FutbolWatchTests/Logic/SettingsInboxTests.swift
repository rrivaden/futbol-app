// Task 9.28: SettingsInbox over a fake WCSession wrapper (the Android 6.29 SettingsInbox cases).
import FutbolCore
import XCTest
@testable import FutbolWatch

@MainActor
final class FakeSettingsSession: SettingsSessionLike {
    struct NotActivated: Error {}
    var fail = false
    var contexts: [[String: Data]] = []
    func updateApplicationContext(_ ctx: [String: Data]) throws {
        if fail { throw NotActivated() }
        contexts.append(ctx)
    }
    /// The decoded reports, in order.
    var reports: [SettingsReport] {
        contexts.compactMap { ctx in
            guard ctx.keys.sorted() == ["settingsReport"], let d = ctx["settingsReport"],
                  case .ok(let r) = SettingsPushCodec.decodeReport(d) else { return nil }
            return r
        }
    }
}

@MainActor
final class SettingsInboxTests: XCTestCase {
    private func push(_ seq: Int64, _ values: [String: Stored?]) -> Data {
        SettingsPushCodec.encodePush(SettingsPush(seq, values))
    }

    @MainActor private struct Rig {
        let rig = HostRig()
        let session = FakeSettingsSession()
        let dir = TempDir()
        var url: URL { dir.file(SettingsPendingStore.fileName) }
        func host() -> MatchHost {
            var env = rig.environment()
            env.settingsSession = session
            env.settingsPendingURL = url
            return MatchHost(env: env)
        }
    }

    private func startMatch(_ host: MatchHost) async {
        host.pressStart()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .playing)
    }

    private func toSaveMenu(_ host: MatchHost) {
        host.controller.onButton()
        host.controller.onStopTapped()
        host.controller.onButton()
        XCTAssertEqual(host.controller.getState(), .saveMenu)
    }

    func testAPushWhileIdleAppliesPersistsAndReports() throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        let inbox = try XCTUnwrap(host.settingsInbox)
        XCTAssertTrue(inbox.handle(.applicationContext(["settingsPush": push(7, ["halfLen": .int(30), "knockout": .bool(true)])])))
        XCTAssertEqual(host.settings.halfLength(), 30)
        XCTAssertTrue(host.settings.knockout())
        XCTAssertNil(inbox.pending())
        XCTAssertEqual(inbox.appliedSeq(), 7)
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 7)
        XCTAssertEqual(r.session.reports.last?.values["halfLen"], .int(30))
        XCTAssertEqual(r.session.reports.last?.values.count, SettingsPushCodec.reportKeys.count)
        XCTAssertEqual(SettingsPendingStore(url: r.url, log: r.rig.lines.logger()).read(), .init(push: nil, appliedSeq: 7))
        XCTAssertEqual(host.view.preMatch != nil, true)
    }

    func testAPushDuringAMatchStaysPendingUntilDiscard() async throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        let inbox = try XCTUnwrap(host.settingsInbox)
        await startMatch(host)
        let before = r.session.contexts.count
        _ = inbox.handle(.applicationContext(["settingsPush": push(3, ["halfLen": .int(20)])]))
        XCTAssertEqual(inbox.pending()?.seq, 3)
        XCTAssertNotEqual(host.settings.halfLength(), 20)
        XCTAssertEqual(r.session.reports.count, before + 1, "kept pending: the current values are reported")
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 0)
        XCTAssertEqual(SettingsPendingStore(url: r.url, log: r.rig.lines.logger()).read().push?.seq, 3)
        toSaveMenu(host)
        XCTAssertNotNil(inbox.pending(), "Summary and the Save menu are still a Match")
        XCTAssertTrue(host.controller.onDiscardConfirmed())
        XCTAssertEqual(host.settings.halfLength(), 20)
        XCTAssertNil(inbox.pending())
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 3)
    }

    func testAPushDuringAMatchAppliesWhenSaveReturnsToPreMatch() async throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        let inbox = try XCTUnwrap(host.settingsInbox)
        await startMatch(host)
        inbox.onPush(push(4, ["position": .int(2)]))
        toSaveMenu(host)
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.controller.getState(), .preMatch)
        XCTAssertEqual(host.settings.position(), 2)
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 4)
    }

    func testAWatchChangeDropsThatKeyFromThePendingPushAndReports() async throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        let inbox = try XCTUnwrap(host.settingsInbox)
        await startMatch(host)
        inbox.onPush(push(5, ["halfLen": .int(25), "position": .int(1)]))
        let before = r.session.contexts.count
        inbox.onWatchChange(SettingsModel.keyPosition)
        XCTAssertEqual(inbox.pending()?.values.keys.sorted(), ["halfLen"])
        XCTAssertEqual(r.session.contexts.count, before + 1)
        XCTAssertEqual(SettingsPendingStore(url: r.url, log: r.rig.lines.logger()).read().push?.values.keys.sorted(), ["halfLen"])
    }

    func testAWatchSettingChoiceReportsTheNewValue() throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        host.settingChosen(.halfLength, 35)
        XCTAssertEqual(r.session.reports.last?.values["halfLen"], .int(35))
        host.menuItem(MenuModel.settings(host.controller, host.settings).items.first { $0.id == .knockout }!)
        XCTAssertEqual(r.session.reports.last?.values["knockout"], .bool(host.settings.knockout()))
    }

    func testAStalePushIsIgnoredAndTheCurrentValuesAreReported() throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        let inbox = try XCTUnwrap(host.settingsInbox)
        XCTAssertEqual(inbox.onPush(push(9, ["halfLen": .int(30)])), .applied)
        _ = inbox.handle(.applicationContext(["settingsPush": push(9, ["halfLen": .int(10)])]))
        XCTAssertEqual(host.settings.halfLength(), 30)
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 9)
        XCTAssertEqual(inbox.onPush(push(8, ["halfLen": .int(10)])), .stale)
        XCTAssertEqual(r.rig.lines.with("D/SettingsInbox: push ignored: stale").count, 2)
    }

    func testARejectedPushChangesNothingAndIsNotReported() throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        let inbox = try XCTUnwrap(host.settingsInbox)
        let before = r.session.contexts.count
        XCTAssertTrue(inbox.handle(.applicationContext(["settingsPush": Data("not json".utf8)])))
        XCTAssertEqual(r.session.contexts.count, before)
        XCTAssertEqual(r.rig.lines.with("W/SettingsInbox: push rejected").count, 1)
        XCTAssertFalse(inbox.handle(.message(Data([1]))), "message data is not the inbox's")
    }

    func testAPendingPushSurvivesARestartAndAppliesAtLaunch() async throws {
        let r = Rig()
        defer { r.dir.remove() }
        let host = r.host()
        await startMatch(host)
        host.settingsInbox?.onPush(push(6, ["halfLen": .int(15)]))
        // A new process: a fresh journal (the Match ended elsewhere) and the same pending file.
        let r2 = HostRig()
        var env = r2.environment()
        env.settingsSession = r.session
        env.settingsPendingURL = r.url
        let host2 = MatchHost(env: env)
        XCTAssertEqual(host2.settingsInbox?.pending()?.seq, 6)
        host2.launch()
        XCTAssertEqual(host2.settings.halfLength(), 15)
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 6)
    }

    func testLaunchWithNothingPendingReportsAndAFailedReportIsLogged() throws {
        let r = Rig()
        defer { r.dir.remove() }
        r.session.fail = true
        let host = r.host()
        host.launch()
        XCTAssertEqual(r.rig.lines.with("W/SettingsInbox").filter { $0.contains("report not sent") }.count, 1)
        r.session.fail = false
        _ = host.settingsInbox?.handle(.applicationContext([:]))
        XCTAssertEqual(r.session.reports.count, 1, "the activation context repeats the report")
    }

    func testTheWatchSyncDelegateDispatchesTheContextToTheInbox() throws {
        let r = Rig()
        defer { r.dir.remove() }
        let lines = LogLines()
        let sync = WatchSync(session: FakeWC(), outbox: Outbox(dir: r.dir.file("outbox"), log: lines.logger()), log: lines.logger())
        var env = r.rig.environment()
        env.sync = sync
        env.settingsSession = r.session
        env.settingsPendingURL = r.url
        let host = MatchHost(env: env)
        sync.dispatch(.applicationContext(["settingsPush": push(2, ["scoreOn": .bool(false)])]))
        XCTAssertFalse(host.settings.scoreEnabled())
        XCTAssertEqual(r.session.reports.last?.appliedSeq, 2)
        XCTAssertEqual(lines.with("D/WatchSync").count, 0)
    }

    func testAnUnreadablePendingFileReadsAsNothingPending() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let url = dir.file(SettingsPendingStore.fileName)
        try Data("{oops".utf8).write(to: url)
        let lines = LogLines()
        XCTAssertEqual(SettingsPendingStore(url: url, log: lines.logger()).read(), .init(push: nil, appliedSeq: 0))
        XCTAssertEqual(lines.with("W/SettingsInbox").count, 1)
    }
}
