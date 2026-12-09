package futbol.core.testfakes

import futbol.core.MatchController
import futbol.core.SettingsModel

/**
 * A [MatchController] wired to the fakes, as the Garmin test rigs (`ScoreRig`, `P1Rig`, ...) do:
 * FakeTime at [startMs], loaded settings on an empty store, update and state-change counters.
 * [scoreOn] null keeps the default setting.
 */
class ControllerRig(scoreOn: Boolean? = null, startMs: Long = 1000L) {
    val time = FakeTime(startMs)
    val rec = FakeRecorder(time)
    val met = FakeMetrics(rec)
    val gps = FakeGps()
    val alr = FakeAlerts()
    val store = FakeStore()
    val settings = SettingsModel(store).also { it.load() }
    val journal = FakeJournal()
    val logger = FakeLogger()
    val ctl: MatchController
    var updates = 0
        private set
    var stateChanges = 0
        private set

    init {
        if (scoreOn != null) settings.setScoreEnabled(scoreOn)
        ctl = MatchController(rec, met, gps, alr, time, settings, journal, logger)
        ctl.setOnUpdate { updates++ }
        ctl.setOnStateChange { stateChanges++ }
    }

    /** Lifecycle calls, fact updates and goal ticks so far, for "nothing happened" checks. */
    fun mark(): List<Int> = listOf(rec.calls.size, rec.updateFactsCount, alr.goalTickCount)

    fun unchangedSince(m: List<Int>): Boolean = mark() == m

    /** Advances time by [ms] in 1 s ticks (plus a final partial step), ticking after each. */
    fun run(ms: Long) {
        var left = ms
        while (left > 0) {
            val step = if (left >= 1000L) 1000L else left
            time.advance(step)
            ctl.tick()
            left -= step
        }
    }
}
