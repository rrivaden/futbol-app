package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.FakeAlerts
import futbol.core.testfakes.FakeGps
import futbol.core.testfakes.FakeJournal
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.FakeMetrics
import futbol.core.testfakes.FakeRecorder
import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.FakeTime
import java.lang.management.ManagementFactory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

// Task 10.4, parity gap G3 (Requirement 16.1, first clause): the work of one Core tick does not
// grow with Match length. A long Match (2 x 45 min with stoppage and a Sideline stretch per half,
// Extra time 2 x 15 min, a 30-kick Shootout and Save) runs through the Core on the fakes, one
// tick per simulated second (about 9,000 ticks).
//
// Measure. Wall time per tick is a few microseconds and is dominated by JIT warm-up and GC noise,
// so a wall-time bound would either be flaky or so loose it proves nothing. Instead the test
// counts, for every tick, the calls the Core makes through its ports: TimeSource reads (every
// MatchClock, stopwatch and stoppage computation reads the clock, so a loop over past Periods or
// past ticks shows up here), metrics reads, fact updates, recorder lifecycle calls, journal
// appends and log lines. Those counts are exact and the same on every run. A tick whose cost grew
// with elapsed time would show more calls late in a Period than early in it, or more in Extra
// time than in the first half. As a second, coarser check the test reads the JVM's per-thread
// allocated-bytes counter over three 600-tick windows (first half, second ET half, a wait in the
// Shootout after 30 kicks); allocation per tick is independent of the clock and only falls once
// the JIT compiles the tick, so late windows are bounded by a generous factor of the early one.
// It is skipped where the JVM does not report thread allocation.
class MatchControllerTickCostTest {
    /** TimeSource that counts the Core's reads; the fakes keep using the raw [FakeTime]. */
    private class CountingTime(private val t: FakeTime) : TimeSource {
        var reads = 0
        override fun nowMs(): Long { reads++; return t.nowMs() }
        override fun epochMs(): Long { reads++; return t.epochMs() }
    }

    private val time = FakeTime(1000L)
    private val counted = CountingTime(time)
    private val rec = FakeRecorder(time)
    private val met = FakeMetrics(rec)
    private val gps = FakeGps()
    private val alr = FakeAlerts()
    private val settings = SettingsModel(FakeStore()).also { it.load() }
    private val journal = FakeJournal()
    private val logger = FakeLogger()
    private val ctl = MatchController(rec, met, gps, alr, counted, settings, journal, logger)

    // Per-tick costs in preallocated arrays, so recording allocates nothing during a window.
    private val cost = IntArray(MAX_TICKS)
    private val group = IntArray(MAX_TICKS)
    private var n = 0
    private val groupNames = ArrayList<String>()

    private fun ops(): Int = counted.reads + met.readCount + rec.updateFactsCount + rec.calls.size +
        journal.appendCount + logger.lines.size

    /** [count] ticks of 1 s each, every one's port-call count stored under [name]. */
    private fun ticks(count: Int, name: String) {
        val g = groupNames.size
        groupNames.add("$name (${ctl.getState()} p${ctl.getPeriod()})")
        var i = 0
        while (i < count) {
            time.advance(1000L)
            met.hr = 60 + (n % 60) // boxed values stay in the Integer cache
            met.distanceM = n * 2.5
            met.speedMps = 2.5
            val before = ops()
            ctl.tick()
            cost[n] = ops() - before
            group[n] = g
            n++
            i++
        }
    }

    private val mx = ManagementFactory.getThreadMXBean() as? com.sun.management.ThreadMXBean
    private val allocOn = mx != null && mx.isThreadAllocatedMemorySupported && mx.isThreadAllocatedMemoryEnabled

    /** Allocated bytes per tick over [count] ticks (-1 when the JVM does not report it). */
    private fun measuredTicks(count: Int, name: String): Double {
        val a0 = if (allocOn) mx!!.currentThreadAllocatedBytes else 0L
        ticks(count, name)
        if (!allocOn) return -1.0
        return (mx!!.currentThreadAllocatedBytes - a0).toDouble() / count
    }

    /** One Period: [first] ticks, a 2 min Sideline stretch (regulation only), the rest to [totalSec]. */
    private fun period(name: String, totalSec: Int, sideline: Boolean, first: Int = 600, alloc: ((Int) -> Double)? = null): Double {
        var a = -1.0
        if (alloc != null) {
            ticks(60, "$name start")
            a = alloc(first)
        } else {
            ticks(60 + first, "$name start")
        }
        var left = totalSec - 60 - first
        if (sideline) {
            ctl.onButton()
            assertEquals(Id.PAUSED, ctl.getState(), "$name: Sideline")
            ticks(120, "$name sideline")
            ctl.onButton()
            assertEquals(Id.PLAYING, ctl.getState(), "$name: back On pitch")
            left -= 120
        }
        ticks(left, "$name end")
        return a
    }

    @Test
    fun tickCostDoesNotGrowWithMatchLength() {
        ctl.applyHalfLength(45)
        ctl.applyEtLength(15)
        ctl.applyNumPeriods(2)
        ctl.applyKnockout(true)
        ticks(30, "pre-match")
        ctl.onButton()
        assertEquals(Id.PLAYING, ctl.getState(), "kickoff")

        val earlyAlloc = period("1st half", 45 * 60 + 90, sideline = true) { measuredTicks(it, "1st half window") }
        ctl.onEndHalfConfirmed()
        assertEquals(Id.HALFTIME, ctl.getState())
        ticks(15 * 60, "halftime")
        ctl.onButton()
        period("2nd half", 45 * 60 + 150, sideline = true)
        ctl.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, ctl.getState())
        ticks(60, "full-time decision")
        ctl.onExtraTimeChosen()
        assertEquals(Id.HALFTIME, ctl.getState(), "ET break")
        ticks(5 * 60, "ET break")
        ctl.onButton()
        period("ET 1st half", 15 * 60 + 60, sideline = false, first = 300)
        ctl.onEndHalfConfirmed()
        ticks(60, "ET halftime")
        ctl.onButton()
        // The second ET half: the 600-tick window sits at its end (ticks 300..900 of 960).
        ticks(300, "ET 2nd half start")
        val lateAlloc = measuredTicks(600, "ET 2nd half window")
        ticks(60, "ET 2nd half end")
        ctl.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, ctl.getState())
        ticks(30, "full-time decision 2")
        ctl.onPenaltiesChosen()
        assertEquals(Id.SHOOTOUT, ctl.getState())
        // 30 kicks, 15 a team, home scores all and away misses the last one: decided at kick 30.
        for (k in 0 until 30) {
            val home = k % 2 == 0
            ctl.onKick(home, home || k != 29)
            ticks(20, "shootout kicks")
        }
        assertEquals(30, ctl.shootoutKicks().size, "kicks")
        val shootoutAlloc = measuredTicks(600, "shootout wait")

        // Ticks change no retained state of the Core: a long wait in the Shootout appends no
        // journal entry, logs nothing, makes no recorder lifecycle call and adds no Period record.
        val j0 = journal.appendCount
        val l0 = logger.lines.size
        val c0 = rec.calls.size
        val p0 = ctl.periodStats().size
        ticks(300, "shootout idle")
        assertEquals(j0, journal.appendCount, "journal appends from ticks")
        assertEquals(l0, logger.lines.size, "log lines from ticks")
        assertEquals(c0, rec.calls.size, "recorder calls from ticks")
        assertEquals(p0, ctl.periodStats().size, "Period records from ticks")

        ctl.onEndShootoutConfirmed()
        assertEquals(Id.SUMMARY, ctl.getState())
        ctl.onSummaryDone()
        assertTrue(ctl.onSaveChosen(), "save")
        assertEquals(Id.PRE_MATCH, ctl.getState())
        assertTrue(rec.saved, "recorder saved")

        // 1. Within every phase, the last 30 ticks cost no more than the first 30.
        val groups = groupNames.size
        val baseline = avg(0, 30, groupOf("1st half start"))
        for (g in 0 until groups) {
            val idx = (0 until n).filter { group[it] == g }
            if (idx.size < 60) continue
            val early = idx.take(30).sumOf { cost[it] } / 30.0
            val late = idx.takeLast(30).sumOf { cost[it] } / 30.0
            assertTrue(late <= early, "${groupNames[g]}: late ticks cost $late port calls, early $early")
        }
        // 2. No tick of the Match costs more than twice an early first-half tick; the extra
        // allowed covers the Period records (at most 4) the live facts sum over.
        val worst = (0 until n).maxByOrNull { cost[it] }!!
        println("tick cost: ${n} ticks, first-half baseline $baseline port calls, worst ${cost[worst]} (${groupNames[group[worst]]})")
        assertTrue(baseline > 0, "baseline")
        assertTrue(cost[worst] <= 2 * baseline, "tick ${worst} in ${groupNames[group[worst]]} costs ${cost[worst]}, baseline $baseline")
        // 3. Allocation per tick, late windows within 3x the first-half window.
        println("tick alloc bytes/tick: 1st half $earlyAlloc, ET 2nd half $lateAlloc, shootout $shootoutAlloc")
        if (allocOn) {
            assertTrue(lateAlloc <= 3 * earlyAlloc + 64, "ET 2nd half allocates $lateAlloc B/tick, 1st half $earlyAlloc")
            assertTrue(shootoutAlloc <= 3 * earlyAlloc + 64, "Shootout allocates $shootoutAlloc B/tick, 1st half $earlyAlloc")
        }
    }

    private fun groupOf(prefix: String): Int = groupNames.indexOfFirst { it.startsWith(prefix) }

    private fun avg(from: Int, count: Int, g: Int): Double {
        val idx = (0 until n).filter { group[it] == g }.drop(from).take(count)
        return idx.sumOf { cost[it] }.toDouble() / idx.size
    }

    private companion object { const val MAX_TICKS = 20_000 }
}
