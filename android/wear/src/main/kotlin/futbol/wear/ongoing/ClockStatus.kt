package futbol.wear.ongoing

import futbol.core.Format
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Periods

/**
 * What the Ongoing Activity chip shows (design "Wear OS app", Requirement 4.1): the Period label
 * and the Match Clock as a system chronometer, so the watch face keeps it current without a tick
 * from the app. All times are in the elapsedRealtime base, the base `Status` parts use.
 *
 * - [running]: the Match Clock runs (Playing and Paused, where Paused is Sideline time).
 * - [countDown]: Count down is on and the clock is before the Period Length (Format.isCountingDown);
 *   past it the chip counts up from the Period Length, as the Data Page does.
 * - [valueMs]: the displayed value at [nowMs] (Format.displayClockMs).
 */
data class ClockStatus(
    val label: String,
    val countDown: Boolean,
    val running: Boolean,
    val nowMs: Long,
    val valueMs: Long,
) {
    /** Count up: the chronometer's time zero (now - value). Count down: its end time (now + value). */
    val baseMs: Long get() = if (countDown) nowMs + valueMs else nowMs - valueMs

    /**
     * True when the chip would show the same thing, so no update is needed: same label, mode and
     * running flag, and the same base (running, within a second) or displayed second (stopped).
     */
    fun sameAs(o: ClockStatus?): Boolean {
        if (o == null || o.label != label || o.countDown != countDown || o.running != running) return false
        return if (running) kotlin.math.abs(o.baseMs - baseMs) < 1000 else o.valueMs / 1000 == valueMs / 1000
    }

    companion object {
        fun of(c: MatchController, clockDown: Boolean, nowMs: Long): ClockStatus {
            val state = c.getState()
            val clock = c.clockMs().coerceAtLeast(0L)
            val halfMs = c.periodLengthMs()
            val period = c.getPeriod().coerceAtLeast(1)
            return ClockStatus(
                label = Periods.label(period, c.numPeriods()),
                countDown = Format.isCountingDown(clock, halfMs, clockDown),
                running = state == MatchState.Id.PLAYING || state == MatchState.Id.PAUSED,
                nowMs = nowMs,
                valueMs = Format.displayClockMs(clock, halfMs, clockDown),
            )
        }
    }
}
