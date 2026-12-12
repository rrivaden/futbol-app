import Foundation

/// PreMatch screen (design "Presenters"; garmin/source/ui/PreMatchView.mc onUpdate 120-147).
/// The Garmin "Press to start" hint (PressToStart, list (b)) is replaced by the Action_Bar label
/// ActStart (`ActionBarModel`); `unsyncedText` is the new PreMatch row (Requirement 9.4).
public struct PreMatchModel: Equatable, Sendable, PresentFields {
    /// AppName.
    public var title: String
    public var gps: GpsQuality
    /// "GPS --", "GPS weak" or "GPS OK".
    public var gpsText: String
    /// Pin colour: muted (none), stoppage (weak), accent (OK).
    public var gpsIcon: Theme.Role
    /// Text colour: muted for "--", else text.
    public var gpsTextColor: Theme.Role
    public var hrOk: Bool
    /// "HR OK" or "HR --".
    public var hrText: String
    public var hrIcon: Theme.Role
    public var hrTextColor: Theme.Role
    /// "45 min × 2" (HalfFormat with Half Length and Number of Periods).
    public var halfText: String
    /// Count of Matches not yet synced to the phone.
    public var unsyncedCount: Int
    /// "3 not synced" (UnsyncedFormat), nil when `unsyncedCount` is 0.
    public var unsyncedText: String?

    public init(
        title: String, gps: GpsQuality, gpsText: String, gpsIcon: Theme.Role, gpsTextColor: Theme.Role,
        hrOk: Bool, hrText: String, hrIcon: Theme.Role, hrTextColor: Theme.Role, halfText: String,
        unsyncedCount: Int, unsyncedText: String?
    ) {
        self.title = title
        self.gps = gps
        self.gpsText = gpsText
        self.gpsIcon = gpsIcon
        self.gpsTextColor = gpsTextColor
        self.hrOk = hrOk
        self.hrText = hrText
        self.hrIcon = hrIcon
        self.hrTextColor = hrTextColor
        self.halfText = halfText
        self.unsyncedCount = unsyncedCount
        self.unsyncedText = unsyncedText
    }

    /// GPS and HR come from the last snapshot; a nil hrSensorOk counts as "--".
    public static func build(_ c: MatchController, _ settings: SettingsModel, unsyncedCount: Int = 0) -> PreMatchModel {
        let snap = c.snapshot()
        let ok = Strings.text("StatusOk")
        let gpsWord: String
        let gpsIcon: Theme.Role
        switch snap.gps {
        case .ok: gpsWord = ok; gpsIcon = .accent
        case .weak: gpsWord = Strings.text("StatusWeak"); gpsIcon = .stoppage
        case .none: gpsWord = Format.noValue; gpsIcon = .muted
        }
        let hrOk = snap.hrSensorOk == true
        return PreMatchModel(
            title: Strings.text("AppName"),
            gps: snap.gps,
            gpsText: "GPS \(gpsWord)",
            gpsIcon: gpsIcon,
            gpsTextColor: snap.gps == .none ? .muted : .text,
            hrOk: hrOk,
            hrText: "HR " + (hrOk ? ok : Format.noValue),
            hrIcon: hrOk ? .accent : .muted,
            hrTextColor: hrOk ? .text : .muted,
            halfText: Strings.format("HalfFormat", settings.halfLength(), settings.numPeriods()),
            unsyncedCount: unsyncedCount,
            unsyncedText: unsyncedCount > 0 ? Strings.format("UnsyncedFormat", unsyncedCount) : nil
        )
    }

    public func presentFields() -> [String: PresentValue] {
        [
            "title": .text(title), "gps": .name(gps.vectorName), "gpsText": .text(gpsText),
            "gpsIcon": .name(gpsIcon.vectorName), "gpsTextColor": .name(gpsTextColor.vectorName),
            "hrOk": .bool(hrOk), "hrText": .text(hrText), "hrIcon": .name(hrIcon.vectorName),
            "hrTextColor": .name(hrTextColor.vectorName), "halfText": .text(halfText),
            "unsyncedCount": .of(unsyncedCount), "unsyncedText": .of(unsyncedText),
        ]
    }
}
