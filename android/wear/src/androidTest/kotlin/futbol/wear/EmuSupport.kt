package futbol.wear

import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Build
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.util.Log
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.MatchState
import futbol.wear.demo.DemoMode
import futbol.wear.perm.Permissions
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import java.io.FileInputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Shared helpers of the Wear emulator tests (task 5.12). Every test runs inside the app process,
 * so nothing here kills the process or revokes a granted permission (that would end the test
 * runner); those steps are done by `scripts/android.sh emu-test` between `am instrument` runs.
 * Result lines go to logcat as `EMU RESULT key=value` (tag [TAG]); no HR value or coordinate is
 * logged, only presence ("--" or "value").
 */
object Emu {
    const val TAG = "FutbolEmu"
    val inst get() = InstrumentationRegistry.getInstrumentation()
    val ctx: Context get() = inst.targetContext

    fun result(key: String, value: Any?) { Log.i(TAG, "EMU RESULT $key=$value") }
    fun note(msg: String) { Log.i(TAG, "EMU NOTE $msg") }

    /** Runs [block] on the main thread and returns its value. */
    fun <T> onMain(block: () -> T): T {
        var out: Result<T>? = null
        inst.runOnMainSync { out = runCatching(block) }
        return out!!.getOrThrow()
    }

    /** Polls [cond] (on the main thread) every 200 ms for up to [timeoutMs]; true once it held. */
    fun waitFor(timeoutMs: Long, cond: () -> Boolean): Boolean {
        val end = SystemClock.elapsedRealtime() + timeoutMs
        while (SystemClock.elapsedRealtime() < end) {
            if (onMain(cond)) return true
            SystemClock.sleep(200)
        }
        return onMain(cond)
    }

    /** Shell command as the shell user (grant only: a revoke of a granted permission kills the app). */
    fun shell(cmd: String): String {
        val pfd: ParcelFileDescriptor = inst.uiAutomation.executeShellCommand(cmd)
        return ParcelFileDescriptor.AutoCloseInputStream(pfd).use { (it as FileInputStream).readBytes().decodeToString() }
    }

    /** Grants every permission of the runtime request (the host revokes before the process starts). */
    fun grantAll() {
        Permissions.requestList(Build.VERSION.SDK_INT).forEach {
            runCatching { inst.uiAutomation.grantRuntimePermission(ctx.packageName, it) }
        }
    }

    /** MainActivity in front; [demo] adds the demo extra (debug only, task 5.8). */
    fun launch(demo: Boolean = false): ActivityScenario<MainActivity> {
        val i = Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (demo) i.putExtra(DemoMode.EXTRA, "1")
        return ActivityScenario.launch(i)
    }

    /** A binding to MatchService (created by MainActivity's startService). */
    class Bound(val service: MatchService, private val conn: ServiceConnection) {
        fun unbind() { runCatching { ctx.unbindService(conn) } }
    }

    fun bind(timeoutMs: Long = 10_000): Bound {
        val latch = CountDownLatch(1)
        var svc: MatchService? = null
        val conn = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                svc = (binder as MatchService.LocalBinder).service
                latch.countDown()
            }
            override fun onServiceDisconnected(name: ComponentName?) = Unit
        }
        assertTrue("bindService refused", ctx.bindService(Intent(ctx, MatchService::class.java), conn, Context.BIND_AUTO_CREATE))
        assertTrue("MatchService not bound in $timeoutMs ms", latch.await(timeoutMs, TimeUnit.MILLISECONDS))
        return Bound(svc!!, conn)
    }

    /** True while a MatchService instance of this process is running. */
    @Suppress("DEPRECATION")
    fun serviceRunning(): Boolean {
        val am = ctx.getSystemService(ActivityManager::class.java)
        return am.getRunningServices(50).any { it.service.className == MatchService::class.java.name && it.pid == android.os.Process.myPid() }
    }

    /** Waits until no MatchService runs, so the next one is created with the ports the test asks for. */
    fun awaitNoService(timeoutMs: Long = 15_000) {
        val end = SystemClock.elapsedRealtime() + timeoutMs
        while (serviceRunning() && SystemClock.elapsedRealtime() < end) SystemClock.sleep(200)
        assertTrue("MatchService still running after $timeoutMs ms (a previous test left a Match?)", !serviceRunning())
    }

    fun state(s: MatchService): MatchState.Id = onMain { s.controller.getState() }

    /**
     * Real kickoff as the PreMatch Start does it: the platform Start gate (StartGate.forContext,
     * the gate MainActivity uses), then MatchService.startMatch() with MainActivity visible.
     */
    fun startThroughGate(s: MatchService) {
        val block = runBlocking { StartGate.forContext(ctx).check() }
        assertNull("Start gate refused the Match", block)
        assertTrue("startMatch() refused", onMain { s.startMatch() })
        assertEquals(MatchState.Id.PLAYING, state(s))
    }

    /** Ends whatever Match is in progress and discards it, back to PreMatch (cleanup). */
    fun endAndDiscard(s: MatchService) {
        repeat(8) {
            val st = state(s)
            if (st == MatchState.Id.PRE_MATCH) return
            onMain {
                val c = s.controller
                when (st) {
                    MatchState.Id.PLAYING -> c.onButton()
                    MatchState.Id.PAUSED -> c.onStopTapped()
                    MatchState.Id.HALFTIME -> c.onEndMatchConfirmed()
                    MatchState.Id.FULL_TIME -> c.onFullTimeEndMatch()
                    MatchState.Id.SHOOTOUT -> c.onEndShootoutConfirmed()
                    MatchState.Id.SUMMARY -> c.onSummaryDone()
                    MatchState.Id.SAVE_MENU -> c.onDiscardConfirmed()
                    MatchState.Id.PRE_MATCH -> Unit
                }
            }
        }
        assertEquals("cleanup did not reach PreMatch", MatchState.Id.PRE_MATCH, state(s))
    }

    /** Settings the phased tests change, saved across the two `am instrument` runs of a phase. */
    private const val PREFS = "futbol_emu_test"
    fun saveSettings(s: MatchService) = onMain {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putInt("halfLen", s.settings.halfLength()).putInt("etLen", s.settings.etLength()).commit()
    }
    fun restoreSettings(s: MatchService) = onMain {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (p.contains("halfLen")) {
            s.controller.applyHalfLength(p.getInt("halfLen", 45))
            s.controller.applyEtLength(p.getInt("etLen", 15))
            p.edit().clear().commit()
        }
    }
}
