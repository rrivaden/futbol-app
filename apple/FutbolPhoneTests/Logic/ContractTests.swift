// Task 9.1, plan D3: the phone's reply dictionaries against the literals of the watch's
// FutbolWatch/Logic/WatchSync.swift, read as text (no shared source between the targets; the same
// pattern as Android SyncContractTest). The settings and live literals join after task 9.28.
import XCTest
@testable import FutbolPhone
final class ContractTests: XCTestCase {
    private func watchSource(_ name: String) throws -> String {
        let url = TestShared.dir().deletingLastPathComponent().appendingPathComponent("apple/FutbolWatch/Logic/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }
    func testReplyPayloadsAreExactlyWhatWatchSyncAccepts() throws {
        let src = try watchSource("WatchSync.swift")
        XCTAssertTrue(src.contains(#"keys == ["ack"]"#))
        XCTAssertTrue(src.contains(#"keys == ["reject", "reason"]"#))
        XCTAssertTrue(src.contains("static let maxReasonLength = \(PhoneContract.maxReasonChars)"))
        XCTAssertTrue(src.contains(#"metadata: ["id": id]"#), "the watch sends only the id as file metadata")
        XCTAssertEqual(PhoneContract.fileId, "id")
        let id = "5e1d0c4a-0000-4000-8000-000000000001"
        XCTAssertEqual(Reply.ack(id).payload, ["ack": id])
        XCTAssertEqual(Reply.reject(id, reason: "too large").payload, ["reject": id, "reason": "too large"])
    }

    /// Task 9.28: the watch's settings and live literals.
    func testSettingsAndLiveKeysAreWhatTheWatchUses() throws {
        let inbox = try watchSource("SettingsInbox.swift")
        XCTAssertTrue(inbox.contains("static let pushKey = \"\(PhoneContract.settingsPush)\""))
        XCTAssertTrue(inbox.contains("static let reportKey = \"\(PhoneContract.settingsReport)\""))
        XCTAssertTrue(inbox.contains("updateApplicationContext([Self.reportKey: bytes])"))
        let live = try watchSource("LiveSender.swift")
        XCTAssertTrue(live.contains("static let liveKey = \"\(PhoneContract.live)\""))
        XCTAssertTrue(live.contains(#"static let open = "open""#))
        XCTAssertTrue(live.contains(#"static let close = "close""#))
        XCTAssertTrue(live.contains("sendMessageData(bytes)"))
        let sync = try watchSource("WatchSync.swift")
        XCTAssertTrue(sync.contains("case applicationContext([String: Data])"), "context values are Data (D8)")
    }
}
