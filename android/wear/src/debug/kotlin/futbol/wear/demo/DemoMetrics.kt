package futbol.wear.demo
import futbol.core.GpsQuality
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.TimeSource
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt
/** One 1 Hz trace: HR per second and the route as cumulative distance per second. */
class DemoTrace(val hr: IntArray, val cumDistM: DoubleArray) {
    init { require(hr.isNotEmpty() && cumDistM.size >= 2) { "empty demo trace" } }
    /** Distance of one full route loop (the runner starts the next loop where this one ends). */
    val loopM: Double get() = cumDistM.last()
    fun hrAt(sec: Long): Int = hr[(sec % hr.size).toInt()]
    fun distanceAt(sec: Long): Double {
        val n = cumDistM.size - 1
        return (sec / n) * loopM + cumDistM[(sec % n).toInt()]
    }
    /** Speed from the two consecutive route points around [sec] (1 s apart). */
    fun speedAt(sec: Long): Double = if (sec <= 0) 0.0 else distanceAt(sec) - distanceAt(sec - 1)
    companion object {
        /** `offset_s,bpm` lines of `shared/fixtures/hr/match-hr.csv`. */
        fun parseHr(csv: String): IntArray = csv.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && it[0].isDigit() }
            .map { it.substringAfter(',').trim().toInt() }
            .toList().toIntArray()
        private val WPT = Regex("""<wpt\s+lat="([-0-9.]+)"\s+lon="([-0-9.]+)"""")
        /** `wpt` points of `shared/fixtures/routes/pitch-loop.gpx` (1 Hz) as cumulative metres. */
        fun parseRoute(gpx: String): DoubleArray {
            val pts = WPT.findAll(gpx).map { it.groupValues[1].toDouble() to it.groupValues[2].toDouble() }.toList()
            val out = DoubleArray(pts.size)
            for (i in 1 until pts.size) out[i] = out[i - 1] + haversineM(pts[i - 1], pts[i])
            return out
        }
        fun haversineM(a: Pair<Double, Double>, b: Pair<Double, Double>): Double {
            val r = 6_371_000.0
            val la1 = Math.toRadians(a.first); val la2 = Math.toRadians(b.first)
            val dLa = la2 - la1; val dLo = Math.toRadians(b.second - a.second)
            val h = sin(dLa / 2) * sin(dLa / 2) + cos(la1) * cos(la2) * sin(dLo / 2) * sin(dLo / 2)
            return 2 * r * asin(sqrt(h))
        }
        fun parse(csv: String, gpx: String) = DemoTrace(parseHr(csv), parseRoute(gpx))
    }
}
/**
 * Demo metrics: the HR fixture and the pitch route played back on the [DemoTime] from the
 * recorder's first start. Before kickoff only the live HR shows (no distance or elapsed time).
 */
class DemoMetrics(
    private val time: TimeSource,
    private val trace: DemoTrace,
    private val startedAtMs: () -> Long?,
    private val gpsOn: () -> Boolean,
) : MetricsPort {
    override fun read(): MetricsSnapshot {
        val start = startedAtMs() ?: return MetricsSnapshot(hr = trace.hrAt(0), gps = gpsQuality(), hrSensorOk = true)
        val elapsed = (time.nowMs() - start).coerceAtLeast(0)
        val sec = elapsed / 1000
        var sum = 0L; var max = 0; var maxSpeed = 0.0
        for (s in 0..sec) {
            val h = trace.hrAt(s); sum += h; if (h > max) max = h
            val v = trace.speedAt(s); if (v > maxSpeed) maxSpeed = v
        }
        return MetricsSnapshot(
            timerTimeMs = elapsed,
            elapsedTimeMs = elapsed,
            distanceM = trace.distanceAt(sec),
            hr = trace.hrAt(sec),
            avgHr = (sum / (sec + 1)).toInt(),
            maxHr = max,
            speedMps = trace.speedAt(sec),
            maxSpeedMps = maxSpeed,
            calories = (elapsed / 6000).toInt(),
            gps = gpsQuality(),
            hrSensorOk = true,
        )
    }
    private fun gpsQuality() = if (gpsOn()) GpsQuality.OK else GpsQuality.NONE
}
