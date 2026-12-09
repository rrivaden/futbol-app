package futbol.core

/**
 * Match Clock, ported from garmin/source/core/MatchClock.mc. Runs from kickoff until the user
 * ends the Period, whatever the pauses (Req 2.2, 4.10). [start] without [reset] continues
 * from the frozen value (Req 6.8). Times are `Long` ms.
 */
class MatchClock(private val time: TimeSource) {
    private var accumulatedMs = 0L
    private var startMs = 0L
    private var running = false

    /** Value 0, stopped. */
    fun reset() {
        accumulatedMs = 0L
        startMs = 0L
        running = false
    }

    /** startMs = now. No-op while running, so a repeated start drops no time. */
    fun start() {
        if (!running) {
            startMs = time.nowMs()
            running = true
        }
    }

    /** accumulatedMs += now - startMs. No-op while stopped. */
    fun stop() {
        if (running) {
            accumulatedMs += time.nowMs() - startMs
            running = false
        }
    }

    fun isRunning(): Boolean = running

    /** accumulatedMs + (running ? now - startMs : 0). */
    fun valueMs(): Long = if (running) accumulatedMs + (time.nowMs() - startMs) else accumulatedMs

    /** max(0, valueMs - halfLengthMin * 60000) (Req 4.3). */
    fun stoppageMs(halfLengthMin: Int): Long {
        val s = valueMs() - halfLengthMin * 60000L
        return if (s > 0) s else 0L
    }
}
