package futbol.wear.shots
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.GpsQuality
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchFacts
import futbol.core.MatchState
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.Periods
import futbol.core.RecorderPort
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.core.present.OverlayEvents
import futbol.wear.ScreenState
import futbol.wear.StartGate
import futbol.wear.ui.EventLog
import futbol.wear.ui.WearActions
import futbol.wear.ui.WearView
import futbol.wear.ui.matchRecovered
import futbol.wear.ui.present
/**
 * Screenshot fixtures (task 5.7, phase 5 plan §4): a real MatchController over inert ports with a
 * hand-driven clock and settable metrics, driven to each state; [view] builds the WearView with
 * the production presenter. Fixed clock and metrics, so every image is deterministic.
 */
class ShotMatch(
    clockDown: Boolean = false,
    scoreOn: Boolean = true,
    knockout: Boolean = false,
    var metrics: MetricsSnapshot = OK_METRICS,
) : WearActions {
    var now = 1_000_000L
    private val values = mutableMapOf<String, Stored>(
        SettingsModel.KEY_CLOCK_DOWN to Stored.Bool(clockDown),
        SettingsModel.KEY_SCORE_ON to Stored.Bool(scoreOn),
        SettingsModel.KEY_HALF_LEN to Stored.Int(45),
        SettingsModel.KEY_KNOCKOUT to Stored.Bool(knockout),
    )
    private val store = object : KeyValueStore {
        override fun get(key: String): Stored? = values[key]
        override fun set(key: String, value: Stored): Boolean { values[key] = value; return true }
    }
    val settings = SettingsModel(store).also { it.load() }
    private val time = object : TimeSource {
        override fun nowMs() = now
        override fun epochMs() = now
    }
    val c = MatchController(
        object : RecorderPort {
            override fun create(spec: FieldSpec) = true
            override fun start() = Unit
            override fun stop() = Unit
            override fun addLap() = Unit
            override fun updateFacts(facts: MatchFacts) = Unit
            override fun save() = true
            override fun discard() = true
            override fun isRecording() = true
        },
        object : MetricsPort { override fun read() = metrics },
        object : GpsPort { override fun enable() = Unit; override fun disable() = Unit },
        object : AlertPort {
            override fun endOfHalf() = Unit
            override fun goalTick() = Unit
            override fun shootoutDecided() = Unit
            override fun sideline(on: Boolean) = Unit
        },
        time,
        settings,
        object : JournalPort {
            override fun append(entry: JournalEntry) = true
            override fun readAll(): List<JournalEntry>? = emptyList()
            override fun clear() = Unit
        },
        object : Logger {
            override fun e(tag: String, msg: String) = Unit
            override fun w(tag: String, msg: String) = Unit
            override fun i(tag: String, msg: String) = Unit
            override fun d(tag: String, msg: String) = Unit
        },
    )
    /** Moves the clock in one-second ticks, as MatchService's ticker does. */
    fun advance(ms: Long) {
        var left = ms
        while (left > 0) {
            val step = minOf(1_000L, left)
            now += step
            left -= step
            c.tick()
        }
    }
    fun minutes(m: Int) = advance(m * 60_000L)
    fun view(unsynced: Int = 0): WearView = present(c, settings, unsynced, EventLog())
    fun screen(unsynced: Int = 0) = ScreenState(1, view(unsynced), recovering = false, foreground = true)
    override fun intent(block: (MatchController) -> Unit) = block(c)
    override val gate: StartGate get() = error("gate not used in screenshots")
    override fun startMatch(): Boolean = true
    override fun requestPermissions() = Unit
    override fun finish() = Unit
    companion object {
        val OK_METRICS = MetricsSnapshot(
            elapsedTimeMs = 104 * 60_000L, distanceM = 2_345.0, hr = 152, avgHr = 141, maxHr = 178,
            speedMps = 3.4, maxSpeedMps = 7.9, calories = 312, gps = GpsQuality.OK, hrSensorOk = true,
        )
    }
}
/** Fixture builders: each returns a ShotMatch driven to the named situation. */
object Fixtures {
    fun preMatch(gps: GpsQuality, hrOk: Boolean?) =
        ShotMatch(metrics = MetricsSnapshot(gps = gps, hrSensorOk = hrOk, hr = if (hrOk == true) 72 else null))
    /** Playing the 1st half at 23:15 with a 1-0 score. */
    fun playing(clockDown: Boolean = false, scoreOn: Boolean = true, gps: GpsQuality = GpsQuality.OK) =
        ShotMatch(clockDown = clockDown, scoreOn = scoreOn, metrics = ShotMatch.OK_METRICS.copy(gps = gps)).apply {
            c.onButton()
            advance(23 * 60_000L + 15_000L)
            if (scoreOn) c.onGoal(true)
        }
    /** Playing the 1st half 2:30 into stoppage time. */
    fun stoppage() = ShotMatch().apply {
        c.onButton()
        c.onGoal(true); c.onGoal(false)
        advance(47 * 60_000L + 30_000L)
    }
    /** Paused (Sideline) at 30:00 of the 1st half, after 2 minutes on the sideline. */
    fun sideline() = playing().apply {
        advance(6 * 60_000L + 45_000L)
        c.onButton()
        advance(2 * 60_000L)
    }
    fun halfTime() = ShotMatch().apply {
        c.onButton(); c.onGoal(true)
        minutes(46)
        c.onEndHalfConfirmed()
        minutes(3)
    }
    /** Knockout draw after the 2nd half: FULL_TIME with the Full-Time Decision. */
    fun fullTime() = ShotMatch(knockout = true).apply {
        c.onButton(); c.onGoal(true)
        minutes(46); c.onEndHalfConfirmed()
        minutes(15); c.onButton()
        c.onGoal(false)
        minutes(46); c.onEndHalfConfirmed()
    }
    /** Knockout draw driven through Extra Time to the ET half-time Break. */
    fun etHalfTime() = fullTime().apply {
        c.onExtraTimeChosen()
        if (c.getState() == MatchState.Id.HALFTIME) { minutes(2); c.onButton() }
        minutes(16); c.onEndHalfConfirmed()
        minutes(1)
    }
    /** A level Shootout in sudden death: six Kicks a side, so one per side is hidden. */
    fun shootoutHidden() = fullTime().apply {
        c.onPenaltiesChosen()
        repeat(6) { i -> c.onKick(true, i != 2); c.onKick(false, i != 2) }
    }
    fun shootout(decided: Boolean) = fullTime().apply {
        c.onPenaltiesChosen()
        c.onKick(true, true); c.onKick(false, false)
        c.onKick(true, true); c.onKick(false, true)
        if (decided) {
            c.onKick(true, true); c.onKick(false, false)
            c.onKick(true, true)
        }
    }
    /** Summary after a shootout (totals, period pages and the shootout line). */
    fun summaryShootout() = shootout(decided = true).apply { c.onEndShootoutConfirmed() }
    /** Summary of a match stopped in the 2nd half. */
    fun summaryStopped() = ShotMatch().apply {
        c.onButton(); c.onGoal(true); c.onGoal(true)
        minutes(46); c.onEndHalfConfirmed()
        minutes(15); c.onButton()
        minutes(20); c.onButton(); c.onStopTapped()
    }
    fun saveMenu() = summaryStopped().apply { c.onButton() }
    fun ambient(scoreOn: Boolean) = playing(scoreOn = scoreOn)
    /** Every overlay event the Wear UI shows (banners, GOAL flash, each toast kind, Match recovered). */
    val overlays: List<Pair<String, OverlayEvents.Event>> = listOf(
        "endOfHalf_halfTime" to OverlayEvents.EndOfHalfBanner(Periods.EndKind.END_HALF_TIME, OverlayEvents.endTextId(Periods.EndKind.END_HALF_TIME), 45 * 60_000L),
        "endOfHalf_fullTime" to OverlayEvents.EndOfHalfBanner(Periods.EndKind.END_FULL_TIME, OverlayEvents.endTextId(Periods.EndKind.END_FULL_TIME), 45 * 60_000L),
        "decided" to OverlayEvents.DecidedBanner(true, "HomeWinsFormat", 4, 2),
        "goal_home" to OverlayEvents.GoalFlash(true, 2, 1),
        "goal_away" to OverlayEvents.GoalFlash(false, 2, 2),
        "recorderLost" to OverlayEvents.RecorderLostToast(),
        "saved" to OverlayEvents.saveResult(true),
        "saveFailed" to OverlayEvents.saveResult(false),
        "discardFailed" to OverlayEvents.discardFailed(),
        "cantStart" to OverlayEvents.cantStart(),
        "noGoals" to OverlayEvents.noGoals(),
        "noKicks" to OverlayEvents.noKicks(),
        "notSaved" to OverlayEvents.notSaved(),
        "permissionsNeeded" to OverlayEvents.Toast("PermissionsNeeded", OverlayEvents.ToastKind.ERROR),
        "healthAccessNeeded" to OverlayEvents.Toast("HealthAccessNeeded", OverlayEvents.ToastKind.ERROR),
        "anotherWorkout" to OverlayEvents.Toast("AnotherWorkout", OverlayEvents.ToastKind.ERROR),
        "matchRecovered" to matchRecovered(),
    )
    fun check(m: ShotMatch, st: MatchState.Id) = check(m.c.getState() == st) { "fixture in ${m.c.getState()}, expected $st" }
}
