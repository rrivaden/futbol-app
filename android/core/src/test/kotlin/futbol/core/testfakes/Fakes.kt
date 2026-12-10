package futbol.core.testfakes

import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.GpsQuality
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

// Test fakes for the Core ports, ported from garmin/test/Fakes.mc. Typical wiring:
//   val time = FakeTime(0)
//   val rec = FakeRecorder(time)
//   val met = FakeMetrics(rec)
// FakeMetrics.read() reports the recorder's session timer, which advances with FakeTime only
// while the recorder is started, and elapsedTimeMs counted from create().
// Differences from Garmin: the recorder fields are one MatchFacts (updateFacts); `facts`,
// `factsAtLapClose` and `updateFactsCount` replace the per-field values, `closedLaps`,
// `closedLapTimes` and `refreshCount`. The H-latch device model (`deviceLaps`,
// `externalLapClose`) is Garmin-only and not ported.

/** Manually advanced monotonic clock; the wall clock moves with it from [epochAtStartMs]. */
class FakeTime(startMs: Long = 0L, private val epochAtStartMs: Long = DEFAULT_EPOCH_MS) : TimeSource {
    var now: Long = startMs
    private val startMs = startMs

    override fun nowMs(): Long = now
    override fun epochMs(): Long = epochAtStartMs + (now - startMs)

    fun advance(ms: Long) {
        now += ms
    }

    companion object {
        /** 2023-11-14T22:13:20Z. */
        const val DEFAULT_EPOCH_MS = 1_700_000_000_000L
    }
}

/**
 * Recorder fake: lifecycle call log, started flag, session timer accounting, facts history
 * and configurable create/save/discard failure.
 */
class FakeRecorder(private val time: FakeTime) : RecorderPort {
    // Configurable failures: the call is logged, returns false and changes nothing.
    var failCreate = false
    var failSave = false
    var failDiscard = false
    /** One-shot failure (vector `do: recorderFails`): the next create, save or discard returns false. */
    var failNext = false

    private fun takeFailNext(): Boolean {
        val f = failNext
        failNext = false
        return f
    }

    /** Lifecycle calls in order: "create", "start", "stop", "addLap", "save", "discard". */
    val calls = mutableListOf<String>()
    var started = false
        private set
    var recording = false
        private set
    var saved = false
        private set
    var discarded = false
        private set
    var createdFields: FieldSpec? = null
        private set

    /** Last facts passed to updateFacts (null until set). Not logged in [calls]. */
    var facts: MatchFacts? = null
        private set

    /** Number of updateFacts calls. */
    var updateFactsCount = 0
        private set

    /** The current [facts] at each lap close: every addLap() and a successful save(). */
    val factsAtLapClose = mutableListOf<MatchFacts?>()

    private var timerAccumMs = 0L
    private var startedAtMs = 0L
    /** `nowMs` of the first create(); recovery sets it from the kickoff entry's t (design Ports). */
    var createdAtMs: Long? = null

    override fun create(spec: FieldSpec): Boolean {
        calls.add("create")
        if (takeFailNext() || failCreate) return false
        createdFields = spec
        recording = true
        started = false
        saved = false
        discarded = false
        timerAccumMs = 0L
        createdAtMs = time.nowMs()
        return true
    }

    override fun start() {
        calls.add("start")
        if (recording && !started) {
            started = true
            startedAtMs = time.nowMs()
        }
    }

    override fun stop() {
        calls.add("stop")
        stopTimer()
    }

    override fun addLap() {
        calls.add("addLap")
        factsAtLapClose.add(facts)
    }

    override fun updateFacts(facts: MatchFacts) {
        updateFactsCount++
        this.facts = facts
    }

    override fun save(): Boolean {
        calls.add("save")
        if (takeFailNext() || failSave || !recording) return false
        stopTimer()
        factsAtLapClose.add(facts)
        recording = false
        saved = true
        return true
    }

    override fun discard(): Boolean {
        calls.add("discard")
        if (takeFailNext() || failDiscard || !recording) return false
        stopTimer()
        recording = false
        discarded = true
        return true
    }

    override fun isRecording(): Boolean = recording

    /** Session timer: advances only while started. */
    fun timerMs(): Long = if (started) timerAccumMs + (time.nowMs() - startedAtMs) else timerAccumMs

    /** Time since create(), null before any session. */
    fun elapsedMs(): Long? = createdAtMs?.let { time.nowMs() - it }

    /** Number of times [name] appears in the call log. */
    fun count(name: String): Int = calls.count { it == name }

    private fun stopTimer() {
        if (started) {
            timerAccumMs += time.nowMs() - startedAtMs
            started = false
        }
    }
}

/**
 * Metrics fake. timerTimeMs/elapsedTimeMs come from the linked [FakeRecorder]; every other
 * field is set by the test. [nullInfo] gives a snapshot with every nullable field null.
 */
class FakeMetrics(private val rec: FakeRecorder) : MetricsPort {
    var nullInfo = false
    var distanceM: Double? = null
    var hr: Int? = null
    var avgHr: Int? = null
    var maxHr: Int? = null
    var speedMps: Double? = null
    var maxSpeedMps: Double? = null
    var calories: Int? = null
    var gps: GpsQuality = GpsQuality.NONE
    var hrSensorOk: Boolean? = null

    /** Number of read() calls. */
    var readCount = 0
        private set

    override fun read(): MetricsSnapshot {
        readCount++
        if (nullInfo) return MetricsSnapshot()
        return MetricsSnapshot(
            timerTimeMs = rec.timerMs(),
            elapsedTimeMs = rec.elapsedMs(),
            distanceM = distanceM,
            hr = hr,
            avgHr = avgHr,
            maxHr = maxHr,
            speedMps = speedMps,
            maxSpeedMps = maxSpeedMps,
            calories = calories,
            gps = gps,
            hrSensorOk = hrSensorOk,
        )
    }
}

/** GPS fake: enabled flag plus call counts. */
class FakeGps : GpsPort {
    var enabled = false
        private set
    var enableCalls = 0
        private set
    var disableCalls = 0
        private set

    override fun enable() {
        enableCalls++
        enabled = true
    }

    override fun disable() {
        disableCalls++
        enabled = false
    }
}

/** Alert fake: a count per cue. */
class FakeAlerts : AlertPort {
    var endOfHalfCount = 0
        private set
    var goalTickCount = 0
        private set
    var shootoutDecidedCount = 0
        private set
    var sidelineOnCount = 0
        private set
    var sidelineOffCount = 0
        private set

    override fun endOfHalf() {
        endOfHalfCount++
    }

    override fun goalTick() {
        goalTickCount++
    }

    override fun shootoutDecided() {
        shootoutDecidedCount++
    }

    override fun sideline(on: Boolean) {
        if (on) sidelineOnCount++ else sidelineOffCount++
    }
}

/**
 * In-memory store (Garmin `MemoryStore`). [failWrites] makes set() return false without
 * storing; [throwOnRead] makes get() throw, as a broken platform store would (the Core must
 * treat it as absent). Tests may seed [data] directly, e.g. with wrong-type values.
 */
class FakeStore : KeyValueStore {
    var failWrites = false
    var throwOnRead = false
    var writeCount = 0
        private set
    val data = mutableMapOf<String, Stored>()

    override fun get(key: String): Stored? {
        if (throwOnRead) throw IllegalStateException("FakeStore read failure: $key")
        return data[key]
    }

    override fun set(key: String, value: Stored): Boolean {
        writeCount++
        if (failWrites) return false
        data[key] = value
        return true
    }
}

/** In-memory journal. [failAppend] makes append() return false; [unreadable] makes readAll() null. */
class FakeJournal : JournalPort {
    var failAppend = false
    /** The next append returns false, once (vector do `journalFails`). */
    var failNext = false
    var unreadable = false
    val entries = mutableListOf<JournalEntry>()
    var appendCount = 0
        private set
    var clearCount = 0
        private set

    override fun append(entry: JournalEntry): Boolean {
        appendCount++
        if (failNext) {
            failNext = false
            return false
        }
        if (failAppend) return false
        entries.add(entry)
        return true
    }

    override fun readAll(): List<JournalEntry>? = if (unreadable) null else entries.toList()

    override fun clear() {
        clearCount++
        entries.clear()
    }
}

/** Logger fake: keeps every line as "<level>/<tag>: <msg>". */
class FakeLogger : Logger {
    val lines = mutableListOf<String>()

    override fun e(tag: String, msg: String) {
        lines.add("E/$tag: $msg")
    }

    override fun w(tag: String, msg: String) {
        lines.add("W/$tag: $msg")
    }

    override fun i(tag: String, msg: String) {
        lines.add("I/$tag: $msg")
    }

    override fun d(tag: String, msg: String) {
        lines.add("D/$tag: $msg")
    }

    /** Number of lines at [level] ('E', 'W', 'I' or 'D'). */
    fun count(level: Char): Int = lines.count { it.startsWith("$level/") }
}
