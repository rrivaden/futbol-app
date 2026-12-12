import Foundation
@testable import FutbolCore

// Shared helpers for the Settings tests (the Garmin tests use MemoryStore.data.put with any
// Monkey C value; here the store holds `Stored`, so test values are mapped first).

/// 2^32: added to a valid Int it gives an Int64 that must load as the default, never truncated.
let TWO_POW_32: Int64 = 4_294_967_296

/// Maps a test value to the `Stored` the store would return (see `st`); nil means "absent".
func storedOf(_ v: Any?) -> Stored? { st(v) }

extension MemoryStore {
    /// Puts `v` under `key` unless it is nil (absent).
    func put(_ key: String, _ v: Any?) {
        if let s = storedOf(v) { data[key] = s }
    }
}

/// Type and value, for failure messages.
func describe(_ v: Any?) -> String {
    guard let v, !isNil(v) else { return "null" }
    return "\(type(of: v))(\(v))"
}
