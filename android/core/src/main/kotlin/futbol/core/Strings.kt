package futbol.core

/**
 * Strings_Table (design "Strings"; Requirements 2.5, 11.7): user-visible texts as `id -> text`.
 * [GARMIN] is list (a), the Garmin ids used on the new platforms, with the text of the same id
 * in `garmin/resources/strings/strings.xml`. [NEW_PLATFORM] is list (c), the new-platform-only
 * ids. List (b), the Garmin ids not used here, is absent on purpose. `$1$`/`$2$` placeholders
 * stay as in `strings.xml`; the presenters fill them. StringsParityTest (Property 8) checks all
 * three lists against `strings.xml` and the design.
 */
object Strings {
    /** List (a): text equal to `strings.xml` (XML entities decoded). */
    val GARMIN: Map<String, String> = linkedMapOf(
        "AppName" to "Futbol",
        "StatusOk" to "OK",
        "StatusWeak" to "weak",
        "HalfFormat" to "\$1\$ min × \$2\$",
        "Sideline" to "Sideline",
        "Resume" to "Resume",
        "Stop" to "Stop",
        "AvgLabel" to "avg",
        "Half1st" to "1st half",
        "Half2nd" to "2nd half",
        "PeriodFormat" to "Period \$1\$",
        "EtHalf1st" to "1st ET half",
        "EtHalf2nd" to "2nd ET half",
        "DpPlayingTime" to "Playing Time",
        "DpMax" to "Max",
        "DpKm" to "km",
        "DpMi" to "mi",
        "DpKmh" to "km/h",
        "DpMph" to "mph",
        "DpKcal" to "kcal",
        "EndHalfFormat" to "End \$1\$",
        "Settings" to "Settings",
        "Lock" to "Lock",
        "UndoGoal" to "Undo Goal",
        "EndHalfConfirmFormat" to "End \$1\$?",
        "EndMatch" to "End match",
        "EndMatchConfirm" to "End match?",
        "HalfPrompt" to "Half time?",
        "FullPrompt" to "Full time?",
        "EtHalfPrompt" to "ET half time?",
        "EndOfEtPrompt" to "End of ET?",
        "Pause" to "Pause",
        "ExtraTimePrompt" to "Extra time?",
        "PenaltiesPrompt" to "Penalties?",
        "ExtraTime" to "Extra time",
        "Penalties" to "Penalties",
        "UndoKick" to "Undo kick",
        "EndShootout" to "End shootout",
        "EndShootoutConfirm" to "End shootout?",
        "NoKicks" to "No kicks",
        "Save" to "Save",
        "Discard" to "Discard",
        "DiscardConfirm" to "Discard match?",
        "Saved" to "Saved",
        "NoGoals" to "No goals",
        "CantStart" to "Can't start",
        "SaveFailed" to "Save failed",
        "DiscardFailed" to "Discard failed",
        "NotSaved" to "Not saved", // Wear_App only (Parity F22)
        "NextMatch" to "Next match",
        "HalfLength" to "Half Length",
        "Position" to "Position",
        "ScoreTracking" to "Score tracking",
        "CountDown" to "Count down",
        "EtLength" to "ET length",
        "Knockout" to "Knockout match",
        "ClockLeft" to "left",
        "MinFormat" to "\$1\$ min",
        "PosNone" to "None",
        "PosGK" to "GK",
        "PosDEF" to "DEF",
        "PosMID" to "MID",
        "PosFWD" to "FWD",
        "FullTime" to "Full time",
        "SumPlay" to "Play",
        "SumElapsed" to "Elapsed",
        "SumDist" to "Dist",
        "SumHr" to "HR",
        "SumMaxSpd" to "Max",
        "SumCal" to "Cal",
        "GoalFlash" to "GOAL!",
        "HalfTimeBanner" to "HALF TIME",
        "FullTimeBanner" to "FULL TIME",
        "ExtraTimeTitle" to "EXTRA TIME",
        "EtHalfTimeBanner" to "ET HALF TIME",
        "EndOfEtBanner" to "END OF ET",
        "PenaltiesTitle" to "PENALTIES",
        "HomeWinsFormat" to "HOME WINS \$1\$",
        "AwayWinsFormat" to "AWAY WINS \$1\$",
        "Home" to "Home",
        "Away" to "Away",
    )

    /** List (c): new-platform-only ids, texts as in design "Strings". */
    val NEW_PLATFORM: Map<String, String> = linkedMapOf(
        "ActStart" to "Start",
        "ActOnPitch" to "On pitch",
        "ActOptions" to "Options",
        "MatchRecovered" to "Match recovered",
        "RecorderLost" to "Recording ended by the watch",
        "PermissionsNeeded" to "Permissions needed",
        "HealthAccessNeeded" to "Health access needed",
        "AnotherWorkout" to "Another workout is active",
        "UnsyncedFormat" to "\$1\$ not synced",
        "MaxHr" to "Max HR",
        "MaxHrOff" to "Off",
        "NoRoute" to "No route",
        "NotInHealthConnect" to "Not in Health Connect",
        "Retry" to "Retry",
        "WatchNotConnected" to "Watch not connected",
        "ImportFailed" to "Import failed",
        "NotFutbolActivity" to "Not a Futbol activity",
        "ImportedFromGarmin" to "Imported from Garmin",
    )

    private val ALL: Map<String, String> = GARMIN + NEW_PLATFORM

    /** All ids of lists (a) and (c). */
    fun ids(): Set<String> = ALL.keys

    /** Text of [id] from list (a) or (c); throws for an unknown id (a programming error). */
    fun text(id: String): String = ALL[id] ?: throw IllegalArgumentException("unknown string id $id")

    /** [id]'s text with `$1$`, `$2$`, ... replaced by [args] in order, as Garmin `Lang.format`. */
    fun format(id: String, vararg args: Any): String {
        var s = text(id)
        args.forEachIndexed { i, a -> s = s.replace("\$${i + 1}\$", a.toString()) }
        return s
    }
}
