package futbol.core

import futbol.core.journal.JournalEntry

// Core ports (design "Ports"; Garmin source/core/Ports.mc and Log.mc). Platform adapters in
// :wear and the test fakes implement them. The Core calls them only on the main thread
// (design "Threading and the tick"). No Android types appear here.

/** Monotonic and wall clocks. */
interface TimeSource {
    /** Monotonic ms, includes sleep, survives process death until reboot (elapsedRealtime). */
    fun nowMs(): Long

    /** Wall clock ms, only for Match_Record timestamps. */
    fun epochMs(): Long
}

/** Activity metrics source (Health Services and location on Wear OS). */
interface MetricsPort {
    fun read(): MetricsSnapshot
}

/**
 * Workout session recorder. [updateFacts] replaces the Garmin `setLapFields`, `refreshLive`,
 * `setSessionFields` and `setKnockoutFields`; the Core calls it at the same moments, so the
 * facts at save equal the Garmin FIT field values.
 */
interface RecorderPort {
    /** Creates the session for this spec; false on failure. */
    fun create(spec: FieldSpec): Boolean
    fun start()
    fun stop()
    fun addLap()
    fun updateFacts(facts: MatchFacts)

    /** False on failure. */
    fun save(): Boolean

    /** False on failure. */
    fun discard(): Boolean
    fun isRecording(): Boolean
}

/** Route gate and location on/off. */
interface GpsPort {
    fun enable()
    fun disable()
}

/** Haptic (and tone) cues. */
interface AlertPort {
    fun endOfHalf()
    fun goalTick()

    /** The Shootout became decided. */
    fun shootoutDecided()

    /** Sideline switch: on = Playing to Sideline, off = Sideline back On pitch. */
    fun sideline(on: Boolean)
}

/**
 * Settings storage. A value of the wrong type loads as the default (the Core's rule, not the
 * store's). An adapter whose read throws returns null (absent).
 */
interface KeyValueStore {
    fun get(key: String): Stored?

    /** False on failure. */
    fun set(key: String, value: Stored): Boolean
}

/** Match_Journal storage (design "Match_Journal and recovery"). */
interface JournalPort {
    /** False on failure. */
    fun append(entry: JournalEntry): Boolean

    /** All entries in order, or null when the journal cannot be read. */
    fun readAll(): List<JournalEntry>?
    fun clear()
}

/** Log lines "<level>/<tag>: <msg>"; adapters map to android.util.Log. */
interface Logger {
    fun e(tag: String, msg: String)
    fun w(tag: String, msg: String)
    fun i(tag: String, msg: String)
    fun d(tag: String, msg: String)
}
