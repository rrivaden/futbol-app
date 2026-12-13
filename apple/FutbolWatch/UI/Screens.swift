import FutbolCore
import SwiftUI

// Match screen bodies (watch-ui-redesign design "Screens"). Each screen is drawn inside the
// Content_Area of `MatchScaffold`; it only draws (tap regions are decoration, the input layer
// in `RootView` takes every tap). Each body is a `ViewThatFits` over `variant(0..<variantCount)`,
// variant A first; the last variant caps Hero, Hero small and Score at `xxxLarge` (design
// "Fitting rule"). The fit test in the Screen_Catalogue measures each variant on its own.

private let muted = Theme.Role.muted.color
private let textColor = Theme.Role.text.color

// MARK: - PreMatch

/// PreMatch: "45 min × 2", the GPS and HR status chips, "n not synced" and the recovery
/// spinner. Debug builds add the invisible HealthKit status label `futbol.debug.healthAuth`
/// read by `HealthAuthSetupTest`.
struct PreMatchScreen: View {
    let model: PreMatchModel
    let debugHealth: String?
    let recovering: Bool

    static let variantCount = 3

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
            variant(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) { debugLabel }
    }

    /// A: chips with outlines on one line; B: chips without outlines on two lines; C: B without
    /// the unsynced row.
    @ViewBuilder
    func variant(_ i: Int) -> some View {
        VStack(spacing: 4) {
            Text(model.halfText)
                .heroFont(30)
                .foregroundStyle(textColor)
                .heroCap(i == Self.variantCount - 1)
                .accessibilityIdentifier("futbol.prematch.half")
            if i == 0 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        gpsChip(outlined: true).fixedSize()
                        hrChip(outlined: true).fixedSize()
                    }
                    VStack(spacing: 3) {
                        gpsChip(outlined: true)
                        hrChip(outlined: true)
                    }
                }
            } else {
                VStack(spacing: 2) {
                    gpsChip(outlined: false)
                    hrChip(outlined: false)
                }
            }
            if i < 2, let u = model.unsyncedText {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text(u).accessibilityIdentifier("futbol.prematch.unsynced")
                }
                .labelFont()
            }
            if recovering {
                ProgressView().frame(height: 24).accessibilityIdentifier("futbol.recovering")
            }
        }
        .contentPadding(paged: false)
        .padding(.vertical, 2)
    }

    private func gpsChip(outlined: Bool) -> some View {
        chip(Glyph.gps(model.gps), model.gpsIcon, model.gpsText, model.gpsTextColor, outlined: outlined)
            .accessibilityIdentifier("futbol.prematch.gps")
    }

    private func hrChip(outlined: Bool) -> some View {
        chip(Glyph.heart(model.hrOk), model.hrIcon, model.hrText, model.hrTextColor, outlined: outlined)
            .accessibilityIdentifier("futbol.prematch.hr")
    }

    private func chip(_ glyph: Glyph, _ icon: Theme.Role, _ text: String, _ textRole: Theme.Role, outlined: Bool) -> some View {
        HStack(spacing: 4) {
            GlyphImage(glyph: glyph, base: 13).foregroundStyle(icon.onBlack)
            Text(text).foregroundStyle(textRole.onBlack)
        }
        .font(.body)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, outlined ? 8 : 0)
        .padding(.vertical, outlined ? 3 : 0)
        .overlay {
            if outlined { Capsule().strokeBorder(icon.onBlack, lineWidth: 1.5) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var debugLabel: some View {
        if let debugHealth {
            Text(debugHealth)
                .font(.system(size: 1))
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityIdentifier("futbol.debug.healthAuth")
        }
    }
}

// MARK: - Data Pages

/// What Data Page 0 draws: from the live model (awake), or from the Always On model and the
/// snapshot taken at wrist drop (design "Always On"). Both use the same layout functions, so the
/// rows stay where they are when the screen dims.
struct DataPage0Face: Equatable {
    enum Clock: Equatable {
        case text(String)
        case timer(start: Date, end: Date, countsDown: Bool)
    }

    var homeScore: String?
    var awayScore: String?
    /// Always On outside Playing: the score as one text.
    var scoreLine: String?
    var clock: Clock
    var countDownText: String?
    var stoppageText: String?
    var fraction: Double
    var inStoppage: Bool
    var distanceText: String
    var noGps: Bool
    var hrText: String
    var hrZone: Int?
    var hrZoneRole: Theme.Role
    var alwaysOn = false
    /// Always On outside Playing: the metrics row keeps its place but shows nothing.
    var metricsHidden = false

    init(_ p: DataPageModel.Primary) {
        homeScore = p.scoreShown ? (p.homeScoreText ?? Format.noValue) : nil
        awayScore = p.scoreShown ? (p.awayScoreText ?? Format.noValue) : nil
        scoreLine = nil
        clock = .text(p.clockText)
        countDownText = p.countDownText
        stoppageText = p.stoppageText
        fraction = p.ringFraction
        inStoppage = p.inStoppage
        distanceText = p.distanceText
        noGps = p.noGps
        hrText = p.hrText
        hrZone = p.hrZone
        hrZoneRole = p.hrZoneColor
    }

    /// Always On: the clock from `ao`; pills, fill, distance and HR from `snapshot` (Playing
    /// only), so the 1 Hz update does not redraw them.
    static func dimmed(_ ao: AlwaysOnModel, snapshot: DataPageModel.Primary?) -> DataPage0Face {
        var f: DataPage0Face
        if let s = snapshot {
            f = DataPage0Face(s)
        } else {
            f = DataPage0Face(DataPageModel.Primary(
                ringFraction: 0, inStoppage: false, locked: false, noGps: false, scoreShown: false,
                homeScoreText: nil, awayScoreText: nil, periodLabel: ao.periodLabel, clockText: ao.fixedText,
                countingDown: false, countDownText: nil, stoppageText: nil, distanceText: Format.noValue,
                hrText: Format.noValue, hrZone: nil, hrZoneColor: .muted
            ))
            f.scoreLine = ao.scoreText
            f.metricsHidden = true
        }
        f.alwaysOn = true
        if ao.running {
            let a = Date(timeIntervalSince1970: Double(ao.timerStartEpochMs) / 1000)
            let b = Date(timeIntervalSince1970: Double(ao.timerEndEpochMs) / 1000)
            f.clock = .timer(start: min(a, b), end: max(a, b), countsDown: ao.countsDown)
        } else {
            f.clock = .text(ao.fixedText)
        }
        return f
    }
}

/// Data Page 0 layout (design "Data Page 0"), shared by the awake page and Always On.
/// A: score row, clock (Hero at 42), progress row, metrics with the zone bar; B: clock 36, no
/// zone bar; C: clock 30, no progress row and no distance, stoppage between the pills, Hero and
/// Score capped. A fits the real 42 mm Content_Area (about 127 pt) at the default text size.
struct DataPage0View: View {
    let face: DataPage0Face

    static let variantCount = 3

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
            variant(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    func variant(_ i: Int) -> some View {
        let last = i == Self.variantCount - 1
        VStack(spacing: 0) {
            scoreRow(stoppageBetween: last).heroCap(last)
            Spacer(minLength: last ? 0 : 1)
            clock(i == 0 ? 42 : (last ? 30 : 36)).heroCap(last)
            if last, face.homeScore == nil, let s = face.stoppageText {
                stoppage(s)
            }
            Spacer(minLength: last ? 0 : 1)
            if !last {
                progressRow
                Spacer(minLength: 1)
            }
            metricsRow(zoneBar: i == 0, distance: !last)
        }
        .contentPadding(paged: true)
    }

    @ViewBuilder
    private func scoreRow(stoppageBetween: Bool) -> some View {
        if let h = face.homeScore, let a = face.awayScore {
            HStack(spacing: 4) {
                ScorePill(text: h, role: .home, outline: face.alwaysOn).accessibilityIdentifier("futbol.score.home")
                Spacer(minLength: 2)
                if stoppageBetween, let s = face.stoppageText { stoppage(s) }
                Spacer(minLength: 2)
                ScorePill(text: a, role: .away, outline: face.alwaysOn).accessibilityIdentifier("futbol.score.away")
            }
            .frame(minHeight: 30)
        } else if let line = face.scoreLine {
            Text(line).scoreFont().foregroundStyle(textColor).frame(maxWidth: .infinity, minHeight: 30)
        }
    }

    private func clock(_ base: CGFloat) -> some View {
        Group {
            switch face.clock {
            case .text(let t):
                Text(t)
            case .timer(let start, let end, let down):
                Text(timerInterval: start...end, countsDown: down)
            }
        }
        .heroFont(base)
        .foregroundStyle(face.alwaysOn ? textColor.opacity(0.85) : textColor)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("futbol.clock")
    }

    private func stoppage(_ s: String) -> some View {
        Text(s)
            .font(.system(.footnote, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(Theme.Role.stoppage.color)
            .opacity(face.alwaysOn ? 0 : 1)
    }

    /// The count-down marker, the 4 pt track and the stoppage text (Always On: track and fill in
    /// MUTED; the texts keep their place but are hidden, they change by the second).
    private var progressRow: some View {
        HStack(spacing: 6) {
            if let c = face.countDownText {
                Text(c).labelFont().opacity(face.alwaysOn ? 0 : 1)
            }
            ProgressTrack(
                fraction: face.inStoppage ? 1 : face.fraction,
                color: face.alwaysOn ? muted : (face.inStoppage ? Theme.Role.stoppage : Theme.Role.accent).color
            )
            if let s = face.stoppageText { stoppage(s) }
        }
        .frame(minHeight: 16)
    }

    private var heartColor: Color { face.hrZone == nil ? textColor : face.hrZoneRole.onBlack }

    private func metricsRow(zoneBar: Bool, distance: Bool) -> some View {
        HStack(alignment: .top, spacing: 4) {
            if distance {
                HStack(spacing: 4) {
                    GlyphImage(glyph: .symbol(face.noGps ? "location.slash" : "flag.fill")).foregroundStyle(muted)
                    Text(face.distanceText).valueFont().foregroundStyle(textColor)
                        .accessibilityIdentifier("futbol.distance")
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 4) {
                    GlyphImage(glyph: Glyph.heart(face.hrText != Format.noValue)).foregroundStyle(heartColor)
                    Text(face.hrText).valueFont().foregroundStyle(textColor).accessibilityIdentifier("futbol.hr")
                }
                if zoneBar, let z = face.hrZone { ZoneBar(zone: z, color: heartColor) }
            }
        }
        .opacity(face.metricsHidden ? 0 : (face.alwaysOn ? 0.5 : 1))
    }
}

/// Data Page 1 (design "Data Page 1"): Playing Time, speed, max speed and calories, each with
/// an icon and its unit. No time of day (Q4: the system time is always visible).
struct DataPage1View: View {
    let model: DataPageModel.Secondary

    static let variantCount = 2

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct Item {
        var glyph: Glyph
        var color: Color
        var value: String
        var unit: String
    }

    private var items: [Item] {
        let speedColor = muted
        return [
            Item(glyph: .symbol("play.fill"), color: Theme.Role.accent.color, value: model.playingTimeText, unit: model.playingTimeLabel),
            Item(glyph: .symbol(model.noGps ? "location.slash" : "chevron.right"), color: speedColor, value: model.speedText, unit: model.speedUnit),
            Item(glyph: .symbol(model.noGps ? "location.slash" : "chevron.right.2"), color: speedColor, value: model.maxSpeedText, unit: model.maxSpeedUnit),
            Item(glyph: .symbol("flame.fill"), color: Theme.Role.stoppage.color, value: model.caloriesText, unit: model.caloriesUnit),
        ]
    }

    /// A: four rows of icon, value and unit; B: a 2 × 2 grid with each label above its value,
    /// no icons, no gaps and no vertical padding.
    @ViewBuilder
    func variant(_ i: Int) -> some View {
        let all = items
        if i == 0 {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<all.count, id: \.self) { n in
                    if n > 0 { Spacer(minLength: 2) }
                    HStack(spacing: 6) {
                        GlyphImage(glyph: all[n].glyph).foregroundStyle(all[n].color).frame(minWidth: 18)
                        Text(all[n].value).valueFont().foregroundStyle(textColor)
                        Spacer(minLength: 4)
                        Text(all[n].unit).labelFont()
                    }
                    .frame(minHeight: 28)
                }
            }
            .contentPadding(paged: true)
        } else {
            VStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { r in
                    HStack(spacing: 6) {
                        ForEach(0..<2, id: \.self) { c in
                            let it = all[r * 2 + c]
                            VStack(alignment: .leading, spacing: 0) {
                                Text(it.unit).labelFont()
                                Text(it.value).valueFont().foregroundStyle(textColor)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .contentPadding(paged: true)
        }
    }
}

/// Data Pages: page 0 the Match Clock, score, progress and metrics; page 1 the secondary values.
struct DataPageScreen: View {
    let model: DataPageModel
    let page: Int

    var body: some View {
        if page == 0 {
            DataPage0View(face: DataPage0Face(model.primary))
        } else {
            DataPage1View(model: model.secondary)
        }
    }
}

// MARK: - Sideline

/// Sideline (design "Sideline"): the Content_Area split at its exact middle as
/// `InputPolicy.onTap` splits it: Resume (top left) and Stop (top right) panels, the End half
/// region (bottom) with the clock and stoppage. A: icons, clock 28; B: no panel icons; C: clock
/// 24, capped; D: smallest.
struct SidelineScreen: View {
    let model: SidelineModel

    static let variantCount = 4

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
            variant(2)
            variant(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// No variant pads the region vertically. D: clock 20, no whistle glyph, the End half label
    /// in `.footnote` and a 1 pt region inset (40 mm at large text sizes).
    @ViewBuilder
    func variant(_ i: Int) -> some View {
        let last = i == Self.variantCount - 1
        SplitLayout(axis: .vertical) {
            SplitLayout(axis: .horizontal) {
                panel(
                    "play.fill", model.resumeLabel, fill: Theme.Role.accent.color.opacity(0.25),
                    border: Theme.Role.accent.color, glyphColor: Theme.Role.accent.color, icons: i == 0,
                    id: "futbol.sideline.resume"
                )
                panel(
                    "stop.fill", model.stopLabel, fill: Theme.Role.bad.color.opacity(0.35), border: .badText,
                    glyphColor: .badText, icons: i == 0, id: "futbol.sideline.stop"
                )
            }
            endHalfRegion(clockBase: i < 2 ? 28 : (last ? 20 : 24), cap: i >= 2, tight: last)
        }
    }

    private func panel(
        _ symbol: String, _ text: String, fill: Color, border: Color, glyphColor: Color, icons: Bool, id: String
    ) -> some View {
        VStack(spacing: 3) {
            if icons { GlyphImage(glyph: .symbol(symbol), base: 16).foregroundStyle(glyphColor) }
            Text(text).font(.headline).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(textColor)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RoundedRectangle(cornerRadius: UIMetrics.regionRadius).fill(fill) }
        .overlay { RoundedRectangle(cornerRadius: UIMetrics.regionRadius).strokeBorder(border, lineWidth: 2) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
        .padding(UIMetrics.regionInset)
    }

    private func endHalfRegion(clockBase: CGFloat, cap: Bool, tight: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(model.clockText).heroFont(clockBase).foregroundStyle(textColor).heroCap(cap)
                if let s = model.stoppageText {
                    Text(s)
                        .font(.system(.footnote, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(Theme.Role.stoppage.color)
                }
            }
            HStack(spacing: 5) {
                if !tight { GlyphImage(glyph: .whistle, base: 15) }
                Text(model.endHalfLabel).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(tight ? .footnote.weight(.semibold) : .headline)
            .foregroundStyle(textColor)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("futbol.sideline.endhalf")
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay { RoundedRectangle(cornerRadius: UIMetrics.regionRadius).strokeBorder(muted, lineWidth: 1.5) }
        .padding(tight ? 1 : UIMetrics.regionInset)
    }
}

// MARK: - Tiles

/// One stat tile of a grid.
struct TileItem {
    var label: String
    var value: String
    var glyph: Glyph?
    var glyphColor: Color = Theme.Role.muted.color
}

/// Tiles in rows of `columns`; an odd last row closes up at the leading edge.
struct TileGrid: View {
    let tiles: [TileItem]
    var columns = 2
    var inline = false
    var rowSpacing: CGFloat?

    var body: some View {
        let rows = (tiles.count + columns - 1) / columns
        VStack(alignment: .leading, spacing: rowSpacing ?? (inline ? 2 : 3)) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(alignment: .top, spacing: 8) {
                    ForEach(0..<columns, id: \.self) { c in
                        let n = r * columns + c
                        if n < tiles.count {
                            StatTile(
                                label: tiles[n].label, value: tiles[n].value, glyph: tiles[n].glyph,
                                glyphColor: tiles[n].glyphColor, inline: inline
                            )
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Breaks

/// HALF TIME, ET half time, the ET break and FULL TIME (design "Breaks"). Half-time Breaks: the
/// duration in Hero small 36 over labelled tiles; FULL TIME: the final score as two pills (or one
/// text), the duration if any, then the tiles that have values. A: tiles with Label over Value;
/// B: inline tiles; C: B without the Sideline tile; D: C without the Dist tile.
struct BreakScreen: View {
    let model: BreakModel

    static let variantCount = 4

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
            variant(2)
            variant(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tiles(drop: Int) -> [TileItem] {
        var out: [TileItem] = []
        if drop < 2, let d = model.distanceText { out.append(TileItem(label: Strings.text("SumDist"), value: d)) }
        if let p = model.playingTimeText { out.append(TileItem(label: Strings.text("SumPlay"), value: p)) }
        if let h = model.avgHrText {
            out.append(TileItem(label: model.avgLabel, value: h, glyph: .symbol("heart.fill"), glyphColor: .badText))
        }
        if drop < 1, let s = model.sidelineText { out.append(TileItem(label: Strings.text("Sideline"), value: s)) }
        return out
    }

    @ViewBuilder
    func variant(_ i: Int) -> some View {
        let cap = i == Self.variantCount - 1
        let items = tiles(drop: max(0, i - 1))
        VStack(spacing: 4) {
            if model.kind == .breakFullTime {
                finalScore.heroCap(cap)
                if let d = model.durationText {
                    Text(d).valueFont().foregroundStyle(muted)
                }
            } else if let d = model.durationText {
                Text(d).heroFont(36).foregroundStyle(textColor).heroCap(cap)
            }
            if !items.isEmpty {
                TileGrid(tiles: items, inline: i > 0)
            }
        }
        .contentPadding(paged: false)
        .padding(.vertical, 2)
    }

    /// "2-1" as two pills; any other text as one centred text (the UI parses nothing else).
    @ViewBuilder
    private var finalScore: some View {
        if let s = model.scoreText {
            if let pair = Self.split(s) {
                HStack(spacing: 10) {
                    ScorePill(text: pair.home, role: .home, large: true)
                    ScorePill(text: pair.away, role: .away, large: true)
                }
            } else {
                Text(s).scoreFont().foregroundStyle(textColor)
            }
        }
    }

    /// The two numbers of "h-a" (`^\d+-\d+$`), else nil.
    static func split(_ s: String) -> (home: String, away: String)? {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        func digits(_ p: Substring) -> Bool { !p.isEmpty && p.allSatisfy { c in c.isASCII && c.isNumber } }
        guard parts.count == 2, digits(parts[0]), digits(parts[1]) else { return nil }
        return (String(parts[0]), String(parts[1]))
    }
}

// MARK: - Shootout

/// Shootout (design "Shootout"): the four quadrants of `InputPolicy` with DIM dividers. Top
/// (scored): team label and score in the team colour, a MUTED checkmark hint; bottom (missed):
/// the Kick marks and a MUTED xmark hint; the match score at the bottom centre. A: hints;
/// B: no hints; C: scores in Hero small, capped. A and B draw the scores at 42 (real 42 mm
/// Content_Area); the Kick-mark row falls back to smaller marks, then fewer marks and a larger "+n".
struct ShootoutScreen: View {
    let model: ShootoutModel

    static let variantCount = 3

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
            variant(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    func variant(_ i: Int) -> some View {
        let last = i == Self.variantCount - 1
        let hints = i == 0
        SplitLayout(axis: .vertical) {
            SplitLayout(axis: .horizontal) {
                scored(model.homeLabel, model.homeScoreText, .home, "futbol.shootout.home", hints: hints, base: last ? 24 : 42)
                    .heroCap(last)
                scored(model.awayLabel, model.awayScoreText, .away, "futbol.shootout.away", hints: hints, base: last ? 24 : 42)
                    .heroCap(last)
            }
            SplitLayout(axis: .horizontal) {
                missed(model.home, hints: hints, top: last)
                missed(model.away, hints: hints, top: last)
            }
        }
        .overlay { dividers }
        .overlay(alignment: .bottom) { matchScore }
    }

    private func scored(
        _ label: String, _ score: String, _ role: Theme.Role, _ id: String, hints: Bool, base: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            Text(label).labelFont(role.color)
            Text(score).heroFont(base).foregroundStyle(role.color).accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: role == .home ? .topTrailing : .topLeading) {
            if hints { hint("checkmark") }
        }
    }

    /// `top` (variant C): the row sits 3 pt under the divider, so the match score at the bottom
    /// does not cover it (40 mm at accessibility3).
    private func missed(_ marks: ShootoutModel.Marks, hints: Bool, top: Bool) -> some View {
        VStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                kickRow(marks.kicks, hiddenText: marks.hiddenText, base: 11, spacing: 2)
                kickRow(marks.kicks, hiddenText: marks.hiddenText, base: 9, spacing: 1)
                kickRow(
                    Array(marks.kicks.suffix(Self.fewKicks)), hiddenText: Self.hiddenText(marks, shown: Self.fewKicks),
                    base: 9, spacing: 1
                )
            }
            .padding(.horizontal, 2)
            if hints { hint("xmark") }
        }
        .padding(.top, top ? 3 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: top ? .top : .center)
    }

    /// Kicks shown by the narrowest Kick-mark row (design "Shootout", horizontal fallback).
    static let fewKicks = 3

    /// "+n" for the Kicks hidden when only the last `shown` marks are drawn ("+n" of the model
    /// plus the marks left out), nil when none are hidden.
    static func hiddenText(_ marks: ShootoutModel.Marks, shown: Int) -> String? {
        let n = marks.hidden + max(0, marks.kicks.count - shown)
        return n > 0 ? "+\(n)" : nil
    }

    private func kickRow(_ kicks: [Bool], hiddenText: String?, base: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            if let h = hiddenText { Text(h).labelFont() }
            ForEach(Array(kicks.enumerated()), id: \.offset) { _, s in KickMark(scored: s, base: base) }
        }
        .fixedSize()
    }

    private func hint(_ symbol: String) -> some View {
        GlyphImage(glyph: .symbol(symbol), base: 11).foregroundStyle(muted).padding(4).accessibilityHidden(true)
    }

    private var dividers: some View {
        ZStack {
            Rectangle().fill(Theme.Role.dim.color).frame(width: 1).padding(.vertical, 4)
            Rectangle().fill(Theme.Role.dim.color).frame(height: 1).padding(.horizontal, 10)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var matchScore: some View {
        if let m = model.matchScoreText {
            HStack(spacing: 3) {
                Image(systemName: "soccerball")
                Text(m)
            }
            .labelFont()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.black)
        }
    }
}

// MARK: - Summary

/// Summary (design "Summary"): page 0 the totals as tiles (the score is in the header), Period
/// pages the duration with stoppage, the tiles and the play and distance bars. A: tiles with
/// Label over Value in two columns; B: inline tiles in one column; C1 to C4: A without the last
/// rows in the order Max speed, Calories, Sideline, Elapsed (never Play, distance or HR).
struct SummaryScreen: View {
    let model: SummaryModel
    let page: Int

    static let variantCount = 6
    /// Rows dropped first to last by the C variants.
    static let dropOrder: [SummaryModel.RowId] = [.maxSpeed, .calories, .sideline, .elapsed]

    /// The page shown (today's clamp), nil when there is none.
    static func page(_ m: SummaryModel, _ page: Int) -> SummaryModel.Page? {
        if m.pages.isEmpty { return nil }
        return m.pages[min(max(page, 0), m.pages.count - 1)]
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            variant(0)
            variant(1)
            variant(2)
            variant(3)
            variant(4)
            variant(5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("futbol.summary.page.\(page)")
    }

    private func rows(_ all: [SummaryModel.Row], drop: Int) -> [TileItem] {
        let dropped = Set(Self.dropOrder.prefix(drop))
        return all.filter { !dropped.contains($0.id) }.map { TileItem(label: $0.label, value: $0.value) }
    }

    @ViewBuilder
    func variant(_ i: Int) -> some View {
        let inline = i == 1
        let drop = max(0, i - 1)
        switch Self.page(model, page) {
        case .totals(_, let all):
            TileGrid(tiles: rows(all, drop: drop), columns: inline ? 1 : 2, inline: inline, rowSpacing: 0)
                .contentPadding(paged: model.pages.count > 1)
        case .period(let p):
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.durationText).valueFont().foregroundStyle(textColor)
                    if let s = p.stoppageText {
                        Text(s).font(.system(.footnote, weight: .bold)).monospacedDigit().lineLimit(1)
                            .foregroundStyle(Theme.Role.stoppage.color)
                    }
                }
                TileGrid(tiles: rows(p.rows, drop: drop), columns: inline ? 1 : 2, inline: inline)
                bar(p.playBar, label(p.rows, .play))
                bar(p.distanceBar, label(p.rows, .distance))
            }
            .contentPadding(paged: model.pages.count > 1)
            .padding(.vertical, 2)
        case nil:
            Color.clear.frame(height: 0)
        }
    }

    private func label(_ rows: [SummaryModel.Row], _ id: SummaryModel.RowId) -> String {
        rows.first { $0.id == id }?.label ?? ""
    }

    @ViewBuilder
    private func bar(_ fraction: Double?, _ label: String) -> some View {
        if let f = fraction {
            HStack(spacing: 6) {
                Text(label).labelFont()
                ProgressTrack(fraction: f, color: Theme.Role.accent.color)
            }
        }
    }
}
