import Foundation
import FutbolCore

/// The phone's `TimeSource`: `nowMs` is `ProcessInfo.systemUptime` (monotonic, for the live
/// view's age and lease), `epochMs` the wall clock (the Settings_Push `seq`). Tests use a fake.
final class SystemTime: TimeSource {
    func nowMs() -> Int64 { Int64(ProcessInfo.processInfo.systemUptime * 1000) }
    func epochMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}
