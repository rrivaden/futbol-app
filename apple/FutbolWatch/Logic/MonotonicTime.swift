import Foundation
import FutbolCore

/// The Watch_App `TimeSource` (design "Ports"): `nowMs` is monotonic, includes sleep and
/// survives process death until reboot, so the journal `t` values stay comparable after a
/// relaunch; `epochMs` is the wall clock, used only for Match_Record timestamps.
final class MonotonicTime: TimeSource, Sendable {
    func nowMs() -> Int64 {
        #if canImport(Darwin)
        // CLOCK_MONOTONIC on Darwin keeps counting while the device sleeps.
        return Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000)
        #else
        // Linux harness only: CLOCK_BOOTTIME is the Linux clock that includes suspend.
        var ts = timespec()
        clock_gettime(CLOCK_BOOTTIME, &ts)
        return Int64(ts.tv_sec) * 1000 + Int64(ts.tv_nsec) / 1_000_000
        #endif
    }

    func epochMs() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }
}
