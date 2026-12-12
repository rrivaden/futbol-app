package futbol.core.settings

// Feature: multi-platform-watch-apps, Property 10: Settings apply
//
// For any store, any push with a random mix of valid and invalid values, and any set of keys
// changed on the watch after the push was received, PendingSettings.apply leaves every invalid key
// and every watch-changed key at its previous value, sets every other key to the pushed value
// (with the ET cap rule applied after Half Length), and the resulting settings pass SettingsModel
// validation and equal the report.
// **Validates: Requirements 18.4, 18.6**
import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.core.put
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class SettingsApplyPropertyTest {
    private companion object {
        const val SEED_BASE = 97000
        const val ITERATIONS = 400
    }

    /** A random stored value for [key]: valid, wrong type, out of range or absent. */
    private fun storeValue(rng: Prng, key: String): Any? = when (rng.intIn(0, 3)) {
        0 -> null
        1 -> SettingsPushGen.invalid(rng, key)
        else -> SettingsPushGen.valid(rng, key)
    }

    @Test
    fun applyMatchesOracle() {
        var ignoredSeen = 0
        var watchSeen = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val store = FakeStore()
            for (k in SettingsPushGen.KEYS) store.put(k, storeValue(rng, k))
            val model = SettingsModel(store).also { it.load() }
            val prev = SettingsPushGen.of(model)
            val push = SettingsPush(SettingsPushGen.seq(rng).coerceAtLeast(1), SettingsPushGen.values(rng, invalid = true))
            val watch = SettingsPushGen.KEYS.filter { rng.intIn(0, 3) == 0 }
            val log = FakeLogger()
            val ps = PendingSettings(log)
            ps.onPush(push)
            watch.forEach { ps.onWatchChange(it) }
            val applied = assertNotNull(ps.apply(model, MatchState.Id.PRE_MATCH, true), "seed=$seed step=apply")
            val (want, wantIgnored) = SettingsPushGen.oracle(prev, push.values - watch.toSet())
            val got = SettingsPushGen.of(model)
            val where = "seed=$seed step=apply push=${push.values} watch=$watch"
            assertEquals(want, got, where)
            assertEquals(wantIgnored, applied.ignored, where)
            for (k in watch) if (k != "etLen") assertEquals(prev.get(k), got.get(k), "$where watch-changed $k")
            if (wantIgnored.isNotEmpty()) ignoredSeen++
            if (watch.any { it in push.values }) watchSeen++
            // Validation: in range, ET Length within Half Length, and the store reloads the same.
            assertTrue(SettingsModel.validHalfLength(got.halfLen) && SettingsModel.validEtLength(got.etLen, got.halfLen) &&
                SettingsModel.validPosition(got.position) && SettingsModel.validMaxHr(got.maxHr), where)
            val reloaded = SettingsModel(store).also { it.load() }
            assertEquals(got, SettingsPushGen.of(reloaded), "$where reload")
            // The report equals the settings.
            assertEquals(push.seq, applied.appliedSeq, where)
            assertEquals(PendingSettings.report(model, push.seq), applied.report, where)
            for (k in SettingsPushGen.KEYS) assertEquals(got.get(k), applied.report.values[k], "$where report $k")
            assertEquals(2, applied.report.values["numPeriods"], where)
        }
        assertTrue(ignoredSeen > ITERATIONS / 4 && watchSeen > ITERATIONS / 10, "coverage ignored=$ignoredSeen watch=$watchSeen")
    }
}
