package futbol.wear.demo
import futbol.core.TimeSource
/**
 * Demo clock (design "Demo mode"): script time, not real time. [nowMs] is [baseNowMs] plus the
 * script position [scriptMs], which only [advanceTo] moves, so the tour runs as fast as the
 * [TourRunner] pushes it (20x real time in the app, instantly in tests) and every step sees the
 * exact `t` of the `tour` vector.
 */
class DemoTime(private val baseNowMs: Long, private val baseEpochMs: Long) : TimeSource {
    var scriptMs: Long = 0
        private set
    override fun nowMs(): Long = baseNowMs + scriptMs
    override fun epochMs(): Long = baseEpochMs + scriptMs
    /** Moves the script time forward to [t]; never backwards. */
    fun advanceTo(t: Long) { if (t > scriptMs) scriptMs = t }
}
