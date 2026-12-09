package futbol.core

/**
 * The values the Garmin app writes to its FIT developer fields (Garmin `FitSchema.mc`,
 * `docs/fit-schema.md`), as plain values without FIT ids (design "Ports").
 *
 * - Time facts are seconds saturated as [secU16] (`FitSchema.secU16`).
 * - [home]/[away] are null when the session has no score fields.
 * - [etLen], [penHome], [penAway] are null only when the session has no knockout fields
 *   (Knockout At Kickoff off). Otherwise [etLen] is [ET_NOT_PLAYED] (0) until Extra time is
 *   chosen and [penHome]/[penAway] are [PEN_NOT_PLAYED] (255) until a Shootout starts, as
 *   `MatchController._pushKnockoutFields` writes them.
 */
data class MatchFacts(
    val period: Int,
    val stoppageSec: Int,
    val lapPlayingSec: Int,
    val lapSidelineSec: Int,
    val totalPlayingSec: Int,
    val totalSidelineSec: Int,
    val halfLen: Int,
    val numPeriods: Int,
    val position: Int,
    val home: Int?,
    val away: Int?,
    val etLen: Int?,
    val penHome: Int?,
    val penAway: Int?,
) {
    companion object {
        /** Largest value of a uint16 field. */
        const val UINT16_MAX = 65535

        /** `penHome`/`penAway` when no Shootout was played (FIT uint8 invalid), so 0-0 stays distinct. */
        const val PEN_NOT_PLAYED = 255

        /** `etLen` when Extra time was not played. */
        const val ET_NOT_PLAYED = 0

        /** Milliseconds to uint16 seconds: min(65535, ms / 1000), 0 for ms <= 0. */
        fun secU16(ms: Long): Int {
            if (ms <= 0L) return 0
            val s = ms / 1000L
            return if (s > UINT16_MAX) UINT16_MAX else s.toInt()
        }

        /**
         * Facts from Core values, as the Garmin controller computes its field writes.
         * [score] is null without score fields. Without [knockoutFields] the knockout facts
         * are null; with them, [etLenPlayed] null gives 0 and [pens] null gives 255/255.
         */
        fun of(
            period: Int,
            stoppageMs: Long,
            lapPlayingMs: Long,
            lapSidelineMs: Long,
            totalPlayingMs: Long,
            totalSidelineMs: Long,
            halfLen: Int,
            numPeriods: Int,
            position: Int,
            score: Pair<Int, Int>?,
            knockoutFields: Boolean,
            etLenPlayed: Int?,
            pens: Pair<Int, Int>?,
        ): MatchFacts = MatchFacts(
            period = period,
            stoppageSec = secU16(stoppageMs),
            lapPlayingSec = secU16(lapPlayingMs),
            lapSidelineSec = secU16(lapSidelineMs),
            totalPlayingSec = secU16(totalPlayingMs),
            totalSidelineSec = secU16(totalSidelineMs),
            halfLen = halfLen,
            numPeriods = numPeriods,
            position = position,
            home = score?.first,
            away = score?.second,
            etLen = if (knockoutFields) etLenPlayed ?: ET_NOT_PLAYED else null,
            penHome = if (knockoutFields) pens?.first ?: PEN_NOT_PLAYED else null,
            penAway = if (knockoutFields) pens?.second ?: PEN_NOT_PLAYED else null,
        )
    }
}
