import FutbolCore
import SwiftUI
@testable import FutbolWatch

/// Fixture presenter models for the Screen_Catalogue (watch-ui-redesign design
/// "Screen_Catalogue"): fixed values from the public initialisers, no `MatchController`,
/// HealthKit or GPS.
enum CatalogueFixtures {
    // MARK: PreMatch

    static func preMatch(
        gps: GpsQuality = .ok, hrOk: Bool = true, unsynced: Int = 0
    ) -> PreMatchModel {
        let gpsWord = gps == .ok ? "OK" : (gps == .weak ? "weak" : Format.noValue)
        let gpsRole: Theme.Role = gps == .ok ? .accent : (gps == .weak ? .stoppage : .muted)
        return PreMatchModel(
            title: Strings.text("AppName"), gps: gps, gpsText: "GPS \(gpsWord)", gpsIcon: gpsRole,
            gpsTextColor: gps == .none ? .muted : .text, hrOk: hrOk, hrText: hrOk ? "HR OK" : "HR \(Format.noValue)",
            hrIcon: hrOk ? .stoppage : .muted, hrTextColor: hrOk ? .text : .muted,
            halfText: Strings.format("HalfFormat", 45, 2), unsyncedCount: unsynced,
            unsyncedText: unsynced > 0 ? Strings.format("UnsyncedFormat", unsynced) : nil
        )
    }

    // MARK: Data Pages

    static func primary(
        score: Bool = true, countDown: Bool = false, stoppage: Bool = false, locked: Bool = false, noGps: Bool = false
    ) -> DataPageModel.Primary {
        DataPageModel.Primary(
            ringFraction: stoppage ? 1 : 0.62, inStoppage: stoppage, locked: locked, noGps: noGps, scoreShown: score,
            homeScoreText: score ? "2" : nil, awayScoreText: score ? "1" : nil, periodLabel: "1H",
            clockText: stoppage ? "46:12" : (countDown ? "27:57" : "17:03"), countingDown: countDown,
            countDownText: countDown ? Strings.text("ClockLeft") : nil, stoppageText: stoppage ? "+01:12" : nil,
            distanceText: noGps ? "-- km" : "3.42 km", hrText: "152", hrZone: 4, hrZoneColor: .zone4
        )
    }

    static func secondary(noGps: Bool = false) -> DataPageModel.Secondary {
        DataPageModel.Secondary(
            locked: false, noGps: noGps, playingTimeLabel: Strings.text("DpPlayingTime"), playingTimeText: "38:12",
            speedText: noGps ? Format.noValue : "12.4", speedUnit: Strings.text("DpKmh"),
            maxSpeedText: noGps ? Format.noValue : "24.1", maxSpeedUnit: "\(Strings.text("DpMax")) \(Strings.text("DpKmh"))",
            caloriesText: "312", caloriesUnit: Strings.text("DpKcal")
        )
    }

    static func dataPage(_ p: DataPageModel.Primary = primary(), noGps: Bool = false) -> DataPageModel {
        DataPageModel(primary: p, secondary: secondary(noGps: noGps))
    }

    // MARK: Sideline, Breaks, Shootout

    static func sideline(stoppage: Bool = true) -> SidelineModel {
        SidelineModel(
            title: Strings.text("Sideline"), periodLabel: "1H", countingDown: false, countDownText: nil,
            stoppageText: stoppage ? "+00:09" : nil, clockText: "21:40", playingTimeText: "21:31",
            resumeLabel: Strings.text("Resume"), stopLabel: Strings.text("Stop"),
            endHalfLabel: Strings.format("EndHalfFormat", Strings.text("Half1st")), locked: false
        )
    }

    static func halfTime(_ kind: Periods.BreakKind = .breakHalfTime) -> BreakModel {
        let id: String
        switch kind {
        case .breakHalfTime: id = "HalfTimeBanner"
        case .breakEt: id = "ExtraTimeTitle"
        case .breakEtHalfTime: id = "EtHalfTimeBanner"
        case .breakFullTime: id = "FullTimeBanner"
        }
        return BreakModel(
            kind: kind, title: Strings.text(id), durationText: "08:41", distanceText: "2.81 km", playingTimeText: "41:02",
            avgHrText: "148", avgLabel: Strings.text("AvgLabel"), sidelineText: "03:58", scoreText: nil,
            nextPeriodName: Strings.text("Half2nd"), locked: false
        )
    }

    static func fullTime(score: String?) -> BreakModel {
        BreakModel(
            kind: .breakFullTime, title: Strings.text("FullTimeBanner"), durationText: nil, distanceText: nil,
            playingTimeText: nil, avgHrText: nil, avgLabel: Strings.text("AvgLabel"), sidelineText: nil,
            scoreText: score, nextPeriodName: nil, locked: false
        )
    }

    static func shootout(_ which: ShootoutCase) -> ShootoutModel {
        let none = ShootoutModel.Marks(kicks: [], hidden: 0, hiddenText: nil)
        switch which {
        case .start:
            return ShootoutModel(
                title: Strings.text("PenaltiesTitle"), matchScoreText: "1-1", homeLabel: Strings.text("Home"),
                awayLabel: Strings.text("Away"), homeScoreText: "0", awayScoreText: "0", home: none, away: none,
                decided: false, locked: false
            )
        case .hidden:
            return ShootoutModel(
                title: Strings.text("PenaltiesTitle"), matchScoreText: "1-1", homeLabel: Strings.text("Home"),
                awayLabel: Strings.text("Away"), homeScoreText: "6", awayScoreText: "5",
                home: ShootoutModel.Marks(kicks: [true, true, false, true, true], hidden: 3, hiddenText: "+3"),
                away: ShootoutModel.Marks(kicks: [true, false, true, true, true], hidden: 2, hiddenText: "+2"),
                decided: false, locked: false
            )
        case .decided:
            return ShootoutModel(
                title: Strings.text("PenaltiesTitle"), matchScoreText: "1-1", homeLabel: Strings.text("Home"),
                awayLabel: Strings.text("Away"), homeScoreText: "4", awayScoreText: "3",
                home: ShootoutModel.Marks(kicks: [true, true, false, true, true], hidden: 0, hiddenText: nil),
                away: ShootoutModel.Marks(kicks: [true, false, true, true, false], hidden: 0, hiddenText: nil),
                decided: true, locked: false
            )
        }
    }

    enum ShootoutCase { case start, hidden, decided }

    // MARK: Summary

    static func totalsRows() -> [SummaryModel.Row] {
        [
            SummaryModel.Row(id: .play, value: "78:40", label: Strings.text("SumPlay")),
            SummaryModel.Row(id: .sideline, value: "11:20", label: Strings.text("Sideline")),
            SummaryModel.Row(id: .elapsed, value: "1:42:11", label: Strings.text("SumElapsed")),
            SummaryModel.Row(id: .distance, value: "6.12 km", label: Strings.text("SumDist")),
            SummaryModel.Row(id: .hr, value: "148/183", label: Strings.text("SumHr")),
            SummaryModel.Row(id: .maxSpeed, value: "24.1 km/h", label: Strings.text("SumMaxSpd")),
            SummaryModel.Row(id: .calories, value: "812", label: Strings.text("SumCal")),
        ]
    }

    static func periodPage() -> SummaryModel.PeriodPage {
        SummaryModel.PeriodPage(
            period: 1, title: Strings.text("Half1st"), durationText: "48:12", stoppageText: "+03:12",
            rows: [
                SummaryModel.Row(id: .play, value: "41:02", label: Strings.text("SumPlay")),
                SummaryModel.Row(id: .sideline, value: "07:10", label: Strings.text("Sideline")),
                SummaryModel.Row(id: .distance, value: "2.81 km", label: Strings.text("SumDist")),
                SummaryModel.Row(id: .hr, value: "148/179", label: Strings.text("SumHr")),
                SummaryModel.Row(id: .maxSpeed, value: "22.8 km/h", label: Strings.text("SumMaxSpd")),
            ],
            playBar: 1, distanceBar: 0.85
        )
    }

    static func summary(_ header: SummaryModel.Header = .scoreboard(home: "2", away: "1")) -> SummaryModel {
        SummaryModel(pages: [.totals(header: header, rows: totalsRows()), .period(periodPage()), .period(periodPage())])
    }

    // MARK: Action_Bar, Always On

    static func bar(_ id: String, enabled: Bool = true) -> ActionBarModel {
        ActionBarModel(labelId: id, label: id == "PeriodFormat" ? Strings.format(id, 3) : Strings.text(id), enabled: enabled)
    }

    /// The timer starts 17:03 before now, so the rendered clock reads about 17:03.
    static func alwaysOn(running: Bool = true, score: String? = "2-1") -> AlwaysOnModel {
        let start = Int64(Date().timeIntervalSince1970 * 1000) - 1_023_000
        return AlwaysOnModel(
            periodLabel: "1H", scoreText: score, running: running, countsDown: false,
            timerStartEpochMs: start, timerEndEpochMs: start + AlwaysOnModel.countUpSpanMs, fixedText: "17:03"
        )
    }
}
