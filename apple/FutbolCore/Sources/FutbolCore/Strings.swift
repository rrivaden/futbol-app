import Foundation

/// Strings_Table (design "Strings"; Requirements 2.5, 11.7): user-visible texts as `id -> text`.
/// `listA` holds the Garmin ids used on the new platforms, with the text of the same id in
/// `garmin/resources/strings/strings.xml`. `listC` holds the new-platform-only ids. List (b), the
/// Garmin ids not used here, is absent on purpose. `$1$`/`$2$` placeholders stay as in
/// `strings.xml`; `format` fills them. StringsParityTests (Property 8) checks the lists.
public enum Strings {
    /// List (a), in `strings.xml` order: text equal to `strings.xml` (XML entities decoded).
    public static let listAOrdered: [(String, String)] = [
        ("AppName", "Futbol"),
        ("StatusOk", "OK"),
        ("StatusWeak", "weak"),
        ("HalfFormat", "$1$ min × $2$"),
        ("Sideline", "Sideline"),
        ("Resume", "Resume"),
        ("Stop", "Stop"),
        ("AvgLabel", "avg"),
        ("Half1st", "1st half"),
        ("Half2nd", "2nd half"),
        ("PeriodFormat", "Period $1$"),
        ("EtHalf1st", "1st ET half"),
        ("EtHalf2nd", "2nd ET half"),
        ("DpPlayingTime", "Playing Time"),
        ("DpMax", "Max"),
        ("DpKm", "km"),
        ("DpMi", "mi"),
        ("DpKmh", "km/h"),
        ("DpMph", "mph"),
        ("DpKcal", "kcal"),
        ("EndHalfFormat", "End $1$"),
        ("Settings", "Settings"),
        ("Lock", "Lock"),
        ("UndoGoal", "Undo Goal"),
        ("EndHalfConfirmFormat", "End $1$?"),
        ("EndMatch", "End match"),
        ("EndMatchConfirm", "End match?"),
        ("HalfPrompt", "Half time?"),
        ("FullPrompt", "Full time?"),
        ("EtHalfPrompt", "ET half time?"),
        ("EndOfEtPrompt", "End of ET?"),
        ("Pause", "Pause"),
        ("ExtraTimePrompt", "Extra time?"),
        ("PenaltiesPrompt", "Penalties?"),
        ("ExtraTime", "Extra time"),
        ("Penalties", "Penalties"),
        ("UndoKick", "Undo kick"),
        ("EndShootout", "End shootout"),
        ("EndShootoutConfirm", "End shootout?"),
        ("NoKicks", "No kicks"),
        ("Save", "Save"),
        ("Discard", "Discard"),
        ("DiscardConfirm", "Discard match?"),
        ("Saved", "Saved"),
        ("NoGoals", "No goals"),
        ("CantStart", "Can't start"),
        ("SaveFailed", "Save failed"),
        ("DiscardFailed", "Discard failed"),
        ("NotSaved", "Not saved"),
        ("NextMatch", "Next match"),
        ("HalfLength", "Half Length"),
        ("Position", "Position"),
        ("ScoreTracking", "Score tracking"),
        ("CountDown", "Count down"),
        ("EtLength", "ET length"),
        ("Knockout", "Knockout match"),
        ("ClockLeft", "left"),
        ("MinFormat", "$1$ min"),
        ("PosNone", "None"),
        ("PosGK", "GK"),
        ("PosDEF", "DEF"),
        ("PosMID", "MID"),
        ("PosFWD", "FWD"),
        ("FullTime", "Full time"),
        ("SumPlay", "Play"),
        ("SumElapsed", "Elapsed"),
        ("SumDist", "Dist"),
        ("SumHr", "HR"),
        ("SumMaxSpd", "Max"),
        ("SumCal", "Cal"),
        ("GoalFlash", "GOAL!"),
        ("HalfTimeBanner", "HALF TIME"),
        ("FullTimeBanner", "FULL TIME"),
        ("ExtraTimeTitle", "EXTRA TIME"),
        ("EtHalfTimeBanner", "ET HALF TIME"),
        ("EndOfEtBanner", "END OF ET"),
        ("PenaltiesTitle", "PENALTIES"),
        ("HomeWinsFormat", "HOME WINS $1$"),
        ("AwayWinsFormat", "AWAY WINS $1$"),
        ("Home", "Home"),
        ("Away", "Away"),
    ]

    /// List (c): new-platform-only ids, texts as in design "Strings".
    public static let listCOrdered: [(String, String)] = [
        ("ActStart", "Start"),
        ("ActOnPitch", "On pitch"),
        ("ActOptions", "Options"),
        ("MatchRecovered", "Match recovered"),
        ("RecorderLost", "Recording ended by the watch"),
        ("PermissionsNeeded", "Permissions needed"),
        ("HealthAccessNeeded", "Health access needed"),
        ("AnotherWorkout", "Another workout is active"),
        ("UnsyncedFormat", "$1$ not synced"),
        ("MaxHr", "Max HR"),
        ("MaxHrOff", "Off"),
        ("NoRoute", "No route"),
        ("NotInHealthConnect", "Not in Health Connect"),
        ("Retry", "Retry"),
        ("WatchNotConnected", "Watch not connected"),
        ("ImportFailed", "Import failed"),
        ("NotFutbolActivity", "Not a Futbol activity"),
        ("ImportedFromGarmin", "Imported from Garmin"),
    ]

    public static let listA: [String: String] = Dictionary(uniqueKeysWithValues: listAOrdered)
    public static let listC: [String: String] = Dictionary(uniqueKeysWithValues: listCOrdered)
    private static let all: [String: String] = listA.merging(listC) { a, _ in a }

    /// All ids of lists (a) and (c).
    public static func ids() -> Set<String> { Set(all.keys) }

    /// Text of `id` from list (a) or (c); the id itself for an unknown id (a programming error,
    /// caught by the tests).
    public static func text(_ id: String) -> String { all[id] ?? id }

    /// `id`'s text with `$1$`, `$2$`, ... replaced by `args` in order, as Garmin `Lang.format`.
    public static func format(_ id: String, _ args: CustomStringConvertible...) -> String {
        var s = text(id)
        for (i, a) in args.enumerated() {
            s = s.replacingOccurrences(of: "$\(i + 1)$", with: a.description)
        }
        return s
    }
}
