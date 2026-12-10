package futbol.core.present

import futbol.core.Format
import futbol.core.Periods
import futbol.core.Strings
import futbol.core.UnitSystem
import futbol.core.Units

/**
 * Label helpers moved from the Garmin UI into the presenters (design "Core modules" row "UI label
 * helpers"; garmin/source/ui/Renderer.mc `periodName` 194-213, `endText` 218-235, `breakTitle`
 * 238-254, `endHalfLabel` 266-269). Texts come from [Strings] list (a).
 */
object Labels {
    /** String id of the long Period name: Half1st, Half2nd, EtHalf1st, EtHalf2nd, or PeriodFormat. */
    fun periodNameId(period: Int, numPeriods: Int): String = when (Periods.kind(period, numPeriods)) {
        Periods.Kind.HALF_1 -> "Half1st"
        Periods.Kind.HALF_2 -> "Half2nd"
        Periods.Kind.ET_1 -> "EtHalf1st"
        Periods.Kind.ET_2 -> "EtHalf2nd"
        Periods.Kind.PERIOD_N -> "PeriodFormat"
    }

    /** "1st half", "2nd half", "Period 3", "1st ET half", "2nd ET half" (Renderer.periodName). */
    fun periodName(period: Int, numPeriods: Int): String {
        val id = periodNameId(period, numPeriods)
        return if (id == "PeriodFormat") Strings.format(id, period) else Strings.text(id)
    }

    /** Banner id ([prompt] false) or prompt id ([prompt] true) for [kind] (Renderer.endText). */
    fun endTextId(kind: Periods.EndKind, prompt: Boolean): String = when (kind) {
        Periods.EndKind.END_HALF_TIME -> if (prompt) "HalfPrompt" else "HalfTimeBanner"
        Periods.EndKind.END_FULL_TIME -> if (prompt) "FullPrompt" else "FullTimeBanner"
        Periods.EndKind.END_ET_HALF_TIME -> if (prompt) "EtHalfPrompt" else "EtHalfTimeBanner"
        Periods.EndKind.END_OF_ET -> if (prompt) "EndOfEtPrompt" else "EndOfEtBanner"
    }

    /** Break screen title id (Renderer.breakTitle). */
    fun breakTitleId(kind: Periods.BreakKind): String = when (kind) {
        Periods.BreakKind.BREAK_HALF_TIME -> "HalfTimeBanner"
        Periods.BreakKind.BREAK_ET -> "ExtraTimeTitle"
        Periods.BreakKind.BREAK_ET_HALF_TIME -> "EtHalfTimeBanner"
        Periods.BreakKind.BREAK_FULL_TIME -> "FullTimeBanner"
    }

    /** "End 1st half", or with [confirm] "End 1st half?" (Renderer.endHalfLabel). */
    fun endHalfLabel(period: Int, numPeriods: Int, confirm: Boolean): String =
        Strings.format(if (confirm) "EndHalfConfirmFormat" else "EndHalfFormat", periodName(period, numPeriods))

    /** "km" / "mi" (DpKm / DpMi). */
    fun distanceUnit(units: UnitSystem): String = Strings.text(if (units == UnitSystem.STATUTE) "DpMi" else "DpKm")

    /** "km/h" / "mph" (DpKmh / DpMph). */
    fun speedUnit(units: UnitSystem): String = Strings.text(if (units == UnitSystem.STATUTE) "DpMph" else "DpKmh")

    /** "3.21 km" / "1.99 mi", "--" (no unit) when missing (HalftimeView._distanceText 190-197, SummaryView._distance 302-309). */
    fun distanceText(m: Double?, units: UnitSystem): String {
        val v = Units.distance(m, units) ?: return Format.NO_VALUE
        return Format.metric(v, 2) + " " + distanceUnit(units)
    }

    /** "25.3 km/h" / "15.7 mph", "--" (no unit) when missing (SummaryView._speed 311-317). */
    fun speedText(mps: Double?, units: UnitSystem): String {
        val v = Units.speed(mps, units) ?: return Format.NO_VALUE
        return Format.metric(v, 1) + " " + speedUnit(units)
    }

    /** "avg/max", each side "--" when missing (SummaryView._hr 319-321). */
    fun hrText(avg: Int?, max: Int?): String = Format.metric(avg, 0) + "/" + Format.metric(max, 0)

    /** "<home>-<away>" or null when either side is null (HalftimeView._drawScore, ShootoutView._drawMatchScore). */
    fun scorePair(home: Int?, away: Int?): String? = if (home != null && away != null) "$home-$away" else null
}
