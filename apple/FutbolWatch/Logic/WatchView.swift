import Foundation
import FutbolCore

/// Immutable view of the current screen, built on the main actor by `MatchHost` after each
/// update, so the SwiftUI views never read the Core. A model the state does not show is nil.
struct WatchView: Equatable {
    var state: MatchState.Id
    var locked = false
    var scoreOn = false
    var endHalfDue = false
    var preMatch: PreMatchModel?
    var dataPage: DataPageModel?
    var sideline: SidelineModel?
    var breakModel: BreakModel?
    var shootout: ShootoutModel?
    var summary: SummaryModel?
    var actionBar: ActionBarModel?
    var matchMenu: MenuModel?
    var halfPrompt: MenuModel?
    var fullTimeMenu: MenuModel?
    var saveMenu: MenuModel?
    /// Settings (PreMatch hold, Match Menu > Settings); sublabels are the current values.
    var settingsMenu: MenuModel?
    /// "End 1st half?" for the End half confirmation.
    var endHalfConfirmText = ""
    /// "End 1st half", the confirm button of the End half confirmation (watch-ui-redesign).
    var endHalfActionText = ""
    /// The Always On reduced view; nil in PreMatch.
    var alwaysOn: AlwaysOnModel?

    static func build(
        _ c: MatchController, _ settings: SettingsModel, unsynced: Int, units: UnitSystem, nowEpochMs: Int64 = 0
    ) -> WatchView {
        let st = c.getState()
        var v = WatchView(
            state: st,
            locked: c.isLocked(),
            scoreOn: c.scoreEnabled(),
            endHalfDue: c.endHalfDue(),
            actionBar: ActionBarModel.build(c),
            matchMenu: MenuModel.matchMenu(c, settings),
            settingsMenu: MenuModel.settings(c, settings),
            alwaysOn: AlwaysOnModel.build(c, settings, nowEpochMs: nowEpochMs)
        )
        let zones = settings.maxHr().flatMap { HrZones.fromMaxHr($0) }
        switch st {
        case .preMatch:
            v.preMatch = PreMatchModel.build(c, settings, unsyncedCount: unsynced)
        case .playing:
            v.dataPage = DataPageModel.build(c, settings, distUnits: units, zones: zones)
            v.halfPrompt = MenuModel.halfPrompt(c)
            v.endHalfConfirmText = MenuModel.endHalfConfirmText(c)
            v.endHalfActionText = Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), confirm: false)
        case .paused:
            v.sideline = SidelineModel.build(c, settings)
            v.endHalfConfirmText = MenuModel.endHalfConfirmText(c)
            v.endHalfActionText = Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), confirm: false)
        case .halftime:
            v.breakModel = BreakModel.build(c, distUnits: units)
        case .fullTime:
            v.breakModel = BreakModel.build(c, distUnits: units)
            v.fullTimeMenu = MenuModel.fullTimeDecision(c)
        case .shootout:
            v.shootout = ShootoutModel.build(c)
        case .summary:
            v.summary = SummaryModel.build(c, settings, distUnits: units)
        case .saveMenu:
            v.saveMenu = MenuModel.saveMenu(c)
        }
        return v
    }
}

/// One overlay event with its sequence number; the UI shows each sequence number once.
struct SeqEvent: Equatable, Sendable {
    var seq: Int
    var event: OverlayEvents.Event
}
