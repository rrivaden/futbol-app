package futbol.core.present

import futbol.core.Format
import futbol.core.GpsQuality
import futbol.core.HrZones
import futbol.core.MatchController
import futbol.core.Periods
import futbol.core.SettingsModel
import futbol.core.Strings
import futbol.core.Theme
import futbol.core.UnitSystem
import futbol.core.Units

/**
 * In-match Data Pages (design "Presenters"; garmin/source/ui/DataPageView.mc). [primary] is page 0
 * (`_drawPrimary` 205-244, `_drawRing` 248-268), [secondary] page 1 (`_drawSecondary` 330-353).
 * The time of day on page 1 is formatted by the UI. Missing values are "--" (Req 3.6).
 */
data class DataPageModel(val primary: Primary, val secondary: Secondary) {
    data class Primary(
        /** Ring fill 0..1: clockMs / Period Length; 1 in stoppage or with a zero Period Length. */
        val ringFraction: Double,
        /** Clock at or past the Period Length: the whole ring is STOPPAGE. */
        val inStoppage: Boolean,
        val locked: Boolean,
        /** No GPS fix (quality below weak). */
        val noGps: Boolean,
        /** Score pills shown (score tracking on for this Match). */
        val scoreShown: Boolean,
        /** Pill texts, "--" for a null score; null when [scoreShown] is false. */
        val homeScoreText: String?,
        val awayScoreText: String?,
        /** "1H", "2H", "P3", "ET1", "ET2" (Periods.label). */
        val periodLabel: String,
        /** Match Clock (count-down value before the Period Length when Count down is on). */
        val clockText: String,
        /** Count-down marker shown on the Stoppage row ("▼ left"). */
        val countingDown: Boolean,
        /** ClockLeft ("left"), null unless [countingDown]. */
        val countDownText: String?,
        /** "+mm:ss" when stoppage > 0 and not counting down, else null (row blank). */
        val stoppageText: String?,
        /** "1.23 km" ("-- km" when missing, as Garmin page 0). */
        val distanceText: String,
        /** HR value, "--" when missing. */
        val hrText: String,
        /** HR zone 1..5 or null. */
        val hrZone: Int?,
        /** Heart and underline colour (Theme.zoneColor; MUTED without a zone). */
        val hrZoneColor: Theme.Role,
    )

    data class Secondary(
        val locked: Boolean,
        val noGps: Boolean,
        /** DpPlayingTime. */
        val playingTimeLabel: String,
        /** Playing Time of the current Period. */
        val playingTimeText: String,
        /** Speed with 1 decimal, "--" when missing; [speedUnit] "km/h" or "mph". */
        val speedText: String,
        val speedUnit: String,
        val maxSpeedText: String,
        /** "Max km/h". */
        val maxSpeedUnit: String,
        val caloriesText: String,
        /** DpKcal. */
        val caloriesUnit: String,
    )

    companion object {
        /**
         * [distUnits] and [speedUnits] are the device's distance and pace units (Garmin reads them
         * separately); [zones] the HR zone limits for HrZones.zoneFor (null: no zone colour).
         */
        fun build(
            c: MatchController,
            settings: SettingsModel,
            distUnits: UnitSystem = UnitSystem.METRIC,
            speedUnits: UnitSystem = distUnits,
            zones: List<Int>? = null,
        ): DataPageModel {
            val s = c.snapshot()
            val noGps = s.gps == GpsQuality.NONE
            val locked = c.isLocked()
            val clock = c.clockMs()
            val halfMs = c.periodLengthMs()
            val down = settings.clockDown()
            val inStoppage = halfMs > 0 && clock >= halfMs
            val ring = when {
                halfMs <= 0 -> 0.0
                inStoppage -> 1.0
                else -> (if (clock < 0) 0L else clock).toDouble() / halfMs
            }
            val counting = Format.isCountingDown(clock, halfMs, down)
            val stop = c.stoppageMs()
            val scoreOn = c.scoreEnabled()
            val zone = HrZones.zoneFor(s.hr, zones)
            val primary = Primary(
                ringFraction = ring,
                inStoppage = inStoppage,
                locked = locked,
                noGps = noGps,
                scoreShown = scoreOn,
                homeScoreText = if (scoreOn) Format.metric(c.homeScore(), 0) else null,
                awayScoreText = if (scoreOn) Format.metric(c.awayScore(), 0) else null,
                periodLabel = Periods.label(c.getPeriod(), settings.numPeriods()),
                clockText = Format.mmss(Format.displayClockMs(clock, halfMs, down)),
                countingDown = counting,
                countDownText = if (counting) Strings.text("ClockLeft") else null,
                stoppageText = if (!counting && stop > 0) Format.plusMmss(stop) else null,
                distanceText = Format.metric(Units.distance(s.distanceM, distUnits), 2) + " " +
                    Labels.distanceUnit(distUnits),
                hrText = Format.metric(s.hr, 0),
                hrZone = zone,
                hrZoneColor = Theme.zoneColor(zone),
            )
            val speedUnit = Labels.speedUnit(speedUnits)
            val secondary = Secondary(
                locked = locked,
                noGps = noGps,
                playingTimeLabel = Strings.text("DpPlayingTime"),
                playingTimeText = Format.mmss(c.periodPlayingMs()),
                speedText = Format.metric(Units.speed(s.speedMps, speedUnits), 1),
                speedUnit = speedUnit,
                maxSpeedText = Format.metric(Units.speed(s.maxSpeedMps, speedUnits), 1),
                maxSpeedUnit = Strings.text("DpMax") + " " + speedUnit,
                caloriesText = Format.metric(s.calories, 0),
                caloriesUnit = Strings.text("DpKcal"),
            )
            return DataPageModel(primary, secondary)
        }
    }
}
