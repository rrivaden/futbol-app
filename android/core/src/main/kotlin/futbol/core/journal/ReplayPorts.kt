package futbol.core.journal

import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.MatchFacts
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.TimeSource

// Ports used while MatchController.restore replays the Match_Journal (design "Match_Journal and
// recovery", "Replay"): replay never creates a second platform exercise, never vibrates, never
// moves the GPS and never appends to the journal again.

/**
 * A [TimeSource] whose delegate can be switched. The controller builds its [futbol.core.MatchClock]s
 * and [futbol.core.PeriodStatsAccumulator] on this source once; replay points it at a
 * [ReplayTime] and then back at the live source, so the clocks keep their `TimeSource`.
 */
class SwitchableTimeSource(var delegate: TimeSource) : TimeSource {
    override fun nowMs(): Long = delegate.nowMs()
    override fun epochMs(): Long = delegate.epochMs()
}

/** Replay time: [now] is set from each entry's `t`; the wall clock follows the kickoff `epochMs`. */
class ReplayTime : TimeSource {
    var now = 0L
    private var refNow = 0L
    private var refEpoch = 0L

    /** Anchors the wall clock: [epochMs] at monotonic [atNow]. */
    fun anchor(atNow: Long, epochMs: Long) {
        refNow = atNow
        refEpoch = epochMs
    }

    override fun nowMs(): Long = now
    override fun epochMs(): Long = refEpoch + (now - refNow)
}

/** Replay metrics: returns the entry's `m`. */
class ReplayMetrics : MetricsPort {
    var m = MetricsSnapshot()
    override fun read(): MetricsSnapshot = m
}

/** Recorder that does nothing; create, save and discard succeed. */
object InertRecorder : RecorderPort {
    override fun create(spec: FieldSpec): Boolean = true
    override fun start() {}
    override fun stop() {}
    override fun addLap() {}
    override fun updateFacts(facts: MatchFacts) {}
    override fun save(): Boolean = true
    override fun discard(): Boolean = true
    override fun isRecording(): Boolean = true
}

object InertGps : GpsPort {
    override fun enable() {}
    override fun disable() {}
}

object InertAlerts : AlertPort {
    override fun endOfHalf() {}
    override fun goalTick() {}
    override fun shootoutDecided() {}
    override fun sideline(on: Boolean) {}
}

object InertJournal : JournalPort {
    override fun append(entry: JournalEntry): Boolean = true
    override fun readAll(): List<JournalEntry>? = emptyList()
    override fun clear() {}
}
