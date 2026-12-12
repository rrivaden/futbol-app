package futbol.wear.health

import futbol.core.GpsPort
import futbol.core.Logger
import futbol.core.record.RoutePoint
import futbol.wear.platform.MainThread

/**
 * [GpsPort] (phase 5 plan §3). In a Match it is only the route gate: location keeps flowing
 * from the exercise (S4), and while the gate is open each valid fix becomes a
 * `RoutePoint(epochMs, lat, lon, accuracyM, speedMps)` for the sample log ([sink]). A bad fix
 * (accuracy > 50 m or unknown, invalid lat/lon) is dropped. `speedMps` uses the [HsMetrics]
 * order: the latest valid `SPEED` sample of the same update when [configure] says the
 * capability set offers it, otherwise [SpeedFallback] over consecutive fixes, else null.
 *
 * [owned] tells whether HsRecorder owns an exercise; without one [enable] only caches (recovery
 * reconciliation, plan §2) and the gate stays closed. [warmUp] is the PreMatch GPS/HR status
 * warm-up; [prepare] wraps `prepareExerciseAsync(WarmUpConfig(SOCCER, types))` (wired later).
 */
class RouteGate(
    private val prepare: (gps: Boolean, hr: Boolean) -> Unit,
    private val owned: () -> Boolean,
    private val sink: (RoutePoint) -> Unit,
    private val log: Logger,
) : GpsPort {
    var open = false
        private set
    /** Last value the Core asked for (enable = true), applied when an exercise becomes owned. */
    var wanted = false
        private set
    private var nativeSpeed = false
    private val fallback = SpeedFallback()

    fun configure(nativeSpeed: Boolean) { this.nativeSpeed = nativeSpeed; fallback.reset() }

    override fun enable() {
        MainThread.check("GpsPort.enable")
        wanted = true
        if (!owned()) { log.d(TAG, "enable cached: no owned exercise"); return }
        if (!open) fallback.reset()
        open = true
    }

    override fun disable() {
        MainThread.check("GpsPort.disable")
        wanted = false
        open = false
        fallback.reset()
    }

    fun warmUp(gps: Boolean, hr: Boolean) {
        try {
            prepare(gps, hr)
        } catch (t: Throwable) {
            log.w(TAG, "prepare failed: ${t.javaClass.simpleName}")
        }
    }

    fun onUpdate(u: HsUpdate) {
        MainThread.check("RouteGate.onUpdate")
        if (!open) return
        val native = if (nativeSpeed) u.speedSamples.lastOrNull()?.let { Valid.speed(it) } else null
        for (f in u.fixes) {
            val computed = fallback.offer(f)
            if (!Valid.fix(f)) { log.d(TAG, "fix dropped (accuracy ${f.accuracyM})"); continue }
            val speed = if (nativeSpeed) native else computed
            sink(RoutePoint(f.epochMs, f.lat, f.lon, f.accuracyM, speed))
        }
    }

    private companion object { const val TAG = "RouteGate" }
}
