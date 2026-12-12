package futbol.core.live

import futbol.core.MatchState

/**
 * Live_Status (design "Live match view", Requirement 19.7): the watch's read model at one moment.
 * [home] and [away] are null (absent in the JSON) when score tracking is off; [distanceM] and
 * [hr] are null when the watch shows "--". [playingMs] is the Match's total Playing Time.
 */
data class LiveStatus(
    val seq: Long,
    val state: MatchState.Id,
    val period: Int,
    val clockMs: Long,
    val clockRunning: Boolean,
    val countDown: Boolean,
    val periodLengthMs: Long,
    val stoppageMs: Long,
    val home: Int?,
    val away: Int?,
    val playingMs: Long,
    val onPitch: Boolean,
    val distanceM: Double?,
    val hr: Int?,
) {
    companion object {
        const val SCHEMA = 1
        const val MAX_MS = 6L * 3600_000L
        const val PERIOD_LENGTH_MIN_MS = 60_000L
        const val PERIOD_LENGTH_MAX_MS = 3600_000L
        const val SCORE_MAX = 255
        const val DISTANCE_MAX_M = 50_000.0
        const val HR_MIN = 20
        const val HR_MAX = 250
    }
}
