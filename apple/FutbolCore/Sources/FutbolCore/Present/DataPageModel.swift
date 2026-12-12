import Foundation

/// In-match Data Pages (design "Presenters"; garmin/source/ui/DataPageView.mc). `primary` is
/// page 0 (`_drawPrimary` 205-244, `_drawRing` 248-268), `secondary` page 1 (`_drawSecondary`
/// 330-353). The time of day on page 1 is formatted by the UI. Missing values are "--" (Req 3.6).
public struct DataPageModel: Equatable, Sendable {
    public struct Primary: Equatable, Sendable, PresentFields {
        /// Ring fill 0..1: clockMs / Period Length; 1 in stoppage.
        public var ringFraction: Double
        /// Clock at or past the Period Length: the whole ring is stoppage.
        public var inStoppage: Bool
        public var locked: Bool
        /// No GPS fix.
        public var noGps: Bool
        /// Score pills shown (score tracking on for this Match).
        public var scoreShown: Bool
        /// Pill texts; nil when `scoreShown` is false.
        public var homeScoreText: String?
        public var awayScoreText: String?
        /// "1H", "2H", "P3", "ET1", "ET2" (Periods.label).
        public var periodLabel: String
        /// Match Clock (count-down value before the Period Length when Count down is on).
        public var clockText: String
        public var countingDown: Bool
        /// ClockLeft ("left"), nil unless `countingDown`.
        public var countDownText: String?
        /// "+mm:ss" when stoppage > 0 and not counting down, else nil.
        public var stoppageText: String?
        /// "1.23 km" ("-- km" when missing, as Garmin page 0).
        public var distanceText: String
        public var hrText: String
        public var hrZone: Int?
        public var hrZoneColor: Theme.Role

        public init(
            ringFraction: Double, inStoppage: Bool, locked: Bool, noGps: Bool, scoreShown: Bool,
            homeScoreText: String?, awayScoreText: String?, periodLabel: String, clockText: String,
            countingDown: Bool, countDownText: String?, stoppageText: String?, distanceText: String,
            hrText: String, hrZone: Int?, hrZoneColor: Theme.Role
        ) {
            self.ringFraction = ringFraction
            self.inStoppage = inStoppage
            self.locked = locked
            self.noGps = noGps
            self.scoreShown = scoreShown
            self.homeScoreText = homeScoreText
            self.awayScoreText = awayScoreText
            self.periodLabel = periodLabel
            self.clockText = clockText
            self.countingDown = countingDown
            self.countDownText = countDownText
            self.stoppageText = stoppageText
            self.distanceText = distanceText
            self.hrText = hrText
            self.hrZone = hrZone
            self.hrZoneColor = hrZoneColor
        }

        public func presentFields() -> [String: PresentValue] {
            [
                "ringFraction": .double(ringFraction), "inStoppage": .bool(inStoppage), "locked": .bool(locked),
                "noGps": .bool(noGps), "scoreShown": .bool(scoreShown), "homeScoreText": .of(homeScoreText),
                "awayScoreText": .of(awayScoreText), "periodLabel": .text(periodLabel), "clockText": .text(clockText),
                "countingDown": .bool(countingDown), "countDownText": .of(countDownText),
                "stoppageText": .of(stoppageText), "distanceText": .text(distanceText), "hrText": .text(hrText),
                "hrZone": .of(hrZone), "hrZoneColor": .name(hrZoneColor.vectorName),
            ]
        }
    }

    public struct Secondary: Equatable, Sendable, PresentFields {
        public var locked: Bool
        public var noGps: Bool
        /// DpPlayingTime.
        public var playingTimeLabel: String
        /// Playing Time of the current Period.
        public var playingTimeText: String
        public var speedText: String
        public var speedUnit: String
        public var maxSpeedText: String
        /// "Max km/h".
        public var maxSpeedUnit: String
        public var caloriesText: String
        /// DpKcal.
        public var caloriesUnit: String

        public init(
            locked: Bool, noGps: Bool, playingTimeLabel: String, playingTimeText: String, speedText: String,
            speedUnit: String, maxSpeedText: String, maxSpeedUnit: String, caloriesText: String, caloriesUnit: String
        ) {
            self.locked = locked
            self.noGps = noGps
            self.playingTimeLabel = playingTimeLabel
            self.playingTimeText = playingTimeText
            self.speedText = speedText
            self.speedUnit = speedUnit
            self.maxSpeedText = maxSpeedText
            self.maxSpeedUnit = maxSpeedUnit
            self.caloriesText = caloriesText
            self.caloriesUnit = caloriesUnit
        }

        public func presentFields() -> [String: PresentValue] {
            [
                "locked": .bool(locked), "noGps": .bool(noGps), "playingTimeLabel": .text(playingTimeLabel),
                "playingTimeText": .text(playingTimeText), "speedText": .text(speedText), "speedUnit": .text(speedUnit),
                "maxSpeedText": .text(maxSpeedText), "maxSpeedUnit": .text(maxSpeedUnit),
                "caloriesText": .text(caloriesText), "caloriesUnit": .text(caloriesUnit),
            ]
        }
    }

    public var primary: Primary
    public var secondary: Secondary

    public init(primary: Primary, secondary: Secondary) {
        self.primary = primary
        self.secondary = secondary
    }

    /// `distUnits` and `speedUnits` are the device's distance and pace units; `zones` the HR zone
    /// limits for HrZones.zoneFor (nil: no zone, `hrZone` nil and `hrZoneColor` muted).
    public static func build(
        _ c: MatchController, _ settings: SettingsModel, distUnits: UnitSystem = .metric,
        speedUnits: UnitSystem? = nil, zones: [Int]? = nil
    ) -> DataPageModel {
        let speedU = speedUnits ?? distUnits
        let s = c.snapshot()
        let noGps = s.gps == .none
        let locked = c.isLocked()
        let clock = c.clockMs()
        let halfMs = c.periodLengthMs()
        let down = settings.clockDown()
        let inStoppage = halfMs > 0 && clock >= halfMs
        let ring: Double
        if halfMs <= 0 {
            ring = 0
        } else if inStoppage {
            ring = 1
        } else {
            ring = Double(clock < 0 ? 0 : clock) / Double(halfMs)
        }
        let counting = Format.isCountingDown(clock, halfMs, down)
        let stop = c.stoppageMs()
        let scoreOn = c.scoreEnabled()
        let zone = HrZones.zoneFor(s.hr, zones)
        let primary = Primary(
            ringFraction: ring,
            inStoppage: inStoppage,
            locked: locked,
            noGps: noGps,
            scoreShown: scoreOn,
            homeScoreText: scoreOn ? Format.metric(c.homeScore(), decimals: 0) : nil,
            awayScoreText: scoreOn ? Format.metric(c.awayScore(), decimals: 0) : nil,
            periodLabel: Periods.label(c.getPeriod(), settings.numPeriods()),
            clockText: Format.mmss(Format.displayClockMs(clock, halfMs, down)),
            countingDown: counting,
            countDownText: counting ? Strings.text("ClockLeft") : nil,
            stoppageText: !counting && stop > 0 ? Format.plusMmss(stop) : nil,
            distanceText: Format.metric(Units.distance(s.distanceM, distUnits), decimals: 2) + " " + Labels.distanceUnit(distUnits),
            hrText: Format.metric(s.hr, decimals: 0),
            hrZone: zone,
            hrZoneColor: Theme.zoneColor(zone)
        )
        let speedUnit = Labels.speedUnit(speedU)
        let secondary = Secondary(
            locked: locked,
            noGps: noGps,
            playingTimeLabel: Strings.text("DpPlayingTime"),
            playingTimeText: Format.mmss(c.periodPlayingMs()),
            speedText: Format.metric(Units.speed(s.speedMps, speedU), decimals: 1),
            speedUnit: speedUnit,
            maxSpeedText: Format.metric(Units.speed(s.maxSpeedMps, speedU), decimals: 1),
            maxSpeedUnit: Strings.text("DpMax") + " " + speedUnit,
            caloriesText: Format.metric(s.calories, decimals: 0),
            caloriesUnit: Strings.text("DpKcal")
        )
        return DataPageModel(primary: primary, secondary: secondary)
    }
}
