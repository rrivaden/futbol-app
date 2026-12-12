package futbol.core.settings

// Feature: multi-platform-watch-apps, Property 11: A push never alters a Match in progress
//
// For any intent sequence and a push received at any step between kickoff and Save or Discard,
// the read model at every step equals the one of the same sequence without the push, and after
// Save or Discard completes the settings equal the result of Property 10.
// Rig A runs the random sequence without a push. Rig B runs the same ops, receives the push after
// a random step from kickoff up to the step before Save or Discard, and calls
// PendingSettings.apply(settings, state, journalEmpty) after every step, as SettingsInbox does.
// **Validates: Requirements 18.5**
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.MatchDriver
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SettingsPushMatchPropertyTest {
    private companion object {
        const val SEED_BASE = 98000
        const val ITERATIONS = 150
        const val MAX_RANDOM_STEPS = 120
    }

    private data class ReadModel(
        val state: MatchState.Id, val period: Int, val clockMs: Long, val periodLengthMs: Long, val stoppageMs: Long,
        val home: Int?, val away: Int?, val totalPlayingMs: Long?, val settings: SettingsPushGen.Values, val numPeriods: Int,
    )

    private fun read(c: MatchController, r: ControllerRig) = ReadModel(
        c.getState(), c.getPeriod(), c.clockMs(), c.periodLengthMs(), c.stoppageMs(), c.homeScore(), c.awayScore(),
        c.totalPlayingMs(), SettingsPushGen.of(r.settings), r.settings.numPeriods(),
    )

    @Test
    fun pushWaitsForTheEndOfTheMatch() {
        var saves = 0
        var discards = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val driver = MatchDriver(rng)
            // Rig A: kickoff, random ops, then finish ops until PreMatch; ops and read models recorded.
            val a = ControllerRig()
            val ops = ArrayList<MatchDriver.Op>()
            val models = ArrayList<ReadModel>()
            fun runA(op: MatchDriver.Op) {
                MatchDriver.run(a, op)
                ops += op
                models += read(a.ctl, a)
            }
            runA(MatchDriver.Op("button"))
            val randomSteps = rng.intIn(0, MAX_RANDOM_STEPS)
            while (a.ctl.getState() != MatchState.Id.PRE_MATCH && ops.size <= randomSteps) runA(driver.next())
            while (a.ctl.getState() != MatchState.Id.PRE_MATCH) runA(driver.finishOp(a.ctl.getState()))
            if (ops.last().name == "save") saves++ else discards++
            val endIdx = ops.size - 1
            val pushAt = rng.intIn(0, endIdx - 1)
            val push = SettingsPush(SettingsPushGen.seq(rng).coerceAtLeast(1), SettingsPushGen.values(rng, invalid = true))

            val b = ControllerRig()
            val ps = PendingSettings(FakeLogger())
            for ((k, op) in ops.withIndex()) {
                MatchDriver.run(b, op)
                if (k == pushAt) ps.onPush(push)
                val where = "seed=$seed step=$k op=${op.name} pushAt=$pushAt"
                assertEquals(models[k], read(b.ctl, b), where)
                val before = SettingsPushGen.of(b.settings)
                val applied = ps.apply(b.settings, b.ctl.getState(), b.journal.entries.isEmpty())
                if (k < endIdx) {
                    assertNull(applied, "$where: applied during the Match")
                } else {
                    assertNotNull(applied, "$where: not applied after the Match")
                    val (want, ignored) = SettingsPushGen.oracle(before, push.values)
                    assertEquals(want, SettingsPushGen.of(b.settings), where)
                    assertEquals(ignored, applied.ignored, where)
                }
            }
        }
        assertTrue(saves > 10 && discards > 10, "end coverage: saves=$saves discards=$discards")
    }
}
