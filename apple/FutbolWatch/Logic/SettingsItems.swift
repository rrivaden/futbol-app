import Foundation
import FutbolCore

/// Value lists of the Settings pickers (task 8.5): Half Length 1..60, ET Length 1..Half
/// Length and Position from the Core's `MenuModel`; Max HR (new, Requirement 6.3) is Off or
/// 100..230 bpm, Off carrying `SettingsModel.maxHrOffStored` (0).
enum SettingsItems {
    static func choices(_ id: MenuModel.Item.Id, _ s: SettingsModel) -> MenuModel {
        switch id {
        case .halfLength: return MenuModel.halfLengthChoices(s)
        case .etLength: return MenuModel.etLengthChoices(s)
        case .position: return MenuModel.positionChoices(s)
        case .maxHr: return maxHrChoices(s)
        default: return MenuModel(title: nil, items: [])
        }
    }

    static func maxHrChoices(_ s: SettingsModel) -> MenuModel {
        var items = [MenuModel.Item(.choice, Strings.text("MaxHrOff"), value: SettingsModel.maxHrOffStored)]
        for v in SettingsModel.maxHrMin...SettingsModel.maxHrMax {
            items.append(MenuModel.Item(.choice, String(v), value: v))
        }
        let focus = s.maxHr().map { $0 - SettingsModel.maxHrMin + 1 } ?? 0
        return MenuModel(title: Strings.text("MaxHr"), items: items, focus: min(max(focus, 0), items.count - 1))
    }
}
