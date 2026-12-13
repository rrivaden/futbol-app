import Foundation
import FutbolCore
@testable import FutbolPhone
/// Collects `PhoneLog` lines for assertions.
final class LogLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
    func logger() -> PhoneLog {
        PhoneLog { [self] level, tag, msg in
            lock.lock()
            lines.append(PhoneLog.line(level, tag, msg))
            lock.unlock()
        }
    }
    func with(_ prefix: String) -> [String] { all.filter { $0.hasPrefix(prefix) } }
}
/// A fresh temporary directory, removed by `remove()`.
final class TempDir {
    let url: URL
    init() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("futbol-phone-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
    func file(_ name: String) -> URL { url.appendingPathComponent(name) }
}
/// In-memory `StoreIo` (Android `MemoryStoreIo`). `failWrites` makes every write throw, as a
/// full disk would; `failOn` only writes whose name ends with it. Every write and every
/// `transferUserInfo` of a `FakePhoneSession` sharing `events` is appended there in order.
final class MemoryStoreIo: StoreIo {
    var files: [String: Data] = [:]
    var failWrites = false
    var failOn: String?
    var events: Events
    var reads = 0
    init(events: Events = Events()) {
        self.events = events
    }
    func read(_ name: String) throws -> Data? {
        reads += 1
        return files[name]
    }
    func writeAtomic(_ name: String, _ bytes: Data) throws {
        if failWrites { throw StoreIoError(what: "write failed") }
        if let f = failOn, name.hasSuffix(f) { throw StoreIoError(what: "disk full") }
        files[name] = bytes
        events.list.append("write \(name)")
    }
    func list() -> [String] { files.keys.sorted() }
    @discardableResult func delete(_ name: String) -> Bool { files.removeValue(forKey: name) != nil }
}
/// The shared order of store writes and sends.
final class Events {
    var list: [String] = []
}
/// A `WCSession` stand-in: readiness flags, the sent `transferUserInfo` payloads, the contexts
/// and messages. `failContext` makes `updateApplicationContext` throw (not activated, no watch
/// app), and then nothing is recorded, as with the system call.
@MainActor
final class FakePhoneSession: PhoneSessionLike {
    struct NotActivated: Error {}
    var isActivated = true
    var isPaired = true
    var isWatchAppInstalled = true
    var isReachable = false
    var activations = 0
    var sent: [[String: String]] = []
    var failContext = false
    var contexts: [[String: Any]] = []
    var receivedApplicationContext: [String: Any] = [:]
    var messages: [[String: String]] = []
    let events: Events
    init(events: Events = Events()) {
        self.events = events
    }
    func activate() { activations += 1 }
    func updateApplicationContext(_ context: [String: Any]) throws {
        if failContext { throw NotActivated() }
        contexts.append(context)
    }
    func sendMessage(_ message: [String: String]) { messages.append(message) }
    /// The `settingsPush` bytes of each sent context (nil for the empty context).
    var pushes: [Data?] { contexts.map { $0[PhoneContract.settingsPush] as? Data } }
    func transferUserInfo(_ userInfo: [String: String]) {
        sent.append(userInfo)
        let kind = userInfo["ack"] != nil ? "ack \(userInfo["ack"]!)" : "reject \(userInfo["reject"] ?? "?")"
        events.list.append("transfer \(kind)")
    }
}
/// Manual scheduler: `run()` fires the due blocks.
@MainActor
final class FakeScheduling: Scheduling {
    var pending: [(ms: Int64, block: @MainActor @Sendable () -> Void)] = []
    func after(_ ms: Int64, _ block: @escaping @MainActor @Sendable () -> Void) { pending.append((ms, block)) }
    func run() {
        let due = pending
        pending = []
        for p in due { p.block() }
    }
}
/// A shared Match_Record fixture's bytes (empty when missing, so the test fails on its assertions).
enum Fixture {
    static func bytes(_ name: String) -> Data {
        (try? TestShared.data("fixtures/match-record/\(name).json")) ?? Data()
    }
}

/// Manual `TimeSource`: `now` monotonic, `epoch` wall clock.
final class FakeTime: TimeSource, @unchecked Sendable {
    var now: Int64 = 0
    var epoch: Int64 = 1_700_000_000_000
    func nowMs() -> Int64 { now }
    func epochMs() -> Int64 { epoch }
}
