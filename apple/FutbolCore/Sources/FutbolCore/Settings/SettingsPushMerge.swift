import Foundation

/// Merge rules for Settings_Push (design "Settings editing from the phone"). Port of
/// android/core/src/main/kotlin/futbol/core/settings/SettingsPushMerge.kt.
///
/// - `merge(_:_:)` with an `Edit` (phone): a Companion edit replaces an older pending value of the
///   same key; `seq` becomes the edit's epoch ms.
/// - `merge(_:_:)` with a `SettingsPush` (watch): a newly received push is merged into the stored
///   pending push. Keys are unioned; for a key in both, the push with the higher `seq` wins (the
///   incoming one on a tie), and the result's `seq` is the higher of the two.
/// - `afterReport` (phone): a report whose `appliedSeq` is at least the pending `seq` completes
///   the push (nil); otherwise the pending push is kept.
public enum SettingsPushMerge {
    public struct Edit: Equatable, Sendable {
        public let key: String
        public let value: Stored?
        public let epochMs: Int64

        public init(_ key: String, _ value: Stored?, _ epochMs: Int64) {
            self.key = key
            self.value = value
            self.epochMs = epochMs
        }
    }

    public static func merge(_ pending: SettingsPush?, _ e: Edit) -> SettingsPush {
        var values = pending?.values ?? [:]
        values[e.key] = .some(e.value)
        return SettingsPush(e.epochMs, values)
    }

    public static func merge(_ pending: SettingsPush?, _ incoming: SettingsPush) -> SettingsPush {
        guard let pending else { return incoming }
        let (older, newer) = pending.seq > incoming.seq ? (incoming, pending) : (pending, incoming)
        var values = older.values
        for (k, v) in newer.values { values[k] = .some(v) }
        return SettingsPush(max(pending.seq, incoming.seq), values)
    }

    public static func afterReport(_ pending: SettingsPush?, _ appliedSeq: Int64) -> SettingsPush? {
        guard let pending, appliedSeq < pending.seq else { return nil }
        return pending
    }
}
