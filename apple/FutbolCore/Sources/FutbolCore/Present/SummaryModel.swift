import Foundation

/// Summary screen pages (design "Presenters"; garmin/source/ui/SummaryView.mc `_drawTotals`
/// 146-167, `_drawHeader` 172-197, `_scoreLine` 201-215, `_drawPeriod` 224-271, `_drawDuration`
/// 277-291). Page 0 holds the totals, then one page per Period played. Values are read live, so a
/// UI rebuilds the model each update.
public struct SummaryModel: Equatable, Sendable {
    /// Row ids, matching the Garmin icons: play, pause, clock, flag, heart, speed, flame.
    public enum RowId: Int, CaseIterable, Sendable {
        case play, sideline, elapsed, distance, hr, maxSpeed, calories
        static let names = ["PLAY", "SIDELINE", "ELAPSED", "DISTANCE", "HR", "MAX_SPEED", "CALORIES"]
        public var vectorName: String { Self.names[rawValue] }
    }

    /// One icon + value + small label row.
    public struct Row: Equatable, Sendable, PresentFields {
        public var id: RowId
        public var value: String
        public var label: String

        public init(id: RowId, value: String, label: String) {
            self.id = id
            self.value = value
            self.label = label
        }

        public func presentFields() -> [String: PresentValue] {
            ["id": .name(id.vectorName), "value": .text(value), "label": .text(label)]
        }
    }

    public enum Header: Equatable, Sendable {
        /// Score tracking on, no Shootout: HOME / AWAY pills ("--" for a nil score).
        case scoreboard(home: String, away: String)
        /// Score tracking off, no Shootout: ball + "Full time".
        case fullTime(text: String)
        /// Shootout played: "2-2 (4-3 pen)" or "Pens 4-3" (Format.scoreLine).
        case scoreLine(text: String)

        /// Variant name for the `type` key of the `present` vectors.
        public var variantName: String {
            switch self {
            case .scoreboard: return "Scoreboard"
            case .fullTime: return "FullTime"
            case .scoreLine: return "ScoreLine"
            }
        }

        public func presentValue() -> PresentValue {
            switch self {
            case .scoreboard(let h, let a): return .object(type: variantName, fields: ["home": .text(h), "away": .text(a)])
            case .fullTime(let t), .scoreLine(let t): return .object(type: variantName, fields: ["text": .text(t)])
            }
        }
    }

    public struct PeriodPage: Equatable, Sendable, PresentFields {
        public var period: Int
        /// "1st half", "Period 3", "1st ET half", ...
        public var title: String
        /// Period duration "mm:ss" (muted).
        public var durationText: String
        /// "+mm:ss" when stoppage > 0, else nil.
        public var stoppageText: String?
        /// Play, Sideline, Dist, HR, Max.
        public var rows: [Row]
        /// Comparison bar fills (value / max over Periods, 0..1); nil draws the track only.
        public var playBar: Double?
        public var distanceBar: Double?

        public init(
            period: Int, title: String, durationText: String, stoppageText: String?, rows: [Row],
            playBar: Double?, distanceBar: Double?
        ) {
            self.period = period
            self.title = title
            self.durationText = durationText
            self.stoppageText = stoppageText
            self.rows = rows
            self.playBar = playBar
            self.distanceBar = distanceBar
        }

        public func presentFields() -> [String: PresentValue] {
            [
                "period": .of(period), "title": .text(title), "durationText": .text(durationText),
                "stoppageText": .of(stoppageText), "rows": rowsValue(rows), "playBar": .of(playBar),
                "distanceBar": .of(distanceBar),
            ]
        }
    }

    public enum Page: Equatable, Sendable, PresentFields {
        /// Seven rows: Play, Sideline, Elapsed, Dist, HR, Max, Cal.
        case totals(header: Header, rows: [Row])
        case period(PeriodPage)

        public var variantName: String {
            switch self {
            case .totals: return "TotalsPage"
            case .period: return "PeriodPage"
            }
        }

        public func presentFields() -> [String: PresentValue] {
            switch self {
            case .totals(let h, let rows): return ["header": h.presentValue(), "rows": rowsValue(rows)]
            case .period(let p): return p.presentFields()
            }
        }
    }

    public var pages: [Page]

    public init(pages: [Page]) {
        self.pages = pages
    }

    public static func build(
        _ c: MatchController, _ settings: SettingsModel, distUnits: UnitSystem = .metric, speedUnits: UnitSystem? = nil
    ) -> SummaryModel {
        let speedU = speedUnits ?? distUnits
        let m = c.snapshot()
        let play = Strings.text("SumPlay")
        let side = Strings.text("Sideline")
        let dist = Strings.text("SumDist")
        let hr = Strings.text("SumHr")
        let max = Strings.text("SumMaxSpd")
        let totals = Page.totals(header: header(c), rows: [
            Row(id: .play, value: Format.mmss(c.totalPlayingMs()), label: play),
            Row(id: .sideline, value: Format.mmss(c.totalSidelineMs()), label: side),
            Row(id: .elapsed, value: Format.mmss(c.summaryElapsedMs()), label: Strings.text("SumElapsed")),
            Row(id: .distance, value: Labels.distanceText(m.distanceM, distUnits), label: dist),
            Row(id: .hr, value: Labels.hrText(m.avgHr, m.maxHr), label: hr),
            Row(id: .maxSpeed, value: Labels.speedText(m.maxSpeedMps, speedU), label: max),
            Row(id: .calories, value: Format.metric(m.calories, decimals: 0), label: Strings.text("SumCal")),
        ])
        let stats = c.periodStats()
        let maxPlay = stats.map(\.playingMs).max() ?? 0
        let maxDist = stats.compactMap(\.distanceM).max() ?? 0
        let n = settings.numPeriods()
        var pages = [totals]
        for s in stats {
            pages.append(.period(PeriodPage(
                period: s.period,
                title: Labels.periodName(s.period, n),
                durationText: Format.mmss(s.durationMs),
                stoppageText: s.stoppageMs > 0 ? Format.plusMmss(s.stoppageMs) : nil,
                rows: [
                    Row(id: .play, value: Format.mmss(s.playingMs), label: play),
                    Row(id: .sideline, value: Format.mmss(s.sidelineMs), label: side),
                    Row(id: .distance, value: Labels.distanceText(s.distanceM, distUnits), label: dist),
                    Row(id: .hr, value: Labels.hrText(s.avgHr, s.maxHr), label: hr),
                    Row(id: .maxSpeed, value: Labels.speedText(s.maxSpeedMps, speedU), label: max),
                ],
                playBar: bar(Double(s.playingMs), Double(maxPlay)),
                distanceBar: bar(s.distanceM, maxDist)
            )))
        }
        return SummaryModel(pages: pages)
    }

    /// The same pages as `build` for a stored Match (task 9.2a, Kotlin `fromRecord`, task 6.4a):
    /// totals from `MatchRecord.totals`, one page per `MatchRecord.periods` item (sorted by
    /// Period) with that Period's stored stats, Period names from the kickoff settings. Header
    /// from the stored score and Shootout. Nil values render as `--`, as in `build`.
    public static func fromRecord(
        _ record: MatchRecord, distUnits: UnitSystem = .metric, speedUnits: UnitSystem? = nil
    ) -> SummaryModel {
        let speedU = speedUnits ?? distUnits
        let play = Strings.text("SumPlay")
        let side = Strings.text("Sideline")
        let dist = Strings.text("SumDist")
        let hr = Strings.text("SumHr")
        let max = Strings.text("SumMaxSpd")
        let t = record.totals
        let totals = Page.totals(header: header(record), rows: [
            Row(id: .play, value: Format.mmss(t.playingMs), label: play),
            Row(id: .sideline, value: Format.mmss(t.sidelineMs), label: side),
            Row(id: .elapsed, value: Format.mmss(t.elapsedMs), label: Strings.text("SumElapsed")),
            Row(id: .distance, value: Labels.distanceText(t.distanceM, distUnits), label: dist),
            Row(id: .hr, value: Labels.hrText(t.avgHr, t.maxHr), label: hr),
            Row(id: .maxSpeed, value: Labels.speedText(t.maxSpeedMps, speedU), label: max),
            Row(id: .calories, value: Format.metric(t.calories, decimals: 0), label: Strings.text("SumCal")),
        ])
        let periods = record.periods.sorted { $0.period < $1.period }
        let maxPlay = periods.map(\.playingMs).max() ?? 0
        let maxDist = periods.compactMap(\.distanceM).max() ?? 0
        let n = record.settings.numPeriods
        var pages = [totals]
        for p in periods {
            pages.append(.period(PeriodPage(
                period: p.period,
                title: Labels.periodName(p.period, n),
                durationText: Format.mmss(p.durationMs),
                stoppageText: p.stoppageMs > 0 ? Format.plusMmss(p.stoppageMs) : nil,
                rows: [
                    Row(id: .play, value: Format.mmss(p.playingMs), label: play),
                    Row(id: .sideline, value: Format.mmss(p.sidelineMs), label: side),
                    Row(id: .distance, value: Labels.distanceText(p.distanceM, distUnits), label: dist),
                    Row(id: .hr, value: Labels.hrText(p.avgHr, p.maxHr), label: hr),
                    Row(id: .maxSpeed, value: Labels.speedText(p.maxSpeedMps, speedU), label: max),
                ],
                playBar: bar(Double(p.playingMs), Double(maxPlay)),
                distanceBar: bar(p.distanceM, maxDist)
            )))
        }
        return SummaryModel(pages: pages)
    }
    private static func header(_ r: MatchRecord) -> Header {
        let sh = r.shootout
        if let sh, let line = Format.scoreLine(r.score?.home, r.score?.away, sh.home, sh.away) {
            return .scoreLine(text: line)
        }
        guard let sc = r.score else { return .fullTime(text: Strings.text("FullTime")) }
        return .scoreboard(home: Format.metric(sc.home, decimals: 0), away: Format.metric(sc.away, decimals: 0))
    }
    /// Renderer.bar: fill value / max, at most 1; nil (track only) when value is nil or <= 0,
    /// or max <= 0.
    public static func bar(_ value: Double?, _ max: Double) -> Double? {
        guard let value, max > 0, value > 0 else { return nil }
        let f = value / max
        return f > 1 ? 1 : f
    }

    private static func header(_ c: MatchController) -> Header {
        let sh = c.shootout()
        if let sh, let line = Format.scoreLine(c.homeScore(), c.awayScore(), sh.score(true), sh.score(false)) {
            return .scoreLine(text: line)
        }
        if !c.scoreEnabled() { return .fullTime(text: Strings.text("FullTime")) }
        return .scoreboard(home: Format.metric(c.homeScore(), decimals: 0), away: Format.metric(c.awayScore(), decimals: 0))
    }
}

private func rowsValue(_ rows: [SummaryModel.Row]) -> PresentValue {
    .list(rows.map { .object(type: nil, fields: $0.presentFields()) })
}
