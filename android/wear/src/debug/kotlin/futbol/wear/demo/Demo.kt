package futbol.wear.demo
import android.app.Activity
import android.app.Application
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.content.edit
import futbol.core.Logger
import futbol.core.MatchState
import futbol.wear.DefaultWearPortsFactory
import futbol.wear.MainActivity
import futbol.wear.MatchService
import futbol.wear.MemoryJournal
import futbol.wear.MemoryStore
import futbol.wear.WearPorts
import futbol.wear.WearPortsFactory
import futbol.wear.platform.AndroidLogger
import futbol.wear.platform.Haptics
/**
 * Demo mode (design "Demo mode", Requirement 13.5), debug builds only: everything under
 * `futbol.wear.demo` lives in `src/debug`, and `checkReleaseNoDemo` fails the build if any of
 * it reaches a release APK. Launch with
 * `adb shell am force-stop io.github.rrivaden.futbol` then
 * `adb shell am start -n io.github.rrivaden.futbol/futbol.wear.MainActivity --es futbol.demo 1`.
 */
object DemoMode {
    const val EXTRA = "futbol.demo"
    /** Set from MainActivity's launch intent before MatchService exists; read by [DemoPortsFactory]. */
    @Volatile var requested = false
    /**
     * False: demo ports without the tour player (the emulator tests of task 5.12 drive the demo
     * clock and the Core themselves). Only the instrumented tests set it; a launch never does.
     */
    @Volatile var autoplay = true
    /** The demo ports of the running MatchService, if it was created in demo mode. */
    @Volatile var current: DemoPorts? = null
        internal set
}
/** Demo port set: script clock, fixture metrics, a recorder that logs, an in-memory store and journal. */
class DemoPorts(
    trace: DemoTrace,
    seed: Map<String, futbol.core.Stored>,
    alertsOut: futbol.core.AlertPort? = null,
    override val log: Logger = AndroidLogger,
) : WearPorts {
    override val time = DemoTime(SystemClock.elapsedRealtime(), System.currentTimeMillis())
    val demoRecorder = DemoRecorder(time, log)
    override val gps = DemoGps(log)
    val alertLog = DemoAlerts(alertsOut)
    override val recorder get() = demoRecorder
    override val alerts get() = alertLog
    override val metrics = DemoMetrics(time, trace, { demoRecorder.startedAtMs }, { gps.enabled })
    override val store: futbol.core.KeyValueStore = MemoryStore().also { s -> seed.forEach { (k, v) -> s.set(k, v) } }
    override val journal: futbol.core.JournalPort = MemoryJournal()
    companion object {
        const val DIR = "demo"
        fun asset(context: Context, name: String): String =
            context.assets.open("$DIR/$name").bufferedReader().use { it.readText() }
        fun script(context: Context): TourScript = TourScript.parse(asset(context, "tour.json"))
        fun fromAssets(context: Context, alerts: futbol.core.AlertPort?): DemoPorts = DemoPorts(
            DemoTrace.parse(asset(context, "match-hr.csv"), asset(context, "pitch-loop.gpx")),
            script(context).store,
            alerts,
        )
    }
}
/**
 * Named by the debug manifest overlay for MatchService. Demo ports only when [DemoMode.requested];
 * otherwise the release ports, so a plain debug launch behaves like release.
 */
class DemoPortsFactory : WearPortsFactory {
    override fun create(context: Context): WearPorts {
        if (!DemoMode.requested) {
            DemoMode.current = null
            return DefaultWearPortsFactory().create(context)
        }
        AndroidLogger.i(TAG, "demo mode: demo ports")
        return DemoPorts.fromAssets(context, Haptics.of(context)).also { DemoMode.current = it }
    }
    private companion object { const val TAG = "Demo" }
}
/**
 * Plays the tour in the app: the script clock runs [SPEED] times faster than real time between
 * steps (one Core tick per frame, so the screens follow), and each step with a `do` other than
 * tick holds for [DWELL_MS] so its screen can be seen. The whole tour takes under 2 minutes.
 */
class DemoPlayer(private val service: MatchService, private val ports: DemoPorts, script: TourScript) {
    private val main = Handler(Looper.getMainLooper())
    private val runner = TourRunner(
        script, { service.controller }, ports,
        kickoff = {
            if (!service.startMatch() && service.controller.getState() == MatchState.Id.PRE_MATCH) {
                service.controller.onButton() // no foreground type granted: the demo runs in the visible app
            }
        },
        mismatch = { ports.log.w(TAG, it) },
    )
    private var running = false
    private val frame = object : Runnable {
        override fun run() {
            if (!running) return
            val t = runner.nextT()
            if (t == null) {
                runner.checkFinal()
                ports.log.i(TAG, "tour done")
                running = false
                return
            }
            var delay = FRAME_MS
            if (ports.time.scriptMs < t) {
                ports.time.advanceTo(minOf(t, ports.time.scriptMs + SPEED * FRAME_MS))
                service.intent { it.tick() }
            } else {
                val s = runner.step()
                if (s.doName != null && s.doName != "tick") delay = DWELL_MS
            }
            main.postDelayed(this, delay)
        }
    }
    fun start() { if (!running) { running = true; main.postDelayed(frame, DWELL_MS) } }
    fun stop() { running = false; main.removeCallbacks(frame) }
    private companion object {
        const val TAG = "Demo"
        const val FRAME_MS = 100L
        const val SPEED = 20L
        const val DWELL_MS = 1200L
    }
}
/**
 * Debug-only provider whose only job is to register the activity callbacks at process start:
 * it reads [DemoMode.EXTRA] from MainActivity's intent before MatchService is created, and once
 * MainActivity is started binds the service and plays the tour.
 */
class DemoLauncher : ContentProvider() {
    override fun onCreate(): Boolean {
        (context?.applicationContext as? Application)?.registerActivityLifecycleCallbacks(Callbacks)
        return true
    }
    private object Callbacks : Application.ActivityLifecycleCallbacks {
        private var player: DemoPlayer? = null
        private var bound: Pair<Activity, ServiceConnection>? = null
        override fun onActivityPreCreated(activity: Activity, savedInstanceState: Bundle?) {
            if (activity !is MainActivity) return
            if (activity.intent?.getStringExtra(DemoMode.EXTRA) == "1") DemoMode.requested = true
            DebugHalfLength.pending = activity.intent?.getStringExtra(DebugHalfLength.EXTRA)
        }
        override fun onActivityStarted(activity: Activity) {
            DebugHalfLength.apply(activity)
            if (activity !is MainActivity || !DemoMode.requested || !DemoMode.autoplay || bound != null) return
            val conn = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                    val s = (binder as MatchService.LocalBinder).service
                    val ports = DemoMode.current
                    if (ports == null) {
                        AndroidLogger.w("Demo", "MatchService was already running without demo ports; force-stop the app and relaunch")
                        return
                    }
                    if (player == null) player = DemoPlayer(s, ports, DemoPorts.script(activity)).also { it.start() }
                }
                override fun onServiceDisconnected(name: ComponentName?) { player?.stop(); player = null }
            }
            activity.bindService(Intent(activity, MatchService::class.java), conn, Context.BIND_AUTO_CREATE)
            bound = activity to conn
        }
        override fun onActivityDestroyed(activity: Activity) {
            val b = bound ?: return
            if (b.first !== activity) return
            player?.stop(); player = null
            activity.unbindService(b.second)
            bound = null
        }
        override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
        override fun onActivityResumed(activity: Activity) = Unit
        override fun onActivityPaused(activity: Activity) = Unit
        override fun onActivityStopped(activity: Activity) = Unit
        override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    }
    override fun query(uri: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?): Int = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?): Int = 0
}

/**
 * Debug-only Half Length switch for the host-driven emulator recovery phases (task 5.12):
 * `am start -n io.github.rrivaden.futbol/futbol.wear.MainActivity --es futbol.debug.halfLength 1`
 * sets Half Length 1 on PreMatch (the previous Half and ET Length are kept in a private
 * preference); `--es futbol.debug.halfLength restore` puts them back. Logged at I level.
 */
internal object DebugHalfLength {
    const val EXTRA = "futbol.debug.halfLength"
    private const val PREFS = "futbol_debug_half"
    @Volatile var pending: String? = null
    fun apply(activity: Activity) {
        val v = pending ?: return
        pending = null
        val app = activity.applicationContext
        val conn = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                val s = (binder as MatchService.LocalBinder).service
                set(app, s, v)
                app.unbindService(this)
            }
            override fun onServiceDisconnected(name: ComponentName?) = Unit
        }
        app.bindService(Intent(app, MatchService::class.java), conn, Context.BIND_AUTO_CREATE)
    }
    private fun set(app: Context, s: MatchService, v: String) {
        val p = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (s.controller.getState() != MatchState.Id.PRE_MATCH) {
            AndroidLogger.w("Debug", "half length $v ignored: not on PreMatch")
            return
        }
        if (v == "restore") {
            if (p.contains("halfLen")) {
                s.controller.applyHalfLength(p.getInt("halfLen", 45))
                s.controller.applyEtLength(p.getInt("etLen", 15))
                p.edit(commit = true) { clear() }
            }
            AndroidLogger.i("Debug", "half length restored to ${s.settings.halfLength()}")
            return
        }
        val n = v.toIntOrNull()
        if (n == null) { AndroidLogger.w("Debug", "half length '$v' is not a number"); return }
        if (!p.contains("halfLen")) {
            p.edit(commit = true) { putInt("halfLen", s.settings.halfLength()).putInt("etLen", s.settings.etLength()) }
        }
        val ok = s.controller.applyHalfLength(n)
        AndroidLogger.i("Debug", "half length ${s.settings.halfLength()} (set $n: $ok)")
    }
}
