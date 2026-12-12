package futbol.core.settings

import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.FakeStore
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** PendingSettings and SettingsPushMerge (task 6.21; design "Settings editing from the phone"). */
class PendingSettingsTest {
    private val log = FakeLogger()

    private fun model(vararg seed: Pair<String, Stored>): Pair<FakeStore, SettingsModel> {
        val store = FakeStore().also { it.data.putAll(seed) }
        return store to SettingsModel(store).also { it.load() }
    }

    private fun applyPush(model: SettingsModel, values: Map<String, Any?>, seq: Long = 10): PendingSettings.Applied {
        val ps = PendingSettings(log)
        assertTrue(ps.onPush(SettingsPush(seq, values)))
        return assertNotNull(ps.apply(model, MatchState.Id.PRE_MATCH, true))
    }

    @Test
    fun halfLengthLowersEtLengthThroughOrder() {
        val (store, m) = model()
        val a = applyPush(m, mapOf("halfLen" to 10))
        assertEquals(10, m.halfLength())
        assertEquals(10, m.etLength())
        assertEquals(Stored.Int(10), store.data["halfLen"])
        assertEquals(Stored.Int(10), store.data["etLen"])
        assertEquals(2, store.writeCount)
        assertEquals(emptySet(), a.ignored)
    }

    @Test
    fun bothRaisedTogetherApplyHalfLengthFirst() {
        val (_, m) = model("halfLen" to Stored.Int(15), "etLen" to Stored.Int(15))
        val a = applyPush(m, mapOf("etLen" to 20, "halfLen" to 20))
        assertEquals(20, m.halfLength())
        assertEquals(20, m.etLength())
        assertEquals(emptySet(), a.ignored)
    }

    @Test
    fun invalidValuesIgnoredPerKey() {
        val (_, m) = model()
        val a = applyPush(m, mapOf("halfLen" to "30", "etLen" to 40.5, "position" to 2, "maxHr" to 99, "knockout" to 1, "scoreOn" to false))
        assertEquals(setOf("halfLen", "etLen", "maxHr", "knockout"), a.ignored)
        assertEquals(45, m.halfLength())
        assertEquals(2, m.position())
        assertFalse(m.scoreEnabled())
        assertNull(m.maxHr())
        assertTrue("W/Settings: push value ignored: halfLen" in log.lines)
        assertTrue(log.lines.none { it.contains("30") || it.contains("40.5") })
    }

    @Test
    fun reportHoldsAllKeysAndAppliedSeq() {
        val (_, m) = model()
        val a = applyPush(m, mapOf("maxHr" to 185), seq = 77)
        assertEquals(77, a.appliedSeq)
        assertEquals(SettingsReport(77, mapOf("halfLen" to 45, "numPeriods" to 2, "etLen" to 15, "knockout" to false,
            "clockDown" to true, "position" to 0, "scoreOn" to true, "maxHr" to 185)), a.report)
    }

    @Test
    fun watchChangedKeyKeepsWatchValue() {
        val (store, m) = model("halfLen" to Stored.Int(30))
        val ps = PendingSettings(log)
        ps.onPush(SettingsPush(10, mapOf("halfLen" to 20, "position" to 4)))
        ps.onWatchChange("halfLen")
        val a = assertNotNull(ps.apply(m, MatchState.Id.PRE_MATCH, true))
        assertEquals(30, m.halfLength())
        assertEquals(4, m.position())
        assertEquals(1, store.writeCount)
        assertEquals(emptySet(), a.ignored)
    }

    @Test
    fun refusedDuringMatchAndKeptPending() {
        val (store, m) = model()
        val ps = PendingSettings(log)
        ps.onPush(SettingsPush(10, mapOf("halfLen" to 20)))
        for (s in MatchState.Id.entries.filter { it != MatchState.Id.PRE_MATCH }) assertNull(ps.apply(m, s, true))
        assertNull(ps.apply(m, MatchState.Id.PRE_MATCH, false))
        assertEquals(0, store.writeCount)
        assertNotNull(ps.pending())
        assertNotNull(ps.apply(m, MatchState.Id.PRE_MATCH, true))
        assertNull(ps.pending())
        assertEquals(20, m.halfLength())
        assertNull(ps.apply(m, MatchState.Id.PRE_MATCH, true))
    }

    @Test
    fun stalePushIgnored() {
        val ps = PendingSettings(log, appliedSeq = 10)
        assertFalse(ps.onPush(SettingsPush(10, mapOf("halfLen" to 20))))
        assertFalse(ps.onPush(SettingsPush(9, mapOf("halfLen" to 20))))
        assertNull(ps.pending())
        assertTrue(ps.onPush(SettingsPush(11, mapOf("halfLen" to 20))))
    }

    @Test
    fun mergeRules() {
        val a = SettingsPush(10, mapOf("halfLen" to 20, "position" to 1))
        val b = SettingsPush(20, mapOf("halfLen" to 30, "maxHr" to null))
        val want = SettingsPush(20, mapOf("halfLen" to 30, "position" to 1, "maxHr" to null))
        assertEquals(want, SettingsPushMerge.merge(a, b))
        assertEquals(want, SettingsPushMerge.merge(b, a))
        assertEquals(a, SettingsPushMerge.merge(null, a))
        val e = SettingsPushMerge.merge(a, SettingsPushMerge.Edit("halfLen", 25, 30))
        assertEquals(SettingsPush(30, mapOf("halfLen" to 25, "position" to 1)), e)
        assertEquals(SettingsPush(5, mapOf("etLen" to 5)), SettingsPushMerge.merge(null, SettingsPushMerge.Edit("etLen", 5, 5)))
        assertNull(SettingsPushMerge.afterReport(e, 30))
        assertNull(SettingsPushMerge.afterReport(e, 31))
        assertEquals(e, SettingsPushMerge.afterReport(e, 29))
        // Two pushes merged on the watch before apply.
        val ps = PendingSettings(log)
        ps.onPush(a)
        ps.onPush(b)
        assertEquals(want, ps.pending())
    }
}
