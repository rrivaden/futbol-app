import Foundation

/// Watch-side decisions for Settings_Push (design "Settings editing from the phone", watch side).
/// Port of android/core/src/main/kotlin/futbol/core/settings/PendingSettings.kt. The app's
/// `SettingsInbox` stores `pending()` and `appliedSeq()` in app-private storage and sends the
/// report; this class decides what to keep and what to apply.
///
/// - `onPush`: a push whose `seq` is at or below `appliedSeq` was already applied and is ignored;
///   otherwise it is merged into the pending push (`SettingsPushMerge.merge`).
/// - `onWatchChange`: the user changed `key` on the watch, so the watch value wins: the key leaves
///   the pending push, the other keys stay.
/// - `apply`: only in PreMatch with an empty Match_Journal (no Match in progress, Requirement
///   18.5). Calls the `SettingsModel` setters in the order `halfLen`, `etLen`, `knockout`,
///   `clockDown`, `position`, `scoreOn`, `maxHr` for the pending keys, so the ET cap rule sees the
///   new Half Length. A value the model rejects is ignored with a W log naming the key
///   (Requirement 18.4). Then `appliedSeq` becomes the push's `seq` and the pending push is cleared.
public final class PendingSettings {
    public struct Applied: Equatable, Sendable {
        public let appliedSeq: Int64
        public let ignored: Set<String>
        public let report: SettingsReport
    }

    private static let tag = "Settings"
    private let log: Logger
    private var pendingPush: SettingsPush?
    private var applied: Int64

    public init(_ log: Logger, pending: SettingsPush? = nil, appliedSeq: Int64 = 0) {
        self.log = log
        pendingPush = pending
        applied = appliedSeq
    }

    public func pending() -> SettingsPush? { pendingPush }

    public func appliedSeq() -> Int64 { applied }

    /// True when the push was kept as pending, false when it was stale.
    @discardableResult
    public func onPush(_ p: SettingsPush) -> Bool {
        if p.seq <= applied {
            log.d(Self.tag, "push ignored: seq not above applied")
            return false
        }
        pendingPush = SettingsPushMerge.merge(pendingPush, p)
        return true
    }

    public func onWatchChange(_ key: String) {
        guard let p = pendingPush, p.values[key] != nil else { return }
        var values = p.values
        values.removeValue(forKey: key)
        pendingPush = SettingsPush(p.seq, values)
    }

    /// Nil (nothing changed) without a pending push or while a Match is in progress.
    public func apply(_ model: SettingsModel, _ state: MatchState.Id, journalEmpty: Bool) -> Applied? {
        guard let p = pendingPush else { return nil }
        if state != .preMatch || !journalEmpty { return nil }
        var ignored = Set<String>()
        for key in SettingsPushCodec.pushKeys {
            guard let v = p.values[key] else { continue }
            let ok: Bool
            switch key {
            case "halfLen": ok = model.setHalfLength(v)
            case "etLen": ok = model.setEtLength(v)
            case "knockout": ok = model.setKnockout(v)
            case "clockDown": ok = model.setClockDown(v)
            case "position": ok = model.setPosition(v)
            case "scoreOn": ok = model.setScoreEnabled(v)
            default: ok = model.setMaxHr(v)
            }
            if !ok {
                ignored.insert(key)
                log.w(Self.tag, "push value ignored: \(key)")
            }
        }
        applied = p.seq
        pendingPush = nil
        return Applied(appliedSeq: applied, ignored: ignored, report: Self.report(model, applied))
    }

    /// The full 8-key report of `model`.
    public static func report(_ model: SettingsModel, _ appliedSeq: Int64) -> SettingsReport {
        SettingsReport(appliedSeq, [
            "halfLen": .int(Int32(model.halfLength())),
            "numPeriods": .int(Int32(model.numPeriods())),
            "etLen": .int(Int32(model.etLength())),
            "knockout": .bool(model.knockout()),
            "clockDown": .bool(model.clockDown()),
            "position": .int(Int32(model.position())),
            "scoreOn": .bool(model.scoreEnabled()),
            "maxHr": model.maxHr().map { .int(Int32($0)) },
        ])
    }
}
