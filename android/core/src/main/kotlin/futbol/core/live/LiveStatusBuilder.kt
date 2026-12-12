package futbol.core.live

import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.SettingsModel

/**
 * Builds a [LiveStatus] from the read model and the `DataPageModel` inputs (design "Live match
 * view", Requirement 19.7). `playingMs` is the Match total Playing Time (0 outside a session);
 * `onPitch` is false only in the Sideline (PAUSED); `distanceM` and `hr` come from the last tick's
 * metrics as on the Data Page, and a value outside the Live_Status limits becomes null ("--"), so
 * the built status always passes [LiveStatusCodec]. [seq] comes from [LiveScheduler].
 */
object LiveStatusBuilder {
    fun build(c: MatchController, settings: SettingsModel, seq: Long): LiveStatus {
        val s = c.snapshot()
        val scoreOn = c.scoreEnabled()
        return LiveStatus(
            seq = seq,
            state = c.getState(),
            period = c.getPeriod(),
            clockMs = c.clockMs(),
            clockRunning = c.clockRunning(),
            countDown = settings.clockDown(),
            periodLengthMs = c.periodLengthMs(),
            stoppageMs = c.stoppageMs(),
            home = if (scoreOn) c.homeScore() else null,
            away = if (scoreOn) c.awayScore() else null,
            playingMs = c.totalPlayingMs() ?: 0L,
            onPitch = c.getState() != MatchState.Id.PAUSED,
            distanceM = s.distanceM?.takeIf { it.isFinite() && it >= 0.0 && it <= LiveStatus.DISTANCE_MAX_M },
            hr = s.hr?.takeIf { it in LiveStatus.HR_MIN..LiveStatus.HR_MAX },
        )
    }
}
