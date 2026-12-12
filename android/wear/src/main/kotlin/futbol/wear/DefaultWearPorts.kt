package futbol.wear

import android.content.Context
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchFacts
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.wear.journal.FileJournal
import futbol.wear.journal.SampleLog
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.DeltaDataType
import androidx.health.services.client.data.ExerciseType
import androidx.health.services.client.data.WarmUpConfig
import futbol.core.record.HrSample
import futbol.wear.health.ExerciseGateway
import futbol.wear.health.HealthServicesGateway
import futbol.wear.health.HrState
import futbol.wear.health.HsMetrics
import futbol.wear.health.HsRecorder
import futbol.wear.health.HsUpdate
import futbol.wear.health.HsUpdates
import futbol.wear.health.LocationState
import futbol.wear.health.RouteGate
import futbol.wear.health.Valid
import futbol.wear.health.Tracked
import futbol.wear.perm.Granted
import futbol.wear.recovery.ExerciseRecovery
import futbol.wear.platform.Haptics
import futbol.wear.platform.PrefsStore
import futbol.wear.sync.Outbox
import java.time.Instant
import java.io.File
import futbol.wear.platform.AndroidLogger
import futbol.wear.platform.AndroidTime
import futbol.wear.platform.MainThread

/**
 * Release port set. The recorder is [HsRecorder] (task 5.3) over the process-wide Health
 * Services gateway and the gate cache; it refuses [RecorderPort.create] until MatchService
 * calls [HsRecorder.bind] with the controller, so an unbound recorder still shows "Can't start".
 * Metrics are [HsMetrics], GPS is [RouteGate], alerts [Haptics], the store [PrefsStore].
 */
class DefaultWearPortsFactory : WearPortsFactory {
    override fun create(context: Context): WearPorts {
        val gateway = HealthServicesGateway.of(context)
        val ports = DefaultWearPorts(
            context = context,
            gateway = gateway,
            alerts = Haptics.of(context),
            store = PrefsStore.of(context, AndroidLogger),
            prepare = { gps, hr -> prepareExercise(gateway, gps, hr) },
        )
        // Same update stream feeds the recorder's metrics and the route gate (one callback per client).
        gateway.extraUpdates = { u ->
            val boot = Instant.now().minusMillis(SystemClock.elapsedRealtime())
            ports.onUpdate(HsUpdates.from(u, boot))
        }
        gateway.extraAvailability = { type, a ->
            when (type) {
                DataType.LOCATION -> HsUpdates.location(a)?.let(ports::onLocation)
                DataType.HEART_RATE_BPM -> HsUpdates.hr(a)?.let(ports::onHr)
                else -> Unit
            }
        }
        return ports
    }
    private fun prepareExercise(gateway: HealthServicesGateway, gps: Boolean, hr: Boolean) {
        val types = buildSet<DeltaDataType<*, *>> {
            if (gps) add(DataType.LOCATION)
            if (hr) add(DataType.HEART_RATE_BPM)
        }
        if (types.isEmpty()) return
        gateway.exerciseClient.prepareExerciseAsync(WarmUpConfig(ExerciseType.SOCCER, types))
    }
}
/**
 * The wired release port set; also built by tests with a fake [ExerciseGateway]. The owner feeds
 * Health Services values through [onUpdate], [onLocation] and [onHr] on the main thread.
 */
class DefaultWearPorts(
    context: Context,
    gateway: ExerciseGateway,
    override val alerts: AlertPort,
    override val store: KeyValueStore,
    prepare: (gps: Boolean, hr: Boolean) -> Unit = { _, _ -> },
    cache: GateCache = GateCache.shared,
    override val time: TimeSource = AndroidTime,
    override val log: Logger = AndroidLogger,
) : WearPorts {
    private val main = Handler(Looper.getMainLooper())
    override val samples: SampleLog = SampleLog(context.filesDir, log, time::nowMs)
    override val journal: JournalPort = FileJournal(context.filesDir, log, onKickoff = { samples.clear() })
    private val hsMetrics = HsMetrics(time, log)
    private val routeGate = RouteGate(
        prepare = prepare,
        owned = { hsRecorder.ownsExercise },
        sink = { samples.addRoute(it) },
        log = log,
    )
    private val hsRecorder: HsRecorder = HsRecorder(
        gateway = gateway,
        cache = cache,
        outbox = Outbox(File(context.filesDir, Outbox.DIR), log),
        time = time,
        log = log,
        postMain = { r -> main.post(r) },
        onConfigured = { types ->
            val native = DataType.SPEED in types || DataType.SPEED_STATS in types
            hsMetrics.configure(native)
            routeGate.configure(native)
        },
        onStarted = { first ->
            if (first) hsMetrics.markStarted()
            if (routeGate.wanted) routeGate.enable()
        },
    )
    override val recorder: RecorderPort get() = hsRecorder
    override val metrics: MetricsPort get() = hsMetrics
    override val gps: GpsPort get() = routeGate
    override val exercise: ExerciseRecovery = object : ExerciseRecovery {
        override suspend fun tracked(): Tracked = gateway.trackedStatus()
        override fun adopt() {
            gateway.attach()
            hsRecorder.adoptOwnedExercise()
        }
        override fun endOrphan() {
            try {
                gateway.end { err -> if (err != null) log.w(TAG, "orphan end failed (${err.javaClass.simpleName})") }
            } catch (t: Throwable) {
                log.w(TAG, "orphan end failed (${t.javaClass.simpleName})")
            }
        }
    }
    override fun warmUp(granted: Granted) {
        if (hsRecorder.ownsExercise) return
        routeGate.warmUp(gps = granted.fineLocation, hr = granted.heartRate)
    }
    fun onUpdate(u: HsUpdate) {
        hsMetrics.onUpdate(u)
        routeGate.onUpdate(u)
        for (s in u.hrSamples) Valid.hr(s)?.let { samples.addHr(HrSample(time.epochMs(), it)) }
    }
    fun onLocation(s: LocationState) = hsMetrics.onLocation(s)
    private companion object { const val TAG = "WearPorts" }
    fun onHr(s: HrState) = hsMetrics.onHr(s)
}
internal object StubRecorder : RecorderPort {
    override fun create(spec: FieldSpec): Boolean { MainThread.check("RecorderPort.create"); return false }
    override fun start() = MainThread.check("RecorderPort.start")
    override fun stop() = MainThread.check("RecorderPort.stop")
    override fun addLap() = MainThread.check("RecorderPort.addLap")
    override fun updateFacts(facts: MatchFacts) = MainThread.check("RecorderPort.updateFacts")
    override fun save(): Boolean { MainThread.check("RecorderPort.save"); return true }
    override fun discard(): Boolean { MainThread.check("RecorderPort.discard"); return true }
    override fun isRecording(): Boolean = false
}

internal object StubMetrics : MetricsPort {
    override fun read(): MetricsSnapshot { MainThread.check("MetricsPort.read"); return MetricsSnapshot() }
}

internal object StubGps : GpsPort {
    override fun enable() = MainThread.check("GpsPort.enable")
    override fun disable() = MainThread.check("GpsPort.disable")
}

internal object StubAlerts : AlertPort {
    override fun endOfHalf() = MainThread.check("AlertPort.endOfHalf")
    override fun goalTick() = MainThread.check("AlertPort.goalTick")
    override fun shootoutDecided() = MainThread.check("AlertPort.shootoutDecided")
    override fun sideline(on: Boolean) = MainThread.check("AlertPort.sideline")
}

internal class MemoryStore : KeyValueStore {
    private val m = HashMap<String, Stored>()
    override fun get(key: String): Stored? { MainThread.check("KeyValueStore.get"); return m[key] }
    override fun set(key: String, value: Stored): Boolean { MainThread.check("KeyValueStore.set"); m[key] = value; return true }
}

internal class MemoryJournal : JournalPort {
    private val entries = ArrayList<JournalEntry>()
    override fun append(entry: JournalEntry): Boolean { MainThread.check("JournalPort.append"); entries += entry; return true }
    override fun readAll(): List<JournalEntry>? { MainThread.check("JournalPort.readAll"); return entries.toList() }
    override fun clear() { MainThread.check("JournalPort.clear"); entries.clear() }
}
