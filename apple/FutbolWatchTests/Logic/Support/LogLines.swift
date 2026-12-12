import Foundation
@testable import FutbolWatch

/// Collects `WatchLog` lines for assertions.
final class LogLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    func logger() -> WatchLog {
        WatchLog { [self] level, tag, msg in
            lock.lock()
            lines.append(WatchLog.line(level, tag, msg))
            lock.unlock()
        }
    }

    /// Lines that start with `prefix` ("E/", "W/Recovery", ...).
    func with(_ prefix: String) -> [String] { all.filter { $0.hasPrefix(prefix) } }
}
