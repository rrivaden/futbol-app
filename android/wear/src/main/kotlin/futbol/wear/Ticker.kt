package futbol.wear

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import futbol.wear.platform.MainThread

/**
 * 1 Hz tick on the main looper (design "Threading and the tick"). Each pass is scheduled against
 * [now] (elapsedRealtime) at `previous due + period`, so delays do not accumulate drift; after a
 * stall longer than one period (screen off, debugger) it resynchronises to `now + period`
 * instead of firing a burst of catch-up ticks.
 */
class Ticker(
    private val onTick: () -> Unit,
    private val periodMs: Long = 1000L,
    private val now: () -> Long = SystemClock::elapsedRealtime,
    looper: Looper = Looper.getMainLooper(),
) {
    private val handler = Handler(looper)
    private var dueMs = 0L
    var running: Boolean = false
        private set

    private val pass = object : Runnable {
        override fun run() {
            if (!running) return
            MainThread.check("Ticker")
            onTick()
            if (!running) return
            val t = now()
            dueMs += periodMs
            if (dueMs <= t) dueMs = t + periodMs
            handler.postDelayed(this, dueMs - t)
        }
    }

    fun start() {
        MainThread.check("Ticker.start")
        if (running) return
        running = true
        dueMs = now() + periodMs
        handler.postDelayed(pass, periodMs)
    }

    fun stop() {
        MainThread.check("Ticker.stop")
        running = false
        handler.removeCallbacks(pass)
    }
}
