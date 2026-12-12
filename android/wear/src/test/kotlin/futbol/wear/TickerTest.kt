package futbol.wear

import android.os.Looper
import android.os.SystemClock
import futbol.wear.platform.MainThread
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowSystemClock
import java.time.Duration
import java.util.concurrent.atomic.AtomicReference

/** The 1 Hz tick on the main looper and the main-thread assertion (design "Threading and the tick"). */
@RunWith(RobolectricTestRunner::class)
class TickerTest {
    private val looper get() = shadowOf(Looper.getMainLooper())

    @Test
    fun ticksOncePerSecondUntilStopped() {
        var n = 0
        val t = Ticker(onTick = { n++ })
        t.start()
        looper.idleFor(Duration.ofMillis(999))
        assertEquals(0, n)
        looper.idleFor(Duration.ofMillis(1))
        assertEquals(1, n)
        looper.idleFor(Duration.ofSeconds(9))
        assertEquals(10, n)
        t.stop()
        looper.idleFor(Duration.ofSeconds(5))
        assertEquals(10, n)
    }

    @Test
    fun aSlowTickDoesNotAccumulateDrift() {
        val at = ArrayList<Long>()
        val t0 = SystemClock.elapsedRealtime()
        // Each tick takes 300 ms of main-thread time; the next one still falls on the 1 s grid.
        val t = Ticker(onTick = {
            at += SystemClock.elapsedRealtime() - t0
            ShadowSystemClock.advanceBy(Duration.ofMillis(300))
        })
        t.start()
        looper.idleFor(Duration.ofSeconds(5))
        t.stop()
        assertEquals(listOf(1000L, 2000L, 3000L, 4000L, 5000L), at.take(5))
    }

    @Test
    fun mainThreadCheckThrowsOffTheMainThread() {
        MainThread.enabled = true
        MainThread.check("on main") // no throw
        val err = AtomicReference<Throwable?>()
        val th = Thread { try { MainThread.check("Core call") } catch (e: Throwable) { err.set(e) } }
        th.start(); th.join()
        assertTrue(err.get() is IllegalStateException)
        assertTrue(err.get()!!.message!!.contains("Core call"))
    }
}
