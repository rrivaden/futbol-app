import Foundation

/// Where the shared vectors and fixtures are. `FUTBOL_SHARED_DIR` wins when set (scripts/apple.sh
/// sets it: `/src/shared` in Docker, `$PROJECT_ROOT/shared` on the Mac). Otherwise the directory
/// is found from `#filePath` by walking up to a directory holding `shared/vectors/README.md`.
enum SharedPaths {
    struct NotFound: Error, CustomStringConvertible {
        var description: String
    }

    static func defaultSharedDir(filePath: String = #filePath) throws -> URL {
        var dir = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        let fm = FileManager.default
        while true {
            let readme = dir.appendingPathComponent("shared/vectors/README.md")
            if fm.fileExists(atPath: readme.path) { return dir.appendingPathComponent("shared") }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path || dir.path == "/" {
                throw NotFound(description: "shared/ not found above \(filePath)")
            }
            dir = parent
        }
    }

    static func sharedDir() throws -> URL {
        if let env = ProcessInfo.processInfo.environment["FUTBOL_SHARED_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        return try defaultSharedDir()
    }

    /// The repository root, the parent of `shared`.
    static func repoDir() throws -> URL { try sharedDir().deletingLastPathComponent() }

    static func vectorsDir() throws -> URL { try sharedDir().appendingPathComponent("vectors") }
}
