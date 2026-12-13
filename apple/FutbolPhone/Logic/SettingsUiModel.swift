import Foundation
import FutbolCore

/// Rows and choices of the iOS_Companion settings screen (port of Android
/// `settings/SettingsUiModel.kt`): labels from `Strings` and `MenuModel`, ranges from
/// `SettingsModel` (ET Length at most the shown Half Length).
enum SettingsUiModel {
    struct Row: Equatable {
        let key: String
        let label: String
        /// The value text of a picker row; nil for a toggle row.
        let value: String?
        /// The state of a toggle row; nil for a picker row.
        let toggle: Bool?
    }

    struct Choice: Equatable {
        let value: Stored?
        let label: String
    }

    static func rows(_ values: [String: Stored?]) -> [Row] {
        func int(_ k: String) -> Int? { values[k].flatMap { $0?.intValue } }
        func bool(_ k: String) -> Bool { values[k].flatMap { $0?.boolValue } == true }
        return [
            Row(key: SettingsModel.keyHalfLen, label: Strings.text("HalfLength"), value: MenuModel.minLabel(int(SettingsModel.keyHalfLen) ?? 0), toggle: nil),
            Row(key: SettingsModel.keyEtLen, label: Strings.text("EtLength"), value: MenuModel.minLabel(int(SettingsModel.keyEtLen) ?? 0), toggle: nil),
            Row(key: SettingsModel.keyPosition, label: Strings.text("Position"), value: MenuModel.positionLabel(int(SettingsModel.keyPosition) ?? 0), toggle: nil),
            Row(key: SettingsModel.keyScoreOn, label: Strings.text("ScoreTracking"), value: nil, toggle: bool(SettingsModel.keyScoreOn)),
            Row(key: SettingsModel.keyClockDown, label: Strings.text("CountDown"), value: nil, toggle: bool(SettingsModel.keyClockDown)),
            Row(key: SettingsModel.keyKnockout, label: Strings.text("Knockout"), value: nil, toggle: bool(SettingsModel.keyKnockout)),
            Row(key: SettingsModel.keyMaxHr, label: Strings.text("MaxHr"), value: maxHrLabel(int(SettingsModel.keyMaxHr)), toggle: nil),
        ]
    }

    /// Choices of a picker row; empty for a toggle row.
    static func choices(_ key: String, _ values: [String: Stored?]) -> [Choice] {
        switch key {
        case SettingsModel.keyHalfLen:
            return (1...60).map { Choice(value: .int(Int32($0)), label: MenuModel.minLabel($0)) }
        case SettingsModel.keyEtLen:
            let half = max(1, SettingsSync.int(values, SettingsModel.keyHalfLen))
            return (1...half).map { Choice(value: .int(Int32($0)), label: MenuModel.minLabel($0)) }
        case SettingsModel.keyPosition:
            return (0...4).map { Choice(value: .int(Int32($0)), label: MenuModel.positionLabel($0)) }
        case SettingsModel.keyMaxHr:
            return [Choice(value: nil, label: maxHrLabel(nil))]
                + (SettingsModel.maxHrMin...SettingsModel.maxHrMax).map { Choice(value: .int(Int32($0)), label: String($0)) }
        default:
            return []
        }
    }

    private static func maxHrLabel(_ v: Int?) -> String { v.map(String.init) ?? Strings.text("MaxHrOff") }
}
