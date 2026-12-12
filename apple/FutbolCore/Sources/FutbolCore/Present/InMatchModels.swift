import Foundation

/// Sideline screen, the PAUSED state (design "Presenters"; garmin/source/ui/PausedView.mc
/// onUpdate 120-160 and `_drawPeriod` 163-182). Three tap areas: Resume (top-left), Stop
/// (top-right), End half (bottom). The Garmin screen does not draw `playingTimeText`.
public struct SidelineModel: Equatable, Sendable, PresentFields {
    public var title: String
    public var periodLabel: String
    public var countingDown: Bool
    public var countDownText: String?
    public var stoppageText: String?
    public var clockText: String
    public var playingTimeText: String
    public var resumeLabel: String
    public var stopLabel: String
    public var endHalfLabel: String
    public var locked: Bool

    public init(
        title: String, periodLabel: String, countingDown: Bool, countDownText: String?, stoppageText: String?,
        clockText: String, playingTimeText: String, resumeLabel: String, stopLabel: String, endHalfLabel: String,
        locked: Bool
    ) {
        self.title = title
        self.periodLabel = periodLabel
        self.countingDown = countingDown
        self.countDownText = countDownText
        self.stoppageText = stoppageText
        self.clockText = clockText
        self.playingTimeText = playingTimeText
        self.resumeLabel = resumeLabel
        self.stopLabel = stopLabel
        self.endHalfLabel = endHalfLabel
        self.locked = locked
    }

    public static func build(_ c: MatchController, _ settings: SettingsModel) -> SidelineModel {
        let halfMs = c.periodLengthMs()
        let down = settings.clockDown()
        let counting = Format.isCountingDown(c.clockMs(), halfMs, down)
        let stop = c.stoppageMs()
        let n = settings.numPeriods()
        return SidelineModel(
            title: Strings.text("Sideline"),
            periodLabel: Periods.label(c.getPeriod(), n),
            countingDown: counting,
            countDownText: counting ? Strings.text("ClockLeft") : nil,
            stoppageText: stop > 0 ? Format.plusMmss(stop) : nil,
            clockText: Format.mmss(Format.displayClockMs(c.clockMs(), halfMs, down)),
            playingTimeText: Format.mmss(c.periodPlayingMs()),
            resumeLabel: Strings.text("Resume"),
            stopLabel: Strings.text("Stop"),
            endHalfLabel: Labels.endHalfLabel(c.getPeriod(), n, confirm: false),
            locked: c.isLocked()
        )
    }

    public func presentFields() -> [String: PresentValue] {
        [
            "title": .text(title), "periodLabel": .text(periodLabel), "countingDown": .bool(countingDown),
            "countDownText": .of(countDownText), "stoppageText": .of(stoppageText), "clockText": .text(clockText),
            "playingTimeText": .text(playingTimeText), "resumeLabel": .text(resumeLabel), "stopLabel": .text(stopLabel),
            "endHalfLabel": .text(endHalfLabel), "locked": .bool(locked),
        ]
    }
}

/// Break screen for the four Break kinds (design "Presenters"; garmin/source/ui/HalftimeView.mc
/// onUpdate 89-149, `_refreshText` 152-163, `_drawScore` 168-191). The completed Period is the
/// last record of periodStats(). FULL TIME Break: only `title`, `scoreText` and the Action_Bar;
/// the duration and Period rows are nil. The Garmin hint "Press for 2nd half" (NextPeriodHint,
/// list (b)) becomes `nextPeriodName`.
public struct BreakModel: Equatable, Sendable, PresentFields {
    public var kind: Periods.BreakKind
    public var title: String
    public var durationText: String?
    public var distanceText: String?
    public var playingTimeText: String?
    public var avgHrText: String?
    public var avgLabel: String
    public var sidelineText: String?
    public var scoreText: String?
    public var nextPeriodName: String?
    public var locked: Bool

    public init(
        kind: Periods.BreakKind, title: String, durationText: String?, distanceText: String?,
        playingTimeText: String?, avgHrText: String?, avgLabel: String, sidelineText: String?,
        scoreText: String?, nextPeriodName: String?, locked: Bool
    ) {
        self.kind = kind
        self.title = title
        self.durationText = durationText
        self.distanceText = distanceText
        self.playingTimeText = playingTimeText
        self.avgHrText = avgHrText
        self.avgLabel = avgLabel
        self.sidelineText = sidelineText
        self.scoreText = scoreText
        self.nextPeriodName = nextPeriodName
        self.locked = locked
    }

    public static func build(_ c: MatchController, distUnits: UnitSystem = .metric) -> BreakModel {
        let kind = c.breakKind()
        let title = Strings.text(Labels.breakTitleId(kind))
        let avg = Strings.text("AvgLabel")
        if kind == .breakFullTime {
            let score = c.scoreEnabled() ? Labels.scorePair(c.homeScore(), c.awayScore()) : nil
            return BreakModel(
                kind: kind, title: title, durationText: nil, distanceText: nil, playingTimeText: nil,
                avgHrText: nil, avgLabel: avg, sidelineText: nil, scoreText: score, nextPeriodName: nil,
                locked: c.isLocked()
            )
        }
        let last = c.periodStats().last
        return BreakModel(
            kind: kind,
            title: title,
            durationText: Format.mmss(c.halftimeMs()),
            distanceText: last.map { Labels.distanceText($0.distanceM, distUnits) } ?? Format.noValue,
            playingTimeText: last.map { Format.mmss($0.playingMs) } ?? Format.noValue,
            avgHrText: last?.avgHr.map { Format.metric($0, decimals: 0) },
            avgLabel: avg,
            sidelineText: last.map { Format.mmss($0.sidelineMs) } ?? Format.noValue,
            scoreText: nil,
            nextPeriodName: Labels.periodName(c.getPeriod() + 1, c.numPeriods()),
            locked: c.isLocked()
        )
    }

    public func presentFields() -> [String: PresentValue] {
        [
            "kind": .name(kind.vectorName), "title": .text(title), "durationText": .of(durationText),
            "distanceText": .of(distanceText), "playingTimeText": .of(playingTimeText), "avgHrText": .of(avgHrText),
            "avgLabel": .text(avgLabel), "sidelineText": .of(sidelineText), "scoreText": .of(scoreText),
            "nextPeriodName": .of(nextPeriodName), "locked": .bool(locked),
        ]
    }
}

/// Shootout screen (design "Presenters"; garmin/source/ui/ShootoutView.mc onUpdate 167-207,
/// `_drawMatchScore` 211-226, `_drawShootoutScore` 244-262, `_drawMarks` 266-305).
public struct ShootoutModel: Equatable, Sendable, PresentFields {
    /// The team's last `shown` Kicks, oldest first (true = scored), and "+k" for k hidden older Kicks.
    public struct Marks: Equatable, Sendable, PresentFields {
        public var kicks: [Bool]
        public var hidden: Int
        public var hiddenText: String?

        public init(kicks: [Bool], hidden: Int, hiddenText: String?) {
            self.kicks = kicks
            self.hidden = hidden
            self.hiddenText = hiddenText
        }

        public func presentFields() -> [String: PresentValue] {
            ["kicks": .list(kicks.map { .bool($0) }), "hidden": .of(hidden), "hiddenText": .of(hiddenText)]
        }
    }

    /// Kick marks shown per team.
    public static let shown = 5

    public var title: String
    public var matchScoreText: String?
    public var homeLabel: String
    public var awayLabel: String
    public var homeScoreText: String
    public var awayScoreText: String
    public var home: Marks
    public var away: Marks
    public var decided: Bool
    public var locked: Bool

    public init(
        title: String, matchScoreText: String?, homeLabel: String, awayLabel: String, homeScoreText: String,
        awayScoreText: String, home: Marks, away: Marks, decided: Bool, locked: Bool
    ) {
        self.title = title
        self.matchScoreText = matchScoreText
        self.homeLabel = homeLabel
        self.awayLabel = awayLabel
        self.homeScoreText = homeScoreText
        self.awayScoreText = awayScoreText
        self.home = home
        self.away = away
        self.decided = decided
        self.locked = locked
    }

    public static func build(_ c: MatchController) -> ShootoutModel {
        let sh = c.shootout()
        return ShootoutModel(
            title: Strings.text("PenaltiesTitle"),
            matchScoreText: c.scoreEnabled() ? Labels.scorePair(c.homeScore(), c.awayScore()) : nil,
            homeLabel: Strings.text("Home"),
            awayLabel: Strings.text("Away"),
            homeScoreText: String(sh?.score(true) ?? 0),
            awayScoreText: String(sh?.score(false) ?? 0),
            home: marks(sh, true),
            away: marks(sh, false),
            decided: sh?.isDecided() == true,
            locked: c.isLocked()
        )
    }

    private static func marks(_ sh: Shootout?, _ home: Bool) -> Marks {
        guard let sh, sh.kicks(home) > 0 else { return Marks(kicks: [], hidden: 0, hiddenText: nil) }
        let n = sh.kicks(home)
        let shownCount = n > shown ? shown : n
        let older = n - shownCount
        return Marks(
            kicks: (0..<shownCount).map { sh.kickAt(home, older + $0) }, hidden: older,
            hiddenText: older > 0 ? "+\(older)" : nil
        )
    }

    public func presentFields() -> [String: PresentValue] {
        [
            "title": .text(title), "matchScoreText": .of(matchScoreText), "homeLabel": .text(homeLabel),
            "awayLabel": .text(awayLabel), "homeScoreText": .text(homeScoreText), "awayScoreText": .text(awayScoreText),
            "home": .object(type: nil, fields: home.presentFields()), "away": .object(type: nil, fields: away.presentFields()),
            "decided": .bool(decided), "locked": .bool(locked),
        ]
    }
}

/// Primary_Action label per state (design "Strings", paragraph after list (c)): PreMatch
/// ActStart; Playing Sideline, or the half prompt id once the half is due; Sideline screen
/// ActOnPitch; Break the next Period name; FULL TIME Break ActOptions; Shootout EndShootout;
/// Summary ActOptions. SAVE_MENU has no Action_Bar, so `build` returns nil. The button acts
/// even while locked, so `enabled` is true in every state that has a bar.
public struct ActionBarModel: Equatable, Sendable, PresentFields {
    public var labelId: String
    public var label: String
    public var enabled: Bool

    public init(labelId: String, label: String, enabled: Bool = true) {
        self.labelId = labelId
        self.label = label
        self.enabled = enabled
    }

    public static func build(_ c: MatchController) -> ActionBarModel? {
        let p = c.getPeriod()
        let n = c.numPeriods()
        let id: String
        switch c.getState() {
        case .preMatch: id = "ActStart"
        case .playing: id = c.endHalfDue() ? Labels.endTextId(Periods.endKind(p, n), prompt: true) : "Sideline"
        case .paused: id = "ActOnPitch"
        case .halftime: id = Labels.periodNameId(p + 1, n)
        case .fullTime: id = "ActOptions"
        case .shootout: id = "EndShootout"
        case .summary: id = "ActOptions"
        case .saveMenu: return nil
        }
        let label = id == "PeriodFormat" ? Strings.format(id, p + 1) : Strings.text(id)
        return ActionBarModel(labelId: id, label: label)
    }

    public func presentFields() -> [String: PresentValue] {
        ["labelId": .text(labelId), "label": .text(label), "enabled": .bool(enabled)]
    }
}
