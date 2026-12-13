// Task 9.29, plan D6 and D8 (port of Android SettingsSyncTest.kt, task 6.30): Settings_Push on
// the iOS_Companion over updateApplicationContext, the report precedence and the re-send.
import FutbolCore
import XCTest
@testable import FutbolPhone

@MainActor
final class SettingsSyncTests: XCTestCase {
    private let io = MemoryStoreIo()
    private let time = FakeTime()
    private let lines = LogLines()
    private lazy var session = FakePhoneSession()

    private func sync() -> SettingsSync {
        SettingsSync(store: io, session: session, time: time, log: lines.logger())
    }

    private func report(_ appliedSeq: Int64, half: Int32 = 40, et: Int32 = 10, pos: Int32 = 3) -> Data {
        SettingsPushCodec.encodeReport(SettingsReport(appliedSeq, [
            "halfLen": .int(half), "numPeriods": .int(2), "etLen": .int(et), "knockout": .bool(true),
            "clockDown": .bool(false), "position": .int(pos), "scoreOn": .bool(true), "maxHr": .int(190),
        ]))
    }

    private func storedPush() -> SettingsPush? {
        guard let b = io.files[SettingsSync.pushFile], case .ok(let p) = SettingsPushCodec.decodePush(b) else { return nil }
        return p
    }

    private func int(_ s: SettingsSync.State, _ k: String) -> Int? { s.values[k].flatMap { $0?.intValue } }

    func testFirstEditCreatesPushSecondMergesAndBumpsSeq() {
        let s = sync()
        XCTAssertTrue(s.edit("halfLen", .int(30)))
        XCTAssertEqual(storedPush()?.seq, time.epoch)
        XCTAssertEqual(session.pushes.last!!, io.files[SettingsSync.pushFile])
        time.epoch += 5_000
        XCTAssertTrue(s.edit("position", .int(2)))
        let p = storedPush()!
        XCTAssertEqual(p.seq, time.epoch)
        XCTAssertEqual(p.values, ["halfLen": .int(30), "position": .int(2)])
        XCTAssertEqual(session.contexts.count, 2)
        XCTAssertEqual(int(s.state(), "halfLen"), 30)
    }

    func testSeqStrictlyIncreasesWithinOneMillisecond() {
        let s = sync()
        s.edit("halfLen", .int(30))
        s.edit("position", .int(2))
        XCTAssertEqual(storedPush()?.seq, time.epoch + 1)
    }

    func testPushIsSentAsDataUnderSettingsPush() {
        sync().edit("knockout", .bool(true))
        let ctx = session.contexts.last!
        XCTAssertEqual(Array(ctx.keys), ["settingsPush"])
        let bytes = ctx["settingsPush"] as? Data
        XCTAssertNotNil(bytes)
        XCTAssertLessThanOrEqual(bytes!.count, 1024)
        guard case .ok(let p) = SettingsPushCodec.decodePush(bytes!) else { return XCTFail("push rejected") }
        XCTAssertEqual(p.values, ["knockout": .bool(true)])
    }

    func testReportBelowSeqKeepsPushAtOrAboveDeletesAndSendsEmptyContext() {
        let s = sync()
        s.edit("knockout", .bool(true))
        let seq = storedPush()!.seq
        s.onReport(report(seq - 1))
        XCTAssertNotNil(storedPush())
        XCTAssertEqual(session.contexts.count, 1)
        let st = s.onReport(report(seq))
        XCTAssertNil(storedPush())
        XCTAssertNil(st.pending)
        XCTAssertEqual(session.contexts.count, 2)
        XCTAssertTrue(session.contexts.last!.isEmpty, "a covered push is closed with an empty context")
    }

    func testReportReplacesShownValues() {
        let st = sync().onReport(report(0))
        XCTAssertEqual(int(st, "halfLen"), 40)
        XCTAssertEqual(int(st, "position"), 3)
        XCTAssertEqual(int(st, "maxHr"), 190)
        XCTAssertEqual(st.values["clockDown"], .some(.bool(false)))
        XCTAssertFalse(st.notConnected)
    }

    func testNoReportAndNotReachableShowsDefaultsAndNotConnected() {
        session.isReachable = false
        let st = sync().refresh()
        XCTAssertTrue(st.notConnected)
        XCTAssertEqual(st.values, SettingsSync.defaults)
        XCTAssertEqual(st.values.count, SettingsPushCodec.reportKeys.count)
        XCTAssertTrue(st.values.keys.contains("maxHr"), "Off is a nil value, not a missing key")
        XCTAssertEqual(Strings.text("WatchNotConnected"), "Watch not connected")
        XCTAssertTrue(sync().edit("scoreOn", .bool(false)), "edits stay possible")
        session.isReachable = true
        XCTAssertFalse(sync().refresh().notConnected)
    }

    func testHalfLengthEditCapsEt() {
        let s = sync()
        s.onReport(report(0, half: 40, et: 20))
        s.edit("halfLen", .int(10))
        XCTAssertEqual(int(s.state(), "etLen"), 10)
        XCTAssertEqual(storedPush()?.values["etLen"], .some(.int(10)))
        XCTAssertFalse(s.edit("etLen", .int(11)))
        XCTAssertFalse(s.edit("halfLen", .int(61)))
        XCTAssertFalse(s.edit("maxHr", .int(99)))
        XCTAssertTrue(s.edit("maxHr", nil))
        XCTAssertEqual(storedPush()?.values["maxHr"], .some(nil))
    }

    func testInvalidReportIgnoredWithWarning() {
        let st = sync().onReport(Data("{\"schema\":2}".utf8))
        XCTAssertNil(st.report)
        XCTAssertEqual(lines.with("W/SettingsSync: report ignored: schema").count, 1)
        XCTAssertNil(io.files[SettingsSync.reportFile])
    }

    func testPushSurvivesARestartThroughTheFile() {
        sync().edit("halfLen", .int(25))
        let again = sync().state()
        XCTAssertEqual(int(again, "halfLen"), 25)
        XCTAssertNotNil(again.pending)
    }

    func testContextReportWinsOverTheStoredReportWhateverItsAppliedSeq() {
        sync().onReport(report(5, half: 20))
        session.receivedApplicationContext = ["settingsReport": report(0, half: 35)]
        let st = sync().refresh()
        XCTAssertEqual(int(st, "halfLen"), 35)
        XCTAssertEqual(st.report?.appliedSeq, 0)
        XCTAssertEqual(io.files[SettingsSync.reportFile], report(0, half: 35))
    }

    func testNoContextKeyFallsBackToTheStoredReport() {
        sync().onReport(report(5, half: 20))
        session.receivedApplicationContext = [:]
        XCTAssertEqual(int(sync().refresh(), "halfLen"), 20)
    }

    func testDispatchedContextIsTakenAndItsReportApplied() {
        let s = sync()
        XCTAssertTrue(s.handle(.applicationContext(["settingsReport": report(0, half: 33)])))
        XCTAssertEqual(int(s.state(), "halfLen"), 33)
        XCTAssertTrue(s.handle(.applicationContext([:])), "a context without the key changes nothing")
        XCTAssertEqual(int(s.state(), "halfLen"), 33)
        XCTAssertFalse(s.handle(.messageData(Data([1]))))
    }

    func testPushOver1024BytesIsRefused() {
        let s = sync()
        XCTAssertFalse(s.sendPush(Data(count: 1025)))
        XCTAssertEqual(session.contexts.count, 0)
        XCTAssertEqual(lines.with("W/SettingsSync: push refused: size 1025").count, 1)
        XCTAssertTrue(s.sendPush(Data(count: 1024)))
    }

    func testFailedFirstSendThenSuccessOnActivation() {
        let phone = PhoneSync(session: session, store: MatchStore(io: MemoryStoreIo(), log: lines.logger()),
                              scheduler: FakeScheduling(), log: lines.logger())
        let s = sync()
        phone.sessionReady.append { s.resendPending() }
        session.failContext = true
        XCTAssertTrue(s.edit("halfLen", .int(30)), "the edit is kept even when the send fails")
        XCTAssertEqual(session.contexts.count, 0)
        XCTAssertEqual(lines.with("W/SettingsSync: push send failed").count, 1)
        session.failContext = false
        phone.activationCompleted()
        XCTAssertEqual(session.pushes.count, 1)
        XCTAssertEqual(session.pushes[0], io.files[SettingsSync.pushFile])
        phone.watchStateChanged()
        XCTAssertEqual(session.pushes.count, 2, "re-sent on every watch state change while pending")
    }

    func testLaunchWithAStoredPushResendsIt() {
        session.failContext = true
        sync().edit("position", .int(4))
        session.failContext = false
        sync().resendPending()
        XCTAssertEqual(session.pushes.count, 1)
        XCTAssertEqual(session.pushes[0], io.files[SettingsSync.pushFile])
    }

    func testPushIsNotResentAfterACoveredReport() {
        let s = sync()
        s.edit("position", .int(4))
        s.onReport(report(storedPush()!.seq))
        let n = session.contexts.count
        s.resendPending()
        sync().resendPending()
        XCTAssertEqual(session.contexts.count, n)
    }

    func testWatchSideReportFromCoreGivesAllShownKeys() {
        let model = SettingsModel(MemKv())
        let st = sync().onReport(SettingsPushCodec.encodeReport(PendingSettings.report(model, 7)))
        XCTAssertEqual(Set(st.values.keys), Set(SettingsSync.defaults.keys))
        XCTAssertEqual(st.report?.appliedSeq, 7)
    }

    func testObserversRunOnReportAndEdit() {
        let s = sync()
        var n = 0
        s.observe { n += 1 }
        s.onReport(report(0))
        s.edit("knockout", .bool(false))
        s.onReport(Data("x".utf8))
        XCTAssertEqual(n, 2)
    }

    func testLogLinesCarryNoValues() {
        let s = sync()
        s.edit("maxHr", .int(187))
        s.onReport(report(storedPush()!.seq))
        XCTAssertFalse(lines.all.contains { $0.contains("187") || $0.contains("190") })
    }
}

private final class MemKv: KeyValueStore {
    private var m: [String: Stored] = [:]
    func get(_ key: String) -> Stored? { m[key] }
    func set(_ key: String, _ value: Stored) -> Bool {
        m[key] = value
        return true
    }
}
