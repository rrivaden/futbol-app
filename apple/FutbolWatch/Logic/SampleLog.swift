import Foundation
import FutbolCore

/// Route points and HR samples of the Match in progress, in `samples.bin` (design
/// "Match_Journal and recovery", Samples). Fixed 36-byte little-endian records:
///
/// | offset | size | route point (kind 1)             | HR sample (kind 2)    |
/// |--------|------|----------------------------------|-----------------------|
/// | 0      | 1    | kind                             | kind                  |
/// | 1      | 3    | zero padding                     | zero padding          |
/// | 4      | 8    | `Int64` epoch ms                 | `Int64` epoch ms      |
/// | 12     | 8    | `Float64` lat                    | `Int32` bpm (4 bytes) |
/// | 20     | 8    | `Float64` lon                    | zero padding          |
/// | 28     | 4    | `Float32` accuracy m, NaN = null | zero padding          |
/// | 32     | 4    | `Float32` speed m/s, NaN = null  | zero padding          |
///
/// New samples are buffered and appended (with `synchronize()`) when the last flush is 60 s old
/// (checked on each add, monotonic `nowMs`) and on `flush`, which `MatchHost` calls at each
/// state change. `route`/`hr` read the file plus the buffer, for the record builder and for
/// recovery. A trailing partial record is ignored and cut before the next write; a record of an
/// unknown kind is skipped (W). `clear` runs at kickoff (through `FileJournal`'s `onKickoff`).
@MainActor
final class SampleLog {
    static let fileName = "samples.bin"
    static let recordSize = 36
    static let kindRoute: UInt8 = 1
    static let kindHr: UInt8 = 2
    static let flushIntervalMs: Int64 = 60_000
    static let tag = "SampleLog"

    let url: URL
    private let log: Logger
    private let nowMs: () -> Int64
    private var buffer: [Data] = []
    private var lastFlushMs: Int64?

    init(dir: URL, log: Logger, nowMs: @escaping () -> Int64) {
        url = dir.appendingPathComponent(Self.fileName)
        self.log = log
        self.nowMs = nowMs
    }

    func addRoute(_ p: RoutePoint) {
        MainThread.check()
        buffer.append(Self.encodeRoute(p))
        maybeFlush()
    }

    func addHr(_ s: HrSample) {
        MainThread.check()
        buffer.append(Self.encodeHr(s))
        maybeFlush()
    }

    /// Appends the buffer to the file; false (buffer kept, W) on an I/O failure.
    @discardableResult
    func flush() -> Bool {
        MainThread.check()
        lastFlushMs = nowMs()
        if buffer.isEmpty { return true }
        var out = Data()
        for r in buffer { out.append(r) }
        do {
            cutPartialTail()
            try FileIO.append(out, to: url)
            buffer.removeAll()
            return true
        } catch {
            log.w(Self.tag, "flush failed: \(error)")
            return false
        }
    }

    func route() -> [RoutePoint] { records().compactMap(Self.decodeRoute) }

    func hr() -> [HrSample] { records().compactMap(Self.decodeHr) }

    func clear() {
        MainThread.check()
        buffer.removeAll()
        lastFlushMs = nowMs()
        FileIO.remove(url, log: log, tag: Self.tag)
    }

    private func maybeFlush() {
        let now = nowMs()
        let last = lastFlushMs ?? now
        if lastFlushMs == nil { lastFlushMs = now }
        if now - last >= Self.flushIntervalMs { flush() }
    }

    private func records() -> [Data] {
        var out: [Data] = []
        if FileManager.default.fileExists(atPath: url.path) {
            let bytes = (try? Data(contentsOf: url)) ?? Data()
            let whole = bytes.count / Self.recordSize
            if bytes.count % Self.recordSize != 0 {
                log.w(Self.tag, "partial last record ignored (\(bytes.count % Self.recordSize) bytes)")
            }
            for i in 0..<whole {
                let start = bytes.startIndex + i * Self.recordSize
                out.append(Data(bytes[start..<(start + Self.recordSize)]))
            }
        }
        out.append(contentsOf: buffer)
        let known = out.filter { $0.first == Self.kindRoute || $0.first == Self.kindHr }
        if known.count < out.count { log.w(Self.tag, "\(out.count - known.count) records of unknown kind skipped") }
        return known
    }

    private func cutPartialTail() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { return }
        let rem = size % UInt64(Self.recordSize)
        if rem == 0 { return }
        log.w(Self.tag, "partial last record cut (\(rem) bytes)")
        FileIO.truncate(url, to: size - rem, log: log, tag: Self.tag)
    }

    // MARK: - Record codec

    static func encodeRoute(_ p: RoutePoint) -> Data {
        var d = Data(count: recordSize)
        d[0] = kindRoute
        put(&d, 4, UInt64(bitPattern: p.epochMs))
        put(&d, 12, p.lat.bitPattern)
        put(&d, 20, p.lon.bitPattern)
        put(&d, 28, Float(p.accuracyM ?? .nan).bitPattern)
        put(&d, 32, Float(p.speedMps ?? .nan).bitPattern)
        return d
    }

    static func encodeHr(_ s: HrSample) -> Data {
        var d = Data(count: recordSize)
        d[0] = kindHr
        put(&d, 4, UInt64(bitPattern: s.epochMs))
        put(&d, 12, UInt32(bitPattern: Int32(clamping: s.bpm)))
        return d
    }

    static func decodeRoute(_ d: Data) -> RoutePoint? {
        guard d.count == recordSize, d[d.startIndex] == kindRoute else { return nil }
        func f(_ off: Int) -> Double? {
            let v = Float(bitPattern: get32(d, off))
            return v.isNaN ? nil : Double(v)
        }
        return RoutePoint(
            epochMs: Int64(bitPattern: get64(d, 4)),
            lat: Double(bitPattern: get64(d, 12)),
            lon: Double(bitPattern: get64(d, 20)),
            accuracyM: f(28),
            speedMps: f(32)
        )
    }

    static func decodeHr(_ d: Data) -> HrSample? {
        guard d.count == recordSize, d[d.startIndex] == kindHr else { return nil }
        return HrSample(epochMs: Int64(bitPattern: get64(d, 4)), bpm: Int(Int32(bitPattern: get32(d, 12))))
    }

    private static func put<T: FixedWidthInteger>(_ d: inout Data, _ off: Int, _ v: T) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { raw in
            for (i, b) in raw.enumerated() { d[off + i] = b }
        }
    }

    private static func get64(_ d: Data, _ off: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(d[d.startIndex + off + i]) << (8 * UInt64(i)) }
        return v
    }

    private static func get32(_ d: Data, _ off: Int) -> UInt32 {
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(d[d.startIndex + off + i]) << (8 * UInt32(i)) }
        return v
    }
}
