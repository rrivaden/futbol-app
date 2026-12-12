package futbol.wear.demo
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.Logger
import futbol.core.MatchFacts
import futbol.core.RecorderPort
import futbol.core.TimeSource
import futbol.wear.platform.MainThread
/**
 * Demo recorder (design "Demo mode"): logs instead of starting a Health Services exercise and
 * always succeeds. [calls] keeps the lifecycle calls and [facts] the last facts, which the tour
 * test checks against the vector's `final`.
 */
class DemoRecorder(private val time: TimeSource, private val log: Logger) : RecorderPort {
    val calls = ArrayList<String>()
    var facts: MatchFacts? = null
        private set
    /** Script-clock time of the first start(); the demo metrics play back from here. */
    var startedAtMs: Long? = null
        private set
    private var recording = false
    private fun call(name: String) {
        MainThread.check("RecorderPort.$name")
        calls += name
        log.i(TAG, name)
    }
    override fun create(spec: FieldSpec): Boolean { calls.clear(); facts = null; startedAtMs = null; call("create"); return true }
    override fun start() { call("start"); recording = true; if (startedAtMs == null) startedAtMs = time.nowMs() }
    override fun stop() { call("stop"); recording = false }
    override fun addLap() = call("addLap")
    override fun updateFacts(facts: MatchFacts) { MainThread.check("RecorderPort.updateFacts"); this.facts = facts }
    override fun save(): Boolean { call("save"); recording = false; return true }
    override fun discard(): Boolean { call("discard"); recording = false; return true }
    override fun isRecording(): Boolean = recording
    private companion object { const val TAG = "DemoRecorder" }
}
class DemoGps(private val log: Logger) : GpsPort {
    var enabled = false
        private set
    override fun enable() { MainThread.check("GpsPort.enable"); enabled = true; log.d("DemoGps", "on") }
    override fun disable() { MainThread.check("GpsPort.disable"); enabled = false; log.d("DemoGps", "off") }
}
/** Counts the alerts and passes them on to [out] (the vibrator in the app, nothing in tests). */
class DemoAlerts(private val out: AlertPort?) : AlertPort {
    var endOfHalf = 0; var goalTick = 0; var shootoutDecided = 0; var sidelineOn = 0
    override fun endOfHalf() { endOfHalf++; out?.endOfHalf() }
    override fun goalTick() { goalTick++; out?.goalTick() }
    override fun shootoutDecided() { shootoutDecided++; out?.shootoutDecided() }
    override fun sideline(on: Boolean) { if (on) sidelineOn++; out?.sideline(on) }
}
