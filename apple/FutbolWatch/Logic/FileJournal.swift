import Foundation
import FutbolCore

/// `JournalPort` over `journal.jsonl` in Application Support (design "Match_Journal and
/// recovery"). Each `append` writes one `JournalCodec` line plus `\n` in one write and calls
/// `FileHandle.synchronize()`; false on any I/O failure (the Core then turns recovery off for
/// that Match).
///
/// `readAll`: no file gives an empty list. A last line without its `\n` is a torn append (the
/// process died inside the write, so the Core never saw `true`): it is dropped with a W log and
/// the file is cut to the last complete line. Any complete line that does not decode makes the
/// whole journal unreadable: nil (the Core discards it). `clear` deletes the file.
///
/// `onKickoff` runs before the kickoff entry (the one with `epochMs`) is appended; the app uses
/// it to reset the sample log for the new Match.
@MainActor
final class FileJournal: @preconcurrency JournalPort {
    static let fileName = "journal.jsonl"
    static let tag = "FileJournal"

    let url: URL
    private let log: Logger
    private let onKickoff: () -> Void

    init(dir: URL, log: Logger, onKickoff: @escaping () -> Void = {}) {
        url = dir.appendingPathComponent(Self.fileName)
        self.log = log
        self.onKickoff = onKickoff
    }

    func append(_ entry: JournalEntry) -> Bool {
        MainThread.check()
        if entry.epochMs != nil { onKickoff() }
        let data = Data((JournalCodec.encode(entry) + "\n").utf8)
        do {
            try FileIO.append(data, to: url)
            return true
        } catch {
            log.e(Self.tag, "append failed: \(error)")
            return false
        }
    }

    func readAll() -> [JournalEntry]? {
        MainThread.check()
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let bytes: Data
        do {
            bytes = try Data(contentsOf: url)
        } catch {
            log.e(Self.tag, "unreadable: \(error)")
            return nil
        }
        let complete = (bytes.lastIndex(of: UInt8(ascii: "\n")).map { $0 - bytes.startIndex + 1 }) ?? 0
        if complete < bytes.count {
            log.w(Self.tag, "torn last line dropped (\(bytes.count - complete) bytes)")
            FileIO.truncate(url, to: UInt64(complete), log: log, tag: Self.tag)
        }
        if complete == 0 { return [] }
        let text = String(decoding: bytes.prefix(complete), as: UTF8.self)
        var out: [JournalEntry] = []
        var lineNo = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            lineNo += 1
            do {
                out.append(try JournalCodec.decode(String(line)))
            } catch {
                log.e(Self.tag, "line \(lineNo) unreadable: \(error)")
                return nil
            }
        }
        return out
    }

    func clear() {
        MainThread.check()
        FileIO.remove(url, log: log, tag: Self.tag)
    }
}

/// Small file helpers shared by the journal, the sample log and the Outbox.
enum FileIO {
    /// Appends `data` and syncs it to disk; creates the file (and its directory) if needed.
    static func append(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard fm.createFile(atPath: url.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        try h.write(contentsOf: data)
        try h.synchronize()
    }

    /// Writes `data` to `<url>.tmp`, syncs it and renames it over `url`, so a crash leaves the
    /// old or the new file, never a torn one.
    static func atomicWrite(_ data: Data, to url: URL, beforeRename: (URL) -> Void = { _ in }) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = URL(fileURLWithPath: url.path + ".tmp")
        guard fm.createFile(atPath: tmp.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let h = try FileHandle(forWritingTo: tmp)
        do {
            try h.write(contentsOf: data)
            try h.synchronize()
            try h.close()
        } catch {
            try? h.close()
            throw error
        }
        beforeRename(tmp)
        if rename(tmp.path, url.path) != 0 { throw CocoaError(.fileWriteUnknown) }
    }

    static func truncate(_ url: URL, to length: UInt64, log: Logger, tag: String) {
        do {
            let h = try FileHandle(forUpdating: url)
            defer { try? h.close() }
            try h.truncate(atOffset: length)
            try h.synchronize()
        } catch {
            log.w(tag, "truncate failed: \(error)")
        }
    }

    static func remove(_ url: URL, log: Logger, tag: String) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        do {
            try fm.removeItem(at: url)
        } catch {
            log.w(tag, "delete failed: \(error)")
        }
    }
}
