import Foundation
import os
/// Maps `PhoneLog` lines to `os.Logger` (subsystem = bundle id, category = tag). Debug lines go
/// to `.debug`, so they are not persisted on a device.
enum OSLogger {
    static let subsystem = Bundle.main.bundleIdentifier ?? "io.github.rrivaden.futbol"
    static func make() -> PhoneLog {
        PhoneLog { level, tag, msg in
            let log = os.Logger(subsystem: subsystem, category: tag)
            switch level {
            case .e: log.error("\(msg, privacy: .public)")
            case .w: log.warning("\(msg, privacy: .public)")
            case .i: log.info("\(msg, privacy: .public)")
            case .d: log.debug("\(msg, privacy: .public)")
            }
        }
    }
}
