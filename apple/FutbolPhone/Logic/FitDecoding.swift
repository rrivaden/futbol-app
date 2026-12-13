import Foundation
import FutbolCore
/// The FIT decoding step of FIT_Import (phase 9 plan 9.31, D13; Android `FitDecoder.kt`). The
/// Garmin FIT Swift SDK adapter (`Platform/FitSdkDecoder.swift`) is the only implementation in the
/// app; it is Mac only, so the Linux harness tests `FitImporter` with a fake.
enum FitDecoded: Equatable, Sendable {
    case ok(FitActivity)
    /// `reason` is a short token for the W log ("integrity", "read", or an error type name).
    case failed(String)
}
protocol FitDecoding: Sendable {
    /// Decodes a whole FIT file. Called off the main actor.
    func decode(_ bytes: Data) -> FitDecoded
}
/// A picked FIT file. `size()` is the declared size or nil when unknown (not an error);
/// `open()` gives a stream read in chunks.
protocol FitSource: Sendable {
    func size() -> Int64?
    func open() throws -> FitStream
}
/// A byte stream; `read(max:)` returns up to `max` bytes, empty at the end.
protocol FitStream {
    func read(max: Int) throws -> Data
    func close()
}
/// A local file URL (the `.fileImporter` result inside its security scope, or a bundled
/// fixture). The size is `URLResourceValues.fileSize`.
struct FileFitSource: FitSource {
    let url: URL
    func size() -> Int64? {
        guard let s = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, s >= 0 else { return nil }
        return Int64(s)
    }
    func open() throws -> FitStream { HandleStream(handle: try FileHandle(forReadingFrom: url)) }
    private final class HandleStream: FitStream {
        let handle: FileHandle
        init(handle: FileHandle) {
            self.handle = handle
        }
        func read(max: Int) throws -> Data { try handle.read(upToCount: max) ?? Data() }
        func close() { try? handle.close() }
    }
}
