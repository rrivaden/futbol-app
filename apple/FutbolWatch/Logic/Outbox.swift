import Foundation
import FutbolCore

/// Durable state of one Outbox record (the Wear meanings, design "Android identity, signing and
/// sync retry").
enum OutboxState: String, Equatable, Sendable {
    /// Written by recovery or a live recorder loss before the user chooses: never sent, never counted.
    case held
    /// Saved, not yet handed to `transferFile` since the last launch.
    case pending
    /// Handed to `transferFile`, not yet acked; re-sent by every trigger when no transfer is outstanding.
    case sent
    /// The phone refused it: kept, never re-sent, not counted.
    case rejected
}

/// The Watch_App's durable Match_Record copies, in Application Support (Requirement 9.4).
/// Each record is `<id>.json` (the Match_Record bytes, opaque here) plus `<id>.state` (one state
/// word); `<id>` is the lower-case Match id. Every file is written to `.tmp`, synced and renamed
/// over the target; the record is written before its state.
///
/// Reading rules (data is never dropped): a `.json` with no `.state`, or with an unknown state
/// word, counts as `pending` (W once per id); a `.state` with no `.json`, a `.tmp` and a name
/// that is not a UUID are not records, and `cleanUp` removes the first two.
@MainActor
final class Outbox {
    static let dirName = "outbox"
    static let tag = "Outbox"

    let dir: URL
    private let log: Logger
    /// Test seam: runs after a temp file is synced and before it is renamed (crash injection).
    var beforeRename: (URL) -> Void = { _ in }
    private var warned: Set<String> = []

    init(dir: URL, log: Logger) {
        self.dir = dir
        self.log = log
    }

    nonisolated static func isValidId(_ id: String) -> Bool {
        guard id.count == 36, let u = UUID(uuidString: id) else { return false }
        return u.uuidString.lowercased() == id
    }

    /// Writes the record for `id` as `held` or `pending`. A new id, or an existing `held` or
    /// `pending` one, is overwritten; a `held` write never demotes `pending`. An existing `sent`
    /// or `rejected` id is a no-op that returns true. False on a disk error.
    @discardableResult
    func write(_ id: String, _ json: Data, _ state: OutboxState) -> Bool {
        precondition(state == .held || state == .pending, "write takes held or pending")
        guard Self.isValidId(id) else {
            log.e(Self.tag, "invalid id")
            return false
        }
        let current = self.state(id)
        if current == .sent || current == .rejected { return true }
        let target: OutboxState = current == .pending ? .pending : state
        do {
            try FileIO.atomicWrite(json, to: jsonURL(id), beforeRename: beforeRename)
            try FileIO.atomicWrite(Data(target.rawValue.utf8), to: stateURL(id), beforeRename: beforeRename)
            return true
        } catch {
            log.e(Self.tag, "write failed: \(error)")
            return false
        }
    }

    /// Save of a `held` record: `held` → `pending`. True when the record is now `pending` or later.
    @discardableResult
    func promote(_ id: String) -> Bool {
        switch state(id) {
        case .held: return setState(id, .pending)
        case .pending, .sent, .rejected: return true
        case nil: return false
        }
    }

    /// Discard: deletes a `held` record. True when no `held` record for `id` remains.
    @discardableResult
    func deleteHeld(_ id: String) -> Bool {
        switch state(id) {
        case .held: return delete(id)
        case nil: return true
        default:
            log.w(Self.tag, "discard of a saved record ignored")
            return true
        }
    }

    /// After `transferFile`: `pending` → `sent` (`sent` stays). False for `held`, `rejected` or unknown.
    @discardableResult
    func markSent(_ id: String) -> Bool {
        switch state(id) {
        case .pending: return setState(id, .sent)
        case .sent: return true
        default: return false
        }
    }

    /// A reject from the phone: `pending` or `sent` → `rejected`. False for `held` or unknown.
    @discardableResult
    func markRejected(_ id: String) -> Bool {
        switch state(id) {
        case .pending, .sent: return setState(id, .rejected)
        case .rejected: return true
        default: return false
        }
    }

    /// An ack from the phone: the only way a saved record leaves. False for an unknown or `held` id.
    @discardableResult
    func ack(_ id: String) -> Bool {
        switch state(id) {
        case .pending, .sent, .rejected: return delete(id)
        default: return false
        }
    }

    /// State of `id`, or nil when there is no record.
    func state(_ id: String) -> OutboxState? {
        guard Self.isValidId(id), FileManager.default.fileExists(atPath: jsonURL(id).path) else { return nil }
        let word = (try? String(contentsOf: stateURL(id), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let w = word, let s = OutboxState(rawValue: w) { return s }
        if !warned.contains(id) {
            warned.insert(id)
            log.w(Self.tag, "state of a record missing or unreadable, treated as pending")
        }
        return .pending
    }

    func read(_ id: String) -> Data? {
        guard Self.isValidId(id) else { return nil }
        return try? Data(contentsOf: jsonURL(id))
    }

    func fileURL(_ id: String) -> URL { jsonURL(id) }

    /// All record ids with their states, sorted by id.
    func list() -> [(id: String, state: OutboxState)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(5)) }
            .filter { Self.isValidId($0) }
            .sorted()
            .compactMap { id in state(id).map { (id, $0) } }
    }

    /// Records the retry rule sends: `pending` and `sent`.
    func toSend() -> [String] { list().filter { $0.state == .pending || $0.state == .sent }.map(\.id) }

    func held() -> [String] { list().filter { $0.state == .held }.map(\.id) }

    var isEmpty: Bool { list().isEmpty }

    /// "n not synced": `pending` plus `sent`; `held` and `rejected` are excluded.
    func unsyncedCount() -> Int { toSend().count }

    /// Removes leftover `.tmp` files and `.state` files with no record.
    func cleanUp() {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
            let url = dir.appendingPathComponent(name)
            let orphanState = name.hasSuffix(".state")
                && !fm.fileExists(atPath: dir.appendingPathComponent(String(name.dropLast(6)) + ".json").path)
            if name.hasSuffix(".tmp") || orphanState { try? fm.removeItem(at: url) }
        }
    }

    private func jsonURL(_ id: String) -> URL { dir.appendingPathComponent(id + ".json") }
    private func stateURL(_ id: String) -> URL { dir.appendingPathComponent(id + ".state") }

    private func setState(_ id: String, _ s: OutboxState) -> Bool {
        do {
            try FileIO.atomicWrite(Data(s.rawValue.utf8), to: stateURL(id), beforeRename: beforeRename)
            return true
        } catch {
            log.e(Self.tag, "state write failed: \(error)")
            return false
        }
    }

    /// Deletes the record first, so a crash in between leaves an orphan `.state`, not a record.
    private func delete(_ id: String) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: jsonURL(id).path) {
            do { try fm.removeItem(at: jsonURL(id)) } catch {
                log.e(Self.tag, "delete failed: \(error)")
                return false
            }
        }
        try? fm.removeItem(at: stateURL(id))
        return true
    }
}
