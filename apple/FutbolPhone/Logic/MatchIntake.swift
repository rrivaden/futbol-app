import Foundation
import FutbolCore
/// One received `WCSessionFile` as the intake sees it (no WatchConnectivity types). The adapter
/// builds it with `Incoming.read` inside `didReceive file`, because the system deletes the file
/// when the callback returns (phase 9 plan, D4).
struct Incoming: Equatable, Sendable {
    /// `metadata["id"]` when it is a String; the watch sends exactly `["id": id]`.
    var id: String?
    /// The file bytes, read bounded at `maxRecordBytes + 1`; nil when not read.
    var bytes: Data?
    /// The file is larger than `PhoneContract.maxRecordBytes` (by its attributes or by the read).
    var tooLarge = false
    /// The file could not be read; the watch sends it again.
    var readFailed = false
    /// Reads `url` bounded at `limit + 1` bytes: the size from the file attributes first, so an
    /// oversize file is never read.
    static func read(_ url: URL, id: String?, limit: Int = PhoneContract.maxRecordBytes) -> Incoming {
        let fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber, size.int64Value > Int64(limit) {
            return Incoming(id: id, bytes: nil, tooLarge: true)
        }
        do {
            let h = try FileHandle(forReadingFrom: url)
            defer { try? h.close() }
            let data = try h.read(upToCount: limit + 1) ?? Data()
            if data.count > limit { return Incoming(id: id, bytes: nil, tooLarge: true) }
            return Incoming(id: id, bytes: data)
        } catch {
            return Incoming(id: id, bytes: nil, readFailed: true)
        }
    }
}
/// What `PhoneSync` does for one received file.
enum Outcome: Equatable, Sendable {
    /// Queue `["ack": id]`.
    case ack
    /// Queue `["reject": id, "reason": reason]` (reason at most 200 characters).
    case reject(String)
    /// Send nothing: the id is not valid, so the watch would not accept a reply for it.
    case ignore
    /// Send nothing: the read or the store write failed; the watch re-sends at its next trigger
    /// and the duplicate path acks then.
    case retryLater
}
/// Phase 9 plan D5 over the `MatchStore` (Android `MatchIntake` without the asset, size,
/// `sha256` and `.health` steps: a `WCSessionFile` has none of them). In order: canonical id,
/// duplicate re-ack (no decode, no write), read failure, size limit, Core decode and validation,
/// id equality, no imports, store, and only then ack (D6: the durable fact is written before the
/// ack is queued). Main actor (Requirement 16.3). Logs carry the id's first 8 characters, sizes
/// and rule names only (Requirement 15.4).
@MainActor
final class MatchIntake {
    static let tag = "Intake"
    private let store: MatchStore
    private let log: Logger
    init(store: MatchStore, log: Logger) {
        self.store = store
        self.log = log
    }
    /// A reject reason as the watch accepts it: at most `maxReasonChars` characters
    /// (`WatchSync` checks `reason.count <= 200`).
    nonisolated static func reason(_ text: String) -> String {
        String(text.prefix(PhoneContract.maxReasonChars))
    }
    func handle(_ item: Incoming) -> Outcome {
        guard let id = item.id, MatchStore.isValidId(id) else {
            log.w(Self.tag, "bad id")
            return .ignore
        }
        let short = id.prefix(8)
        if store.has(id) {
            log.i(Self.tag, "duplicate \(short)")
            return .ack
        }
        if item.tooLarge { return reject(short, "too large") }
        guard !item.readFailed, let bytes = item.bytes else {
            log.w(Self.tag, "file read failed \(short)")
            return .retryLater
        }
        if bytes.count > PhoneContract.maxRecordBytes { return reject(short, "too large") }
        let record: MatchRecord
        switch MatchRecordCodec.decode(bytes) {
        case .rejected(let rule): return reject(short, rule)
        case .ok(let r): record = r
        }
        if record.id != id { return reject(short, "id mismatch") }
        if record.app == "garmin" || record.importRef != nil { return reject(short, "import not synced") }
        do {
            try store.put(id, bytes)
        } catch {
            log.e(Self.tag, "store failed \(short): \(type(of: error))")
            return .retryLater
        }
        log.i(Self.tag, "stored \(short) size=\(bytes.count)")
        return .ack
    }
    private func reject(_ short: Substring, _ text: String) -> Outcome {
        let r = Self.reason(text)
        log.w(Self.tag, "reject \(short): \(r)")
        return .reject(r)
    }
}
