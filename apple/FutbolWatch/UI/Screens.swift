import FutbolCore
import SwiftUI

/// PreMatch: title, GPS and HR status, "45 min × 2", "n not synced". Debug builds add the
/// HealthKit status label `futbol.debug.healthAuth` read by `HealthAuthSetupTest`.
struct PreMatchScreen: View {
    let model: PreMatchModel
    let debugHealth: String?
    let recovering: Bool

    var body: some View {
        VStack(spacing: 4) {
            Text(model.title).font(.headline)
            HStack(spacing: 8) {
                Label(model.gpsText, systemImage: "location.fill")
                    .foregroundStyle(model.gpsTextColor.color)
                    .accessibilityIdentifier("futbol.prematch.gps")
                Label(model.hrText, systemImage: "heart.fill")
                    .foregroundStyle(model.hrTextColor.color)
                    .accessibilityIdentifier("futbol.prematch.hr")
            }
            .font(.caption2)
            Text(model.halfText).font(.title3).accessibilityIdentifier("futbol.prematch.half")
            if let u = model.unsyncedText {
                Text(u).font(.caption2).foregroundStyle(Theme.Role.muted.color)
                    .accessibilityIdentifier("futbol.prematch.unsynced")
            }
            if recovering {
                ProgressView().accessibilityIdentifier("futbol.recovering")
            }
            if let debugHealth {
                Text(debugHealth).font(.system(size: 8)).foregroundStyle(Theme.Role.dim.color)
                    .accessibilityIdentifier("futbol.debug.healthAuth")
            }
        }
    }
}

/// Data Pages: page 0 the Match Clock with ring, score pills, distance and HR; page 1 Playing
/// Time, speed, max speed, calories and the time of day.
struct DataPageScreen: View {
    let model: DataPageModel
    let page: Int

    var body: some View {
        if page == 0 { primary(model.primary) } else { secondary(model.secondary) }
    }

    private func primary(_ p: DataPageModel.Primary) -> some View {
        ZStack {
            Circle().stroke(Theme.Role.dim.color, lineWidth: 4)
            Circle().trim(from: 0, to: p.ringFraction)
                .stroke(p.inStoppage ? Theme.Role.stoppage.color : Theme.Role.accent.color, lineWidth: 4)
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                HStack {
                    if p.scoreShown {
                        Text(p.homeScoreText ?? Format.noValue).foregroundStyle(Theme.Role.home.color)
                            .accessibilityIdentifier("futbol.score.home")
                    }
                    Text(p.periodLabel).font(.caption2)
                    if p.scoreShown {
                        Text(p.awayScoreText ?? Format.noValue).foregroundStyle(Theme.Role.away.color)
                            .accessibilityIdentifier("futbol.score.away")
                    }
                }
                Text(p.clockText).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    .accessibilityIdentifier("futbol.clock")
                if let t = p.countDownText { Text(t).font(.caption2) }
                if let s = p.stoppageText { Text(s).font(.caption).foregroundStyle(Theme.Role.stoppage.color) }
                HStack {
                    Text(p.distanceText).accessibilityIdentifier("futbol.distance")
                    Text(p.hrText).foregroundStyle(p.hrZoneColor.color).accessibilityIdentifier("futbol.hr")
                }
                .font(.caption2)
                flags(locked: p.locked, noGps: p.noGps)
            }
        }
        .padding(4)
    }

    private func secondary(_ s: DataPageModel.Secondary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date.now, style: .time).font(.caption2)
            row(s.playingTimeLabel, s.playingTimeText)
            row(s.speedUnit, s.speedText)
            row(s.maxSpeedUnit, s.maxSpeedText)
            row(s.caloriesUnit, s.caloriesText)
            flags(locked: s.locked, noGps: s.noGps)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption2).foregroundStyle(Theme.Role.muted.color)
            Spacer()
            Text(value).font(.body).monospacedDigit()
        }
    }

    @ViewBuilder
    private func flags(locked: Bool, noGps: Bool) -> some View {
        HStack(spacing: 4) {
            if locked { Image(systemName: "lock.fill").accessibilityIdentifier("futbol.locked") }
            if noGps { Image(systemName: "location.slash").foregroundStyle(Theme.Role.muted.color) }
        }
        .font(.caption2)
    }
}

/// Sideline: top-left Resume, top-right Stop, bottom half "End 1st half" (the quadrants of
/// `InputPolicy.onTap`).
struct SidelineScreen: View {
    let model: SidelineModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                area(model.resumeLabel, "futbol.sideline.resume")
                area(model.stopLabel, "futbol.sideline.stop")
            }
            VStack(spacing: 1) {
                Text(model.title).font(.caption2)
                Text(model.clockText).font(.title2).monospacedDigit()
                if let s = model.stoppageText { Text(s).font(.caption2).foregroundStyle(Theme.Role.stoppage.color) }
                Text(model.endHalfLabel).font(.caption).accessibilityIdentifier("futbol.sideline.endhalf")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .topTrailing) {
            if model.locked { Image(systemName: "lock.fill").font(.caption2) }
        }
    }

    private func area(_ text: String, _ id: String) -> some View {
        Text(text).font(.caption)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier(id)
    }
}

/// Halftime, ET break and the Full-Time break.
struct BreakScreen: View {
    let model: BreakModel

    var body: some View {
        VStack(spacing: 2) {
            Text(model.title).font(.headline)
            if let d = model.durationText { Text(d).font(.title2).monospacedDigit() }
            if let s = model.scoreText { Text(s).font(.title3) }
            HStack {
                if let d = model.distanceText { Text(d) }
                if let p = model.playingTimeText { Text(p) }
            }
            .font(.caption2)
            HStack {
                if let h = model.avgHrText { Text("\(model.avgLabel) \(h)") }
                if let s = model.sidelineText { Text(s) }
            }
            .font(.caption2)
            .foregroundStyle(Theme.Role.muted.color)
            if model.locked { Image(systemName: "lock.fill").font(.caption2) }
        }
    }
}

/// Shootout: home left, away right; top half scored, bottom half missed.
struct ShootoutScreen: View {
    let model: ShootoutModel

    var body: some View {
        VStack(spacing: 2) {
            Text(model.title).font(.caption)
            if let m = model.matchScoreText { Text(m).font(.caption2).foregroundStyle(Theme.Role.muted.color) }
            HStack {
                team(model.homeLabel, model.homeScoreText, model.home, Theme.Role.home.color, "futbol.shootout.home")
                team(model.awayLabel, model.awayScoreText, model.away, Theme.Role.away.color, "futbol.shootout.away")
            }
            if model.locked { Image(systemName: "lock.fill").font(.caption2) }
        }
    }

    private func team(_ label: String, _ score: String, _ marks: ShootoutModel.Marks, _ color: Color, _ id: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2)
            Text(score).font(.title).foregroundStyle(color).accessibilityIdentifier(id)
            HStack(spacing: 2) {
                if let h = marks.hiddenText { Text(h).font(.system(size: 8)) }
                ForEach(Array(marks.kicks.enumerated()), id: \.offset) { _, scored in
                    Circle().fill(scored ? Theme.Role.accent.color : Theme.Role.bad.color).frame(width: 6, height: 6)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Summary: the totals page and one page per Period, paged by drag or crown.
struct SummaryScreen: View {
    let model: SummaryModel
    let page: Int

    var body: some View {
        let p = model.pages[min(max(page, 0), max(model.pages.count - 1, 0))]
        VStack(alignment: .leading, spacing: 1) {
            switch p {
            case .totals(let header, let rows):
                headerView(header)
                ForEach(rows, id: \.id) { r in row(r) }
            case .period(let pp):
                HStack {
                    Text(pp.title).font(.caption)
                    Spacer()
                    Text(pp.durationText).font(.caption).monospacedDigit()
                }
                if let s = pp.stoppageText { Text(s).font(.caption2).foregroundStyle(Theme.Role.stoppage.color) }
                ForEach(pp.rows, id: \.id) { r in row(r) }
            }
            Text("\(page + 1)/\(model.pages.count)").font(.system(size: 8)).foregroundStyle(Theme.Role.dim.color)
        }
        .accessibilityIdentifier("futbol.summary.page.\(page)")
    }

    @ViewBuilder
    private func headerView(_ h: SummaryModel.Header) -> some View {
        switch h {
        case .scoreboard(let home, let away):
            HStack {
                Text(home).foregroundStyle(Theme.Role.home.color)
                Text("-")
                Text(away).foregroundStyle(Theme.Role.away.color)
            }
            .font(.title3)
        case .fullTime(let t), .scoreLine(let t):
            Text(t).font(.caption)
        }
    }

    private func row(_ r: SummaryModel.Row) -> some View {
        HStack {
            Text(r.label).font(.caption2).foregroundStyle(Theme.Role.muted.color)
            Spacer()
            Text(r.value).font(.caption).monospacedDigit()
        }
    }
}

/// A menu (Match Menu, prompts, Save menu, Settings, value lists): rows with sublabels and
/// toggles; disabled rows do nothing. Each row is `futbol.menu.<id>` (value lists:
/// `futbol.menu.choice.<value>`).
struct MenuList: View {
    let model: MenuModel
    var busy = false
    let choose: (MenuModel.Item) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let t = model.title { Text(t).font(.headline) }
                ForEach(Array(model.items.enumerated()), id: \.offset) { i, item in
                    Button { choose(item) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.label)
                                if let s = item.sublabel { Text(s).font(.caption2).foregroundStyle(Theme.Role.muted.color) }
                            }
                            Spacer()
                            if let on = item.toggle { Image(systemName: on ? "checkmark.circle.fill" : "circle") }
                        }
                    }
                    .disabled(!item.enabled || busy)
                    .id(i)
                    .accessibilityIdentifier(identifier(item))
                }
            }
            .onAppear { proxy.scrollTo(model.focus, anchor: .center) }
        }
    }

    private func identifier(_ item: MenuModel.Item) -> String {
        if item.id == .choice, let v = item.value { return "futbol.menu.choice.\(v)" }
        return "futbol.menu.\(item.id.accessibilitySuffix)"
    }
}

/// The Action_Bar: the Primary_Action label; ignores taps while locked (the hidden Double Tap
/// button does not).
struct ActionBar: View {
    let model: ActionBarModel
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button {
            if !locked { action() }
        } label: {
            Text(model.label).frame(maxWidth: .infinity)
        }
        .disabled(!model.enabled)
        .accessibilityIdentifier("futbol.action")
    }
}

/// Banners, the GOAL flash and toasts from `OverlayEvents`.
struct OverlayBanner: View {
    let event: OverlayEvents.Event

    static func duration(_ e: OverlayEvents.Event) -> Double {
        switch e {
        case .endOfHalfBanner, .decidedBanner: return 3
        case .goalFlash: return 1.5
        case .recorderLostToast, .toast: return 2.5
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(OverlayEvents.text(event)).font(.headline).multilineTextAlignment(.center)
            if let s = OverlayEvents.subText(event) { Text(s).font(.caption) }
        }
        .padding(8)
        .background(background, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("futbol.overlay")
        .accessibilityLabel(OverlayEvents.text(event))
    }

    private var background: Color {
        switch event {
        case .toast(_, .error), .recorderLostToast: return Theme.Role.bad.color
        case .goalFlash(let home, _, _, _): return (home ? Theme.Role.home : Theme.Role.away).color
        default: return Theme.Role.accent.color.opacity(0.9)
        }
    }
}

/// Always On: Period, score and the Match Clock advanced by the system.
struct AlwaysOnView: View {
    let model: AlwaysOnModel

    var body: some View {
        VStack(spacing: 2) {
            Text(model.periodLabel).font(.caption).foregroundStyle(.gray)
            if let s = model.scoreText { Text(s).font(.title2) }
            if model.running {
                Text(
                    timerInterval: date(model.timerStartEpochMs)...date(model.timerEndEpochMs),
                    countsDown: model.countsDown
                )
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
            } else {
                Text(model.fixedText).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
            }
        }
        .accessibilityIdentifier("futbol.alwayson")
    }

    private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
}
