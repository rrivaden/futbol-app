package futbol.wear.platform

import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Requirement 5.1 waveforms (phase 5 plan §6 "5.2"): each cue and unlock, with a fake vibrator. */
@RunWith(RobolectricTestRunner::class)
class HapticsTest {
    private val played = mutableListOf<Pair<List<Long>, Boolean>>()
    private val haptics = Haptics { t, alarm -> played += t.toList() to alarm }

    @Test
    fun eachCuePlaysItsWaveform() {
        haptics.endOfHalf()
        haptics.shootoutDecided()
        haptics.goalTick()
        haptics.sideline(true)
        haptics.sideline(false)
        haptics.unlock()
        assertEquals(
            listOf(
                listOf(0L, 1000L, 300L, 1000L) to true,
                listOf(0L, 1000L, 300L, 1000L) to true,
                listOf(0L, 150L) to false,
                listOf(0L, 600L) to false,
                listOf(0L, 300L) to false,
                listOf(0L, 100L) to false,
            ),
            played,
        )
    }

    @Test
    fun callersCannotChangeTheWaveforms() {
        val h = Haptics { t, _ -> t[1] = 1 }
        h.goalTick()
        assertEquals(150L, Haptics.GOAL[1])
    }
}
