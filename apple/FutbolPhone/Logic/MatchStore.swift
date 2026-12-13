import Foundation
import FutbolCore
/// The companion's local Match store (phase 9 plan, D9; Android `MatchStore.kt` without the
/// `.health` states, iOS has no HealthKit access): one flat directory of `<id>.json` files, the
/// Match_Record bytes as received for synced records (`MatchRecordCodec.encode` output for
/// imports, task 9.31).
///
/// Every id passes the canonical lowercase UUID check before a file name is built from it, so no
/// path traversal. Writes are atomic (`StoreIo.writeAtomic`). A leftover `*.tmp` is deleted when
/// the store opens. Files that fail `MatchRecordCodec.decode` (or whose id differs from the file
/// name) are skipped with a W log naming the rule only. Main actor only (Requirement 16.3).
@MainActor
final class MatchStore {
    static let dirName = "matches"
    static let json = ".json"
    static let tag = "MatchStore"
    private let io: StoreIo
    private let log: Logger
    /// Incremented after every change; screens re-read the store when it moves.
    private(set) var changes = 0 {
        didSet { for f in observers { f() } }
    }
    /// Called after every change (the list screen re-reads the store, task 9.2).
    private var observers: [@MainActor () -> Void] = []
    /// id -> fitActivityId of every stored import; valid when `scanned`.
    private var importRefs: [String: String] = [:]
    private var scanned = false
    init(io: StoreIo, log: Logger) {
        self.io = io
        self.log = log
        for name in io.list() where name.hasSuffix(FileStoreIo.tmpSuffix) {
            io.delete(name)
        }
    }
    /// Adds `f`, called on the main actor after every `put` and successful `delete`.
    func observe(_ f: @escaping @MainActor () -> Void) { observers.append(f) }
    /// Canonical lowercase UUID (the watch's `Outbox.isValidId` rule: a `UUID` round trip).
    nonisolated static func isValidId(_ id: String) -> Bool {
        guard id.count == 36, let u = UUID(uuidString: id) else { return false }
        return u.uuidString.lowercased() == id
    }
    func has(_ id: String) -> Bool {
        Self.isValidId(id) && io.list().contains(id + Self.json)
    }
    /// The stored bytes of `id`, or nil when absent, unreadable or the id is not valid.
    func getBytes(_ id: String) -> Data? {
        guard Self.isValidId(id) else { return nil }
        return (try? io.read(id + Self.json)) ?? nil
    }
    /// The decoded record of `id`, or nil when absent, unreadable or rejected by the codec.
    func get(_ id: String) -> MatchRecord? {
        guard let bytes = getBytes(id) else { return nil }
        return decode(id, bytes)
    }
    /// Ids of every stored record that decodes, sorted.
    func listIds() -> [String] { records().map(\.id) }
    /// Every stored record that decodes and whose id matches its file name, sorted by id.
    func records() -> [MatchRecord] {
        var out: [MatchRecord] = []
        var refs: [String: String] = [:]
        for id in jsonIds() {
            guard let bytes = (try? io.read(id + Self.json)) ?? nil, let r = decode(id, bytes) else { continue }
            if let ref = r.importRef { refs[id] = ref.fitActivityId }
            out.append(r)
        }
        importRefs = refs
        scanned = true
        return out
    }
    /// Stores `bytes` as the record of `id`, replacing any earlier one. The store does not
    /// validate the bytes; `MatchIntake` and the importer do before calling it.
    func put(_ id: String, _ bytes: Data) throws {
        guard Self.isValidId(id) else { throw StoreIoError(what: "bad match id") }
        try io.writeAtomic(id + Self.json, bytes)
        scanned = false
        changes += 1
    }
    /// Removes the record of `id` (never anything in Health).
    @discardableResult func delete(_ id: String) -> Bool {
        guard Self.isValidId(id) else { return false }
        let gone = io.delete(id + Self.json)
        importRefs[id] = nil
        if gone { changes += 1 }
        return gone
    }
    /// Id of the stored import of FIT activity `fitId`, or nil.
    func findByFitActivityId(_ fitId: String) -> String? {
        if !scanned { _ = records() }
        return importRefs.filter { $0.value == fitId }.keys.sorted().first
    }
    private func jsonIds() -> [String] {
        io.list().filter { $0.hasSuffix(Self.json) }
            .map { String($0.dropLast(Self.json.count)) }
            .filter { Self.isValidId($0) }
            .sorted()
    }
    private func decode(_ id: String, _ bytes: Data) -> MatchRecord? {
        switch MatchRecordCodec.decode(bytes) {
        case .ok(let r):
            if r.id == id { return r }
            log.w(Self.tag, "skipped \(id.prefix(8)): id mismatch")
            return nil
        case .rejected(let rule):
            log.w(Self.tag, "skipped \(id.prefix(8)): \(rule)")
            return nil
        }
    }
}
