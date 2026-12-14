import Foundation
import os
/// Maps `PhoneLog` lines to `os.Logger` (subsystem = bundle id, category = tag). Debug lines go
/// to `.debug`, so they are not persisted on a device. Info lines go to `.notice`, which is
/// persisted, so `log show` after a sync-e2e run reads the "Futbol.Live" lines (task 9.33);
/// `.info` lives in memory only. Lines carry sizes, ids and seq, never match content (15.4).
enum OSLogger {
    static let subsystem = Bundle.main.bundleIdentifier ?? "io.github.rrivaden.futbol"
    static func make() -> PhoneLog {
        PhoneLog { level, tag, msg in
            let log = os.Logger(subsystem: subsystem, category: tag)
            switch level {
            case .e: log.error("\(msg, privacy: .public)")
            case .w: log.warning("\(msg, privacy: .public)")
            case .i: log.notice("\(msg, privacy: .public)")
            case .d: log.debug("\(msg, privacy: .public)")
            }
        }
    }
}
