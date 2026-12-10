package futbol.core.present

import futbol.core.Format
import futbol.core.GpsQuality
import futbol.core.MatchController
import futbol.core.SettingsModel
import futbol.core.Strings
import futbol.core.Theme

/**
 * PreMatch screen (design "Presenters"; garmin/source/ui/PreMatchView.mc onUpdate 120-147).
 * The Garmin "Press to start" hint (PressToStart, list (b)) is replaced by the Action_Bar
 * label ActStart ([ActionBarModel]); [unsyncedText] is the new PreMatch row (Requirement 9.4).
 */
data class PreMatchModel(
    /** AppName. */
    val title: String,
    val gps: GpsQuality,
    /** "GPS --", "GPS weak" or "GPS OK". */
    val gpsText: String,
    /** Pin colour: MUTED (none), STOPPAGE (weak), ACCENT (OK). */
    val gpsIcon: Theme.Role,
    /** Text colour: MUTED for "--", else TEXT. */
    val gpsTextColor: Theme.Role,
    val hrOk: Boolean,
    /** "HR OK" or "HR --". */
    val hrText: String,
    val hrIcon: Theme.Role,
    val hrTextColor: Theme.Role,
    /** "45 min × 2" (HalfFormat with Half Length and Number of Periods). */
    val halfText: String,
    /** Count of Matches not yet synced to the phone. */
    val unsyncedCount: Int,
    /** "3 not synced" (UnsyncedFormat), null when [unsyncedCount] is 0. */
    val unsyncedText: String?,
) {
    companion object {
        /**
         * GPS and HR come from the last snapshot. Garmin falls back to Position/Sensor reads when
         * the snapshot field is null; here the platform metrics adapter fills the snapshot, and a
         * null hrSensorOk counts as "--".
         */
        fun build(c: MatchController, settings: SettingsModel, unsyncedCount: Int = 0): PreMatchModel {
            val snap = c.snapshot()
            val ok = Strings.text("StatusOk")
            val (gpsWord, gpsIcon) = when (snap.gps) {
                GpsQuality.OK -> ok to Theme.Role.ACCENT
                GpsQuality.WEAK -> Strings.text("StatusWeak") to Theme.Role.STOPPAGE
                GpsQuality.NONE -> Format.NO_VALUE to Theme.Role.MUTED
            }
            val hrOk = snap.hrSensorOk == true
            return PreMatchModel(
                title = Strings.text("AppName"),
                gps = snap.gps,
                gpsText = "GPS $gpsWord",
                gpsIcon = gpsIcon,
                gpsTextColor = if (snap.gps == GpsQuality.NONE) Theme.Role.MUTED else Theme.Role.TEXT,
                hrOk = hrOk,
                hrText = "HR " + (if (hrOk) ok else Format.NO_VALUE),
                hrIcon = if (hrOk) Theme.Role.ACCENT else Theme.Role.MUTED,
                hrTextColor = if (hrOk) Theme.Role.TEXT else Theme.Role.MUTED,
                halfText = Strings.format("HalfFormat", settings.halfLength(), settings.numPeriods()),
                unsyncedCount = unsyncedCount,
                unsyncedText = if (unsyncedCount > 0) Strings.format("UnsyncedFormat", unsyncedCount) else null,
            )
        }
    }
}
