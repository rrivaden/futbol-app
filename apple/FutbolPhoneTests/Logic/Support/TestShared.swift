// Copy of the watch tests' TestShared (phase 9 plan, D3): no shared source between the test targets.
import FutbolCore
import Foundation

/// Finds `shared/` from `FUTBOL_SHARED_DIR` or by walking up from this file.
enum TestShared {
    static func dir(filePath: String = #filePath) -> URL {
        if let env = ProcessInfo.processInfo.environment["FUTBOL_SHARED_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        var d = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        while d.path != "/" {
            if FileManager.default.fileExists(atPath: d.appendingPathComponent("shared/vectors/README.md").path) {
                return d.appendingPathComponent("shared")
            }
            d = d.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: "shared")
    }

    static func data(_ relative: String) throws -> Data {
        try Data(contentsOf: dir().appendingPathComponent(relative))
    }

    static func record(_ name: String) throws -> MatchRecord {
        let data = try self.data("fixtures/match-record/\(name)")
        guard case .ok(let r) = MatchRecordCodec.decode(data) else {
            throw NSError(domain: "TestShared", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name) is not valid"])
        }
        return r
    }
}
