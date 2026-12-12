import Foundation

/// Ordered menu items (design "Presenters" MenuModel) for the Match Menu, the half prompt, the
/// Full-Time Decision, the Save menu, Settings and its value lists. Item rules and order come
/// from garmin/source/ui/MatchMenu.mc (`MatchMenuDelegate.open` 99-127, `HalfPromptDelegate.open`
/// 223-233, `FullTimeDecisionDelegate.open` 262-276), SaveMenu.mc (`open` 69-75) and
/// SettingsMenu.mc (`create` 65-82, `refresh` 145-155, sub-menus 199-232). The Garmin "Recording
/// tip" item is not ported (Parity G1); Max HR is new (Requirement 6.3). `toggle` is the on/off
/// value of a toggle item, nil for a plain item. `focus` is the item index to focus first.
public struct MenuModel: Equatable, Sendable, PresentFields {
    public struct Item: Equatable, Sendable, PresentFields {
        public enum Id: Int, CaseIterable, Sendable {
            case endHalf, endMatch, undoKick, endShootout, settings, lock, undoGoal, pause, extraTime, penalties,
                 save, discard, resume, halfLength, etLength, position, scoreTracking, countDown, knockout, maxHr,
                 /// A value in a Settings sub-menu; `Item.value` holds it.
                 choice
            static let names = [
                "END_HALF", "END_MATCH", "UNDO_KICK", "END_SHOOTOUT", "SETTINGS", "LOCK", "UNDO_GOAL", "PAUSE",
                "EXTRA_TIME", "PENALTIES", "SAVE", "DISCARD", "RESUME", "HALF_LENGTH", "ET_LENGTH", "POSITION",
                "SCORE_TRACKING", "COUNT_DOWN", "KNOCKOUT", "MAX_HR", "CHOICE",
            ]
            public var vectorName: String { Self.names[rawValue] }
        }

        public var id: Id
        public var label: String
        public var sublabel: String?
        public var enabled: Bool
        public var toggle: Bool?
        public var value: Int?

        public init(
            _ id: Id, _ label: String, sublabel: String? = nil, enabled: Bool = true, toggle: Bool? = nil,
            value: Int? = nil
        ) {
            self.id = id
            self.label = label
            self.sublabel = sublabel
            self.enabled = enabled
            self.toggle = toggle
            self.value = value
        }

        public func presentFields() -> [String: PresentValue] {
            [
                "id": .name(id.vectorName), "label": .text(label), "sublabel": .of(sublabel),
                "enabled": .bool(enabled), "toggle": .of(toggle), "value": .of(value),
            ]
        }
    }

    public var title: String?
    public var items: [Item]
    public var focus: Int

    public init(title: String?, items: [Item], focus: Int = 0) {
        self.title = title
        self.items = items
        self.focus = focus
    }

    public func presentFields() -> [String: PresentValue] {
        [
            "title": .of(title), "items": .list(items.map { .object(type: nil, fields: $0.presentFields()) }),
            "focus": .of(focus),
        ]
    }

    /// Match Menu (hold): nil outside Playing, Paused, Halftime and Shootout. Playing/Paused: End
    /// half, Settings, Lock, Undo Goal (score on, sublabel "home-away"). Halftime: End match,
    /// Settings, Lock. Shootout: Undo kick (sublabel Shootout Score), End shootout, Settings, Lock.
    public static func matchMenu(_ c: MatchController, _ settings: SettingsModel) -> MenuModel? {
        let st = c.getState()
        let inPeriod = st == .playing || st == .paused
        let so = st == .shootout ? c.shootout() : nil
        if !inPeriod && st != .halftime && so == nil { return nil }
        var items: [Item] = []
        if inPeriod {
            items.append(Item(.endHalf, Labels.endHalfLabel(c.getPeriod(), settings.numPeriods(), confirm: false)))
        } else if let so {
            items.append(Item(.undoKick, Strings.text("UndoKick"), sublabel: "\(so.score(true))-\(so.score(false))"))
            items.append(Item(.endShootout, Strings.text("EndShootout")))
        } else {
            items.append(Item(.endMatch, Strings.text("EndMatch")))
        }
        items.append(Item(.settings, Strings.text("Settings")))
        items.append(Item(.lock, Strings.text("Lock")))
        if inPeriod, let home = c.homeScore(), let away = c.awayScore() {
            items.append(Item(.undoGoal, Strings.text("UndoGoal"), sublabel: "\(home)-\(away)"))
        }
        return MenuModel(title: nil, items: items)
    }

    /// "Half time?" button prompt (Playing only): title by end kind; Pause, End half.
    public static func halfPrompt(_ c: MatchController) -> MenuModel? {
        if c.getState() != .playing { return nil }
        let p = c.getPeriod()
        let n = c.numPeriods()
        return MenuModel(
            title: Strings.text(Labels.endTextId(Periods.endKind(p, n), prompt: true)),
            items: [Item(.pause, Strings.text("Pause")), Item(.endHalf, Labels.endHalfLabel(p, n, confirm: false))]
        )
    }

    /// Full-Time Decision (FULL_TIME only): "Extra time?" or "Penalties?"; End match, Extra time
    /// (if offered), Penalties.
    public static func fullTimeDecision(_ c: MatchController) -> MenuModel? {
        if c.getState() != .fullTime { return nil }
        let et = c.offersExtraTime()
        var items = [Item(.endMatch, Strings.text("EndMatch"))]
        if et { items.append(Item(.extraTime, Strings.text("ExtraTime"))) }
        items.append(Item(.penalties, Strings.text("Penalties")))
        return MenuModel(title: Strings.text(et ? "ExtraTimePrompt" : "PenaltiesPrompt"), items: items)
    }

    /// Save menu: Save, Discard, Resume (disabled while the end reason is lost, as
    /// MatchState.allows rejects resume; `present-menus-01` pins the disabled item).
    public static func saveMenu(_ c: MatchController) -> MenuModel {
        MenuModel(title: nil, items: [
            Item(.save, Strings.text("Save")),
            Item(.discard, Strings.text("Discard")),
            Item(.resume, Strings.text("Resume"), enabled: MatchState.allows(.saveMenu, .resume, endReason: c.endReason())),
        ])
    }

    /// Settings: sublabels are current values; Score tracking shows "Next match" during a Match.
    public static func settings(_ c: MatchController, _ s: SettingsModel) -> MenuModel {
        let inMatch = c.getState() != .preMatch
        return MenuModel(title: Strings.text("Settings"), items: [
            Item(.halfLength, Strings.text("HalfLength"), sublabel: minLabel(s.halfLength())),
            Item(.etLength, Strings.text("EtLength"), sublabel: minLabel(s.etLength())),
            Item(.position, Strings.text("Position"), sublabel: positionLabel(s.position())),
            Item(.scoreTracking, Strings.text("ScoreTracking"), sublabel: inMatch ? Strings.text("NextMatch") : nil, toggle: s.scoreEnabled()),
            Item(.countDown, Strings.text("CountDown"), toggle: s.clockDown()),
            Item(.knockout, Strings.text("Knockout"), toggle: s.knockout()),
            Item(.maxHr, Strings.text("MaxHr"), sublabel: s.maxHr().map(String.init) ?? Strings.text("MaxHrOff")),
        ])
    }

    /// Half Length list 1..60 min, focus on the current value.
    public static func halfLengthChoices(_ s: SettingsModel) -> MenuModel { minutes("HalfLength", 60, s.halfLength()) }

    /// ET length list 1..Half Length min, focus on the current value.
    public static func etLengthChoices(_ s: SettingsModel) -> MenuModel { minutes("EtLength", s.halfLength(), s.etLength()) }

    /// Position list None, GK, DEF, MID, FWD (0..4), focus on the current value.
    public static func positionChoices(_ s: SettingsModel) -> MenuModel {
        MenuModel(
            title: Strings.text("Position"),
            items: (0...4).map { Item(.choice, positionLabel($0), value: $0) },
            focus: min(max(s.position(), 0), 4)
        )
    }

    /// Confirmation texts.
    public static func endHalfConfirmText(_ c: MatchController) -> String {
        Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), confirm: true)
    }
    public static func endMatchConfirmText() -> String { Strings.text("EndMatchConfirm") }
    public static func endShootoutConfirmText() -> String { Strings.text("EndShootoutConfirm") }
    public static func discardConfirmText() -> String { Strings.text("DiscardConfirm") }

    /// "<m> min" (MinFormat).
    public static func minLabel(_ m: Int) -> String { Strings.format("MinFormat", m) }

    /// None, GK, DEF, MID, FWD for 0..4; None for any other value.
    public static func positionLabel(_ p: Int) -> String {
        Strings.text(["PosNone", "PosGK", "PosDEF", "PosMID", "PosFWD"][(0...4).contains(p) ? p : 0])
    }

    private static func minutes(_ titleId: String, _ max: Int, _ current: Int) -> MenuModel {
        let cur = current - 1
        return MenuModel(
            title: Strings.text(titleId),
            items: (1...Swift.max(1, max)).map { Item(.choice, minLabel($0), value: $0) },
            focus: cur >= 0 && cur < max ? cur : 0
        )
    }
}
