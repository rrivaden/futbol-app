package futbol.wear.health
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.ExerciseEndReason
import futbol.core.FieldSpec
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchFacts
import futbol.core.RecorderPort
import futbol.core.TimeSource
import futbol.core.record.HrSample
import futbol.core.record.MatchRecordBuilder
import futbol.core.record.MatchRecordCodec
import futbol.core.record.RoutePoint
import futbol.wear.GateCache
import futbol.wear.perm.DataTypes
import futbol.wear.perm.Granted
import futbol.wear.platform.MainThread
import futbol.wear.recovery.MatchIds
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
/** What [HsRecorder] needs from the Match to name and build its Match_Record. */
interface RecordSource {
    /** Kickoff wall clock of the current Match (the Core's first journal entry), null in PreMatch. */
    fun kickoffEpochMs(): Long?
    /** The Match_Record bytes for [id], or null when the read model is incomplete. */
    fun record(id: String): ByteArray?
}
/** [RecordSource] over the controller's read model plus the sample log (task 5.9 supplies the samples). */
class ControllerRecordSource(
    private val c: MatchController,
    private val appVersion: String?,
    private val route: () -> List<RoutePoint> = { emptyList() },
    private val hr: () -> List<HrSample> = { emptyList() },
    private val speeds: () -> List<MatchRecordBuilder.SpeedSample>? = { null },
) : RecordSource {
    override fun kickoffEpochMs(): Long? = c.kickoffEpochMs()
    override fun record(id: String): ByteArray? {
        val input = MatchRecordBuilder.Input.from(c, id, "wear", appVersion) ?: return null
        return MatchRecordCodec.encode(MatchRecordBuilder.build(input, route(), hr(), speeds()))
    }
}
/**
 * `RecorderPort` over Health Services (design "Wear components", `HsRecorder` row; phase 5 plan
 * §3 RecorderPort row, findings 1, 5, 7, 8).
 *
 * - [create] is synchronous: `ExerciseConfig` from `DataTypes.forConfig` over the capabilities and
 *   permissions cached by the last `StartGate.check()`, GPS only with FINE location and LOCATION.
 *   False (→ "Can't start") on an API error, or when the gate had no capabilities (W).
 * - First [start] `startExerciseAsync`, later ones `resumeExerciseAsync`; a failed future posts
 *   `onRecorderLost()` to main (W). [stop] pauses, [addLap] marks a lap.
 * - [save] never waits on a future: it writes the record to the outbox as `pending` (promoting a
 *   `held` copy of the same Match id); that write is the only step that can fail. Then, only
 *   while it owns an exercise, it sets the own-end flag and ends the exercise fire-and-forget.
 * - The exercise-ended callback is ignored after an own end; any other end logs its
 *   `ExerciseEndReason`, posts `onRecorderLost()` and writes a `held` copy.
 *
 * Core calls are on main; gateway results arrive on any thread and go through [postMain].
 */
class HsRecorder(
    private val gateway: ExerciseGateway,
    private val cache: GateCache,
    private val outbox: Outbox,
    private val time: TimeSource,
    private val log: Logger,
    /** After a successful [create], with the configured data types (metrics and route gate setup). */
    private val onConfigured: (Set<DataType<*, *>>) -> Unit = {},
    /** After [start] took ownership of the exercise; `first` for the Match's first start. */
    private val onStarted: (first: Boolean) -> Unit = {},
    private val postMain: (() -> Unit) -> Unit,
) : RecorderPort {
    private var source: RecordSource? = null
    private var lostSink: (() -> Unit)? = null
    /** Set by MatchService once the controller exists (the ports are built before it). */
    fun bind(source: RecordSource, onRecorderLost: () -> Unit) {
        this.source = source
        this.lostSink = onRecorderLost
    }
    private var configured = false
    private var started = false
    /** True from a successful start request until the exercise ends (ours or the platform's). */
    var ownsExercise = false
        private set
    /**
     * Own-end flag as a count: exercise ends we asked for whose ended callback has not arrived.
     * Not reset by [create], so a late callback of the previous Match never reads as a loss.
     */
    private var ownEnds = 0
    private var paused = false
    private var lastFacts: MatchFacts? = null
    /** Monotonic time of the first successful start(), for `HsMetrics.elapsedTimeMs`. */
    var startedAtMs: Long? = null
        private set
    /** Wall clock at the first start(): the Match id source when the Core has no kickoff epoch. */
    private var startedAtEpochMs: Long? = null
    /** Facts last pushed by the Core, for the record and the ongoing status. */
    fun facts(): MatchFacts? = lastFacts
    init {
        gateway.onEnded = { reason -> postMain { onEnded(reason) } }
    }
    override fun create(spec: FieldSpec): Boolean {
        MainThread.check("RecorderPort.create")
        reset()
        if (source == null) {
            log.e(TAG, "not bound to a Match, can't start")
            return false
        }
        val supported: Set<DataType<*, *>> = cache.supported ?: run {
            log.w(TAG, "no capabilities from the gate, can't start")
            return false
        }
        val g: Granted = cache.granted ?: run {
            log.w(TAG, "no permission snapshot from the gate, can't start")
            return false
        }
        val types = DataTypes.forConfig(supported, g)
        if (types.isEmpty()) {
            log.e(TAG, "empty data-type set after the gate passed")
            return false
        }
        return try {
            gateway.configure(types, DataTypes.gpsEnabled(types, g))
            configured = true
            onConfigured(types)
            true
        } catch (t: Throwable) {
            log.e(TAG, "exercise config failed (${t.javaClass.simpleName})")
            false
        }
    }
    override fun start() {
        MainThread.check("RecorderPort.start")
        if (!configured) return
        val first = !started
        if (first) {
            started = true
            startedAtMs = time.nowMs()
            startedAtEpochMs = time.epochMs()
        } else if (!ownsExercise) {
            return // lost: the Core rejects Resume, nothing to resume
        }
        ownsExercise = true
        paused = false
        onStarted(first)
        val what = if (first) "start" else "resume"
        try {
            val done: (Throwable?) -> Unit = { err -> if (err != null) postMain { onStartFailed(what, err) } }
            if (first) gateway.start(done) else gateway.resume(done)
        } catch (t: Throwable) {
            postMain { onStartFailed(what, t) }
        }
    }
    override fun stop() {
        MainThread.check("RecorderPort.stop")
        if (!ownsExercise) return
        paused = true
        fire("pause") { gateway.pause(it) }
    }
    override fun addLap() {
        MainThread.check("RecorderPort.addLap")
        if (!ownsExercise) return
        fire("lap") { gateway.markLap(it) }
    }
    override fun updateFacts(facts: MatchFacts) {
        MainThread.check("RecorderPort.updateFacts")
        lastFacts = facts
    }
    override fun save(): Boolean {
        MainThread.check("RecorderPort.save")
        if (!finalizeRecord()) return false
        endOwnExercise()
        return true
    }
    override fun discard(): Boolean {
        MainThread.check("RecorderPort.discard")
        val id = matchId()
        if (id != null && !outbox.deleteHeld(id)) return false
        endOwnExercise()
        reset()
        return true
    }
    override fun isRecording(): Boolean = ownsExercise && !paused
    /** Recovery (task 5.9) found our exercise still running: adopt it without create/start. */
    fun adoptOwnedExercise() {
        configured = true
        started = true
        ownsExercise = true
    }
    /** The Match id: from the kickoff epoch, else the first start() epoch. */
    fun matchId(): String? = (source?.kickoffEpochMs() ?: startedAtEpochMs)?.let { MatchIds.fromKickoff(it) }
    /** The private finalize step: the record into the outbox as `pending`; idempotent per Match id. */
    private fun finalizeRecord(): Boolean {
        val id = matchId() ?: run { log.e(TAG, "save without a Match id"); return false }
        val bytes = source?.record(id) ?: run { log.e(TAG, "save without a record"); return false }
        if (!outbox.write(id, bytes, OutboxState.PENDING)) {
            log.e(TAG, "outbox write failed at save")
            return false
        }
        return true
    }
    private fun endOwnExercise() {
        if (!ownsExercise) return // after LOST or a recovered STOPPED: nothing to end, not a failure
        ownsExercise = false
        ownEnds++
        val failed: (Throwable) -> Unit = { t ->
            log.w(TAG, "end exercise failed (${t.javaClass.simpleName}), orphan cleanup later")
            if (ownEnds > 0) ownEnds-- // no ended callback will come for it
        }
        try {
            gateway.end { err -> if (err != null) postMain { failed(err) } }
        } catch (t: Throwable) {
            failed(t)
        }
    }
    /** The exercise reached an ended state (`ExerciseEndReason` [reason]); main thread. */
    fun onEnded(reason: Int) {
        MainThread.check("HsRecorder.onEnded")
        if (ownEnds > 0) {
            ownEnds--
            log.d(TAG, "own exercise end, reason $reason")
            return
        }
        if (!ownsExercise) {
            log.d(TAG, "exercise end with none owned, reason $reason")
            return
        }
        log.w(TAG, "exercise ended by the platform, reason $reason (${endReasonName(reason)})")
        lost()
    }
    /** Name of an `ExerciseEndReason` value for the log (task 5.12 greps it). */
    private fun endReasonName(reason: Int): String = when (reason) {
        ExerciseEndReason.AUTO_END_PERMISSION_LOST -> "AUTO_END_PERMISSION_LOST"
        ExerciseEndReason.AUTO_END_PAUSE_EXPIRED -> "AUTO_END_PAUSE_EXPIRED"
        ExerciseEndReason.AUTO_END_MISSING_LISTENER -> "AUTO_END_MISSING_LISTENER"
        ExerciseEndReason.AUTO_END_SUPERSEDED -> "AUTO_END_SUPERSEDED"
        ExerciseEndReason.AUTO_END_PREPARE_EXPIRED -> "AUTO_END_PREPARE_EXPIRED"
        ExerciseEndReason.USER_END -> "USER_END"
        else -> "UNKNOWN"
    }
    private fun onStartFailed(what: String, err: Throwable) {
        if (!ownsExercise) return
        log.w(TAG, "$what failed (${err.javaClass.simpleName})")
        lost()
    }
    /** `onRecorderLost()` on the Core, then a `held` copy so a kill in Summary loses nothing. */
    private fun lost() {
        ownsExercise = false
        paused = false
        lostSink?.invoke()
        val id = matchId() ?: return
        val bytes = source?.record(id) ?: return
        if (outbox.write(id, bytes, OutboxState.HELD)) log.i(TAG, "held record written") else log.w(TAG, "held copy not written")
    }
    private fun fire(what: String, call: ((Throwable?) -> Unit) -> Unit) {
        try {
            call { err -> if (err != null) postMain { log.w(TAG, "$what failed (${err.javaClass.simpleName})") } }
        } catch (t: Throwable) {
            log.w(TAG, "$what failed (${t.javaClass.simpleName})")
        }
    }
    private fun reset() {
        configured = false
        started = false
        ownsExercise = false
        paused = false
        lastFacts = null
        startedAtMs = null
        startedAtEpochMs = null
    }
    companion object {
        private const val TAG = "HsRecorder"
    }
}
