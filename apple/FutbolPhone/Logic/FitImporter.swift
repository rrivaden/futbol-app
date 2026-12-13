import Foundation
import FutbolCore
/// FIT_Import (phase 9 plan 9.31, design "Garmin FIT import", Requirements 21.1 to 21.6; port of
/// Android `FitImporter.kt`, task 6.32). Size check, bounded read and decode run in a detached
/// task; mapping, validation and the store write on the main actor. A Match with the same
/// `fitActivityId` is replaced in place (same id, one atomic write). The importer has no Health
/// dependency at all (iOS has no Health write for imports).
@MainActor
final class FitImporter {
    static let defaultLimitBytes = 8 * 1024 * 1024
    static let tag = "FitImport"
    private let store: MatchStore
    private let log: Logger
    private let decoder: any FitDecoding
    private let limitBytes: Int
    init(store: MatchStore, log: Logger, decoder: any FitDecoding, limitBytes: Int = FitImporter.defaultLimitBytes) {
        self.store = store
        self.log = log
        self.decoder = decoder
        self.limitBytes = limitBytes
    }
    func `import`(_ source: any FitSource) async -> ImportResult {
        let decoder = self.decoder
        let limit = limitBytes
        let decoded = await Task.detached { FitImporter.readAndDecode(source, limit, decoder) }.value
        switch decoded {
        case .failed(let reason): return fail(reason)
        case .ok(let activity): return mapAndStore(activity)
        }
    }
    nonisolated static func readAndDecode(_ source: any FitSource, _ limit: Int, _ decoder: any FitDecoding) -> FitDecoded {
        if let declared = source.size(), declared > Int64(limit) { return .failed("too_large") }
        let stream: FitStream
        do {
            stream = try source.open()
        } catch {
            return .failed(String(describing: type(of: error)))
        }
        defer { stream.close() }
        let bytes: Data?
        do {
            bytes = try readBounded(stream, limit)
        } catch {
            return .failed(String(describing: type(of: error)))
        }
        guard let bytes else { return .failed("too_large") }
        return decoder.decode(bytes)
    }
    /// Reads at most `limit` + 1 bytes; nil when the stream is longer than `limit`.
    nonisolated static func readBounded(_ stream: FitStream, _ limit: Int) throws -> Data? {
        var out = Data()
        while true {
            let want = min(8192, limit + 1 - out.count)
            if want <= 0 { break }
            let chunk = try stream.read(max: want)
            if chunk.isEmpty { break }
            out.append(chunk)
        }
        return out.count > limit ? nil : out
    }
    private func mapAndStore(_ activity: FitActivity) -> ImportResult {
        let mapped: MatchRecord
        switch FitImportMapper.map(activity, nil) {
        case .notFutbol: return .notFutbol
        case .failed(let reason): return fail("map:" + reason)
        case .mapped(let r): mapped = r
        }
        guard let fitId = mapped.importRef?.fitActivityId else { return fail("map:import") }
        let existing = store.findByFitActivityId(fitId)
        var record = mapped
        if let existing {
            guard case .mapped(let again) = FitImportMapper.map(activity, existing) else { return fail("map:again") }
            record = again
        }
        let bytes = MatchRecordCodec.encode(record)
        if case .rejected(let rule) = MatchRecordCodec.decode(bytes) { return fail("rule:" + rule) }
        do {
            try store.put(record.id, bytes)
        } catch {
            return fail(String(describing: type(of: error)))
        }
        log.i(Self.tag, "imported \(record.id.prefix(8)) \(bytes.count) B" + (existing != nil ? " (replaced)" : ""))
        return .imported(id: record.id, replaced: existing != nil)
    }
    private func fail(_ reason: String) -> ImportResult {
        log.w(Self.tag, "import failed: \(reason)")
        return .failed(reason)
    }
}
