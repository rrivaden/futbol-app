import Foundation

/// Settings_Push messages (design "Settings editing from the phone", Requirement 18). Port of
/// android/core/src/main/kotlin/futbol/core/settings/SettingsPush.kt.
///
/// - `SettingsPush`: phone to watch, only the keys the user changed on the Companion since the
///   last report. `seq` is the epoch ms of the latest edit.
/// - `SettingsReport`: watch to phone, all 8 settings keys. `appliedSeq` is the `seq` of the last
///   push the watch applied (0 if none).
///
/// Values are kept raw as decoded: `.int` (`.long` beyond 32 bits), `.double`, `.text`, `.bool`,
/// or nil for JSON null (a key with a nil value is present, as Kotlin's `key to null`).
/// `SettingsModel` rejects wrong types and ranges when the push is applied.
public struct SettingsPush: Equatable, Sendable {
    public let seq: Int64
    public let values: [String: Stored?]

    public init(_ seq: Int64, _ values: [String: Stored?]) {
        self.seq = seq
        self.values = values
    }
}

public struct SettingsReport: Equatable, Sendable {
    public let appliedSeq: Int64
    public let values: [String: Stored?]

    public init(_ appliedSeq: Int64, _ values: [String: Stored?]) {
        self.appliedSeq = appliedSeq
        self.values = values
    }
}
