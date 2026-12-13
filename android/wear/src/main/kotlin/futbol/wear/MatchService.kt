package futbol.wear

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Binder
import android.os.IBinder
import androidx.core.app.ServiceCompat
import androidx.lifecycle.LifecycleService
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.wear.health.ControllerRecordSource
import futbol.wear.health.HsRecorder
import futbol.wear.hooks.RecoveryHost
import futbol.wear.recovery.RecoveryCoordinator
import futbol.wear.recovery.RecoveryNotice
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import futbol.wear.sync.DataLayerPort
import futbol.wear.sync.DataLayerSync
import futbol.wear.sync.Outbox
import futbol.wear.live.LivePort
import futbol.wear.live.LiveSender
import futbol.wear.live.WearLivePort
import futbol.wear.settings.PendingStore
import futbol.wear.settings.SettingsInbox
import futbol.wear.settings.SettingsPort
import futbol.wear.settings.SettingsWiring
import futbol.wear.settings.WearSettingsPort
import futbol.wear.ui.LocaleUnits
import java.io.File
import futbol.wear.hooks.OngoingHook
import futbol.wear.hooks.RecoveryHook
import futbol.wear.hooks.SyncHook
import futbol.wear.hooks.UnsyncedCountProvider
import futbol.wear.perm.Granted
import futbol.wear.perm.ServiceTypes
import futbol.wear.platform.MainThread
import futbol.wear.ui.ScreenView
import futbol.wear.ui.present
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** What MainActivity renders; a new instance after every update, tick and recovery step. */
data class ScreenState(
    val revision: Long,
    val view: ScreenView,
    val recovering: Boolean,
    val foreground: Boolean,
)

/**
 * Single owner of the MatchController (design "Wear OS app", phase 5 plan §2). Started and
 * bound by MainActivity; foreground (health|location as granted) from kickoff until Save or
 * Discard returns the Core to PreMatch; START_STICKY so the system restarts it after process
 * death. Every entry point runs on the main thread and asserts it in debuggable builds.
 */
class MatchService : LifecycleService(), RecoveryHost {
    inner class LocalBinder : Binder() {
        val service: MatchService get() = this@MatchService
    }

    private val binder = LocalBinder()
    private lateinit var ports: WearPorts
    lateinit var settings: SettingsModel
        private set
    private lateinit var ctl: MatchController
    override val controller: MatchController get() = ctl
    override val context: Context get() = this
    override val log: Logger get() = ports.log

    private lateinit var ticker: Ticker
    private lateinit var ongoing: OngoingHook
    private lateinit var recovery: RecoveryHook
    private lateinit var sync: SyncHook
    private lateinit var unsynced: UnsyncedCountProvider

    private val _state = MutableStateFlow<ScreenState?>(null)
    val state: StateFlow<ScreenState?> = _state
    private var revision = 0L
    private var recovering = false
    private var uiVisible = false
    private var recoveredShown = 0

    /** True between a successful startForeground and the stopForeground after Save/Discard. */
    override var isForeground: Boolean = false
        private set
    override var foregroundTypes: Int = 0
        private set
    /** JVM tests only: replaces ServiceCompat.startForeground (to inject the platform's exceptions). */
    internal var startForegroundOverride: ((types: Int) -> Unit)? = null
    lateinit var recoveryCoordinator: RecoveryCoordinator
        private set
    /** Settings_Push inbox (task 6.29); also [SettingsWiring.active] while the service exists. */
    lateinit var settingsInbox: SettingsInbox
        private set
    private lateinit var live: LiveSender
    private var lastState: MatchState.Id = MatchState.Id.PRE_MATCH

    override fun onCreate() {
        super.onCreate()
        MainThread.enabled = applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        MainThread.check("MatchService.onCreate")
        ports = WearPortsFactory.load(this, MatchService::class.java).create(this)
        settings = SettingsModel(ports.store).also { it.load() }
        ctl = MatchController(
            ports.recorder, ports.metrics, ports.gps, ports.alerts, ports.time, settings, ports.journal, ports.log,
        )
        val source = ControllerRecordSource(
            ctl, versionName(),
            route = { ports.samples?.route(ctl.kickoffEpochMs() ?: Long.MIN_VALUE) ?: emptyList() },
            hr = { ports.samples?.hr(ctl.kickoffEpochMs() ?: Long.MIN_VALUE) ?: emptyList() },
        )
        (ports.recorder as? HsRecorder)?.bind(source) { ctl.onRecorderLost() }
        val outbox = Outbox(File(filesDir, Outbox.DIR), ports.log).also { it.cleanUp() }
        recoveryCoordinator = RecoveryCoordinator(
            ports.journal, ctl, ports.exercise, outbox, source::record, ports.time, ports.log,
        )
        ticker = Ticker(onTick = { onTick() })
        ongoing = OngoingHook(this)
        recovery = RecoveryHook(this, ports.journal, recoveryCoordinator, RecoveryNotice(this))
        sync = testDataLayerPort?.let { port -> SyncHook(this) { DataLayerSync(outbox, port, ports.time, ports.log) } }
            ?: SyncHook(this)
        unsynced = UnsyncedCountProvider(this)
        controller.setOnUpdate { publish() }
        controller.setOnStateChange { onStateChanged() }
        lastState = controller.getState()
        settingsInbox = SettingsInbox(
            PendingStore(File(filesDir, PendingStore.FILE), ports.log),
            testSettingsPort ?: WearSettingsPort(this, ports.log),
            settings, { ctl.getState() }, { ports.journal.readAll()?.isEmpty() == true }, ports.log,
            onApplied = { publish() },
        )
        SettingsWiring.active = settingsInbox
        live = LiveSender(testLivePort ?: WearLivePort(this, ports.log), ctl, settings, ports.time, ports.log)
        live.start()
        publish()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        MainThread.check("MatchService.onStartCommand")
        if (intent == null) {
            log.i(TAG, "restarted by system")
            recovery.onSystemRestart()
        } else {
            recovery.onActivityStart()
        }
        sync.onServiceStart()
        // A push received while the app was closed applies now when idle; the report goes out either way.
        if (!settingsInbox.applyPending()) settingsInbox.reportNow()
        return Service.START_STICKY
    }

    override fun onBind(intent: Intent): IBinder {
        super.onBind(intent)
        return binder
    }

    override fun onDestroy() {
        if (::ticker.isInitialized) ticker.stop()
        if (::live.isInitialized) live.close()
        if (::settingsInbox.isInitialized && SettingsWiring.active === settingsInbox) SettingsWiring.active = null
        controller.setOnUpdate(null)
        controller.setOnStateChange(null)
        super.onDestroy()
    }

    // ---- UI entry points (main thread) ---------------------------------------------------

    /** MainActivity visible (onStart) or not (onStop); drives the tick and the idle stop. */
    fun setUiVisible(visible: Boolean) {
        MainThread.check("MatchService.setUiVisible")
        uiVisible = visible
        updateTicker()
        if (visible && controller.getState() == MatchState.Id.PRE_MATCH) {
            log.i(TAG, "PreMatch shown")
            sync.onPreMatchShown()
            warmUp()
        }
        if (visible) publish() else stopIfIdle()
    }

    /** Runs a Core intent; the Core's update callback publishes the new state. */
    fun intent(block: (MatchController) -> Unit) {
        MainThread.check("MatchService.intent")
        block(controller)
        live.poll()
    }

    /** The user changed the Settings_Push [key] on the watch: the watch value wins, and a report is sent. */
    fun onWatchSettingChange(key: String) {
        MainThread.check("MatchService.onWatchSettingChange")
        settingsInbox.onWatchChange(key)
    }

    /**
     * PreMatch Start after the Start gate returned null: startForeground with the granted types
     * immediately before `onButton()` (MainActivity is visible, so the location type is allowed).
     * Returns false and stays on PreMatch without a foreground service when the types are empty,
     * startForeground throws, or the Core refused to start (create failed: "Can't start").
     */
    fun startMatch(granted: Granted = Granted.of(this)): Boolean {
        MainThread.check("MatchService.startMatch")
        if (controller.getState() != MatchState.Id.PRE_MATCH) return false
        val types = ServiceTypes.forGranted(granted)
        if (types == 0) {
            log.w(TAG, "start refused: no foreground service type permitted")
            return false
        }
        if (!isForeground) {
            try {
                startService(Intent(this, MatchService::class.java))
                enterForeground(types)
            } catch (e: Exception) {
                log.w(TAG, "startForeground failed: ${e.javaClass.simpleName}: ${e.message}")
                return false
            }
        }
        controller.onButton()
        if (controller.getState() == MatchState.Id.PRE_MATCH) leaveForeground()
        updateTicker()
        live.poll()
        publish()
        return controller.getState() != MatchState.Id.PRE_MATCH
    }

    // ---- MatchHost --------------------------------------------------------------------------

    override fun publish() {
        MainThread.check("MatchService.publish")
        // The "Match recovered" toast is released only while the UI is visible, so a recovery
        // done in the background (system restart) shows its toast when the app is next opened.
        if (uiVisible && recoveredShown != recoveryCoordinator.recovered.count) {
            recoveredShown = recoveryCoordinator.recovered.count
            log.i(TAG, "Match recovered shown ($recoveredShown)")
        }
        _state.value = ScreenState(
            revision = ++revision,
            view = present(controller, settings, unsynced.count(), LocaleUnits.current(this), recoveredShown),
            recovering = recovering,
            foreground = isForeground,
        )
        if (isForeground) ongoing.onUpdate()
    }

    override fun stopIfIdle() {
        MainThread.check("MatchService.stopIfIdle")
        if (!uiVisible && !isForeground && controller.getState() == MatchState.Id.PRE_MATCH) stopSelf()
    }

    override fun setRecovering(on: Boolean) {
        MainThread.check("MatchService.setRecovering")
        recovering = on
        publish()
    }

    // ---- RecoveryHost -----------------------------------------------------------------------

    override fun granted(): Granted = Granted.of(this)

    override fun enterForeground(types: Int) {
        MainThread.check("MatchService.enterForeground")
        val override = startForegroundOverride
        if (override != null) override(types)
        else ServiceCompat.startForeground(this, OngoingHook.NOTIFICATION_ID, ongoing.notification(), types)
        isForeground = true
        foregroundTypes = types
        log.i(TAG, "foreground on, types $types")
    }

    override fun leaveForeground() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        isForeground = false
        foregroundTypes = 0
        ongoing.onForegroundStop()
    }

    override fun launch(block: suspend () -> Unit) {
        lifecycleScope.launch { block() }
    }

    // ---- internals --------------------------------------------------------------------------

    /** PreMatch GPS/HR status before kickoff: RouteGate.warmUp (prepareExerciseAsync) with the granted types. */
    private fun warmUp() {
        try {
            ports.warmUp(granted())
        } catch (e: Exception) {
            log.w(TAG, "warm-up failed: ${e.javaClass.simpleName}")
        }
    }

    private fun versionName(): String? = try {
        packageManager.getPackageInfo(packageName, 0).versionName
    } catch (_: Exception) {
        null
    }
    private fun onStateChanged() {
        MainThread.check("MatchService.onStateChanged")
        val end = controller.endReason()?.let { " end $it" } ?: ""
        log.i(TAG, "state ${controller.getState()} period ${controller.getPeriod()}$end")
        ports.samples?.flush() // samples.bin is flushed at each state change (task 5.9)
        // Back on PreMatch after kickoff means Save or Discard completed (the Core has cleared the journal).
        if (controller.getState() == MatchState.Id.PRE_MATCH && isForeground) {
            leaveForeground()
            stopIfIdle()
        }
        if (controller.getState() == MatchState.Id.PRE_MATCH && uiVisible) warmUp()
        // Back on PreMatch from a Match: Save or Discard completed, so a pending push may apply.
        val prev = lastState
        lastState = controller.getState()
        if (lastState == MatchState.Id.PRE_MATCH && prev != MatchState.Id.PRE_MATCH) {
            // PreMatch is shown again: the record Save just wrote to the outbox (HsRecorder.save
            // runs before the Core enters PreMatch) goes out now, once per transition (Req. 9.2, 9.4).
            if (uiVisible) {
                log.i(TAG, "back on PreMatch, outbox re-send")
                sync.onPreMatchShown()
            }
            settingsInbox.applyPending()
        }
        updateTicker()
    }


    /**
     * One tick of the Core; logs when the end-of-half alert fired, and in debuggable builds a
     * heartbeat every [HEARTBEAT_TICKS] ticks during a Match (read by the host-driven emulator
     * recovery phases, task 5.12).
     */
    private fun onTick() {
        val alerts = controller.alertCount()
        controller.tick()
        if (controller.alertCount() > alerts) log.i(TAG, "end-of-half alert fired (period ${controller.getPeriod()})")
        live.poll()
        if (MainThread.enabled && controller.getState() != MatchState.Id.PRE_MATCH && ++ticks % HEARTBEAT_TICKS == 0) {
            log.i(TAG, "tick ${controller.getState()} clock ${controller.clockMs() / 1000} s alerts ${controller.alertCount()}")
        }
    }
    private var ticks = 0

    /** The tick runs while the activity is visible or a Match is in progress (screen off included). */
    private fun updateTicker() {
        val want = uiVisible || controller.getState() != MatchState.Id.PRE_MATCH
        if (want && !ticker.running) ticker.start()
        if (!want && ticker.running) ticker.stop()
    }

    /** Test hook: whether the 1 Hz tick is scheduled. */
    internal val tickRunning: Boolean get() = ticker.running

    companion object {
        const val TAG = "MatchService"
        /** JVM tests only: fake Data Layer ports for the services created next. */
        @androidx.annotation.VisibleForTesting
        @Volatile internal var testSettingsPort: SettingsPort? = null
        @androidx.annotation.VisibleForTesting
        @Volatile internal var testLivePort: LivePort? = null
        @androidx.annotation.VisibleForTesting
        @Volatile internal var testDataLayerPort: DataLayerPort? = null
        private const val HEARTBEAT_TICKS = 5
    }
}
