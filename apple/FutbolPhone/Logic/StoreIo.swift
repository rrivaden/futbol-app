import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
/// The file operations `MatchStore` needs over one flat directory (phase 9 plan, D9; Android
/// `StoreIo.kt`). Names are plain file names the store builds from validated ids; no path
/// separators. The real one is `FileStoreIo`; tests use `MemoryStoreIo`.
protocol StoreIo: AnyObject {
    /// The bytes of `name`, or nil when it does not exist.
    func read(_ name: String) throws -> Data?
    /// Replaces `name` with `bytes` atomically: a reader sees the old or the new bytes, never a mix.
    func writeAtomic(_ name: String, _ bytes: Data) throws
    /// All file names in the directory.
    func list() -> [String]
    /// True when `name` existed and is gone.
    @discardableResult func delete(_ name: String) -> Bool
}
struct StoreIoError: Error {
    let what: String
}
/// `StoreIo` over `dir`: write `<name>.tmp` in the same directory, `synchronize()`, then
/// `rename(2)` over the target (atomic on one file system and replaces an existing file, the
/// operation `FileManager.replaceItemAt` performs; `rename` is used because it behaves the same
/// on Linux and Darwin, so the Linux tests check the code the phone runs). The directory is
/// created on the first write; excluding it from backup is done by `Platform/AppServices`.
final class FileStoreIo: StoreIo {
    static let tmpSuffix = ".tmp"
    let dir: URL
    init(dir: URL) {
        self.dir = dir
    }
    func read(_ name: String) throws -> Data? {
        let url = dir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }
    func writeAtomic(_ name: String, _ bytes: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(name + Self.tmpSuffix)
        let target = dir.appendingPathComponent(name)
        do {
            guard fm.createFile(atPath: tmp.path, contents: nil) else { throw StoreIoError(what: "create") }
            let h = try FileHandle(forWritingTo: tmp)
            do {
                try h.write(contentsOf: bytes)
                try h.synchronize()
                try h.close()
            } catch {
                try? h.close()
                throw error
            }
            guard rename(tmp.path, target.path) == 0 else { throw StoreIoError(what: "rename") }
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }
    func list() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    }
    @discardableResult func delete(_ name: String) -> Bool {
        (try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))) != nil
    }
}
