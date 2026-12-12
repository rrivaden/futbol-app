package futbol.wear.ui
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performRotaryScrollInput
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.test.onAllNodesWithTag
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchFacts
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.core.present.MenuModel.Id
import futbol.wear.StartGate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
/** Requirements 6.1, 6.3, 6.5: Settings list and pickers through the Core, persisted to the store. */
@RunWith(RobolectricTestRunner::class)
class SettingsScreenTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()
    /** Store fake with the KeyValueStore contract; [fail] makes every write return false. */
    class FakeStore(init: Map<String, Stored> = emptyMap()) : KeyValueStore {
        val values = init.toMutableMap()
        var fail = false
        override fun get(key: String): Stored? = values[key]
        override fun set(key: String, value: Stored): Boolean {
            if (fail) return false
            values[key] = value
            return true
        }
    }
    private class Fixture(init: Map<String, Stored> = emptyMap()) : WearActions, SettingsAccess {
        val store = FakeStore(init)
        override val settings = SettingsModel(store).also { it.load() }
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
            object : MetricsPort { override fun read() = MetricsSnapshot() },
            object : GpsPort { override fun enable() = Unit; override fun disable() = Unit },
            object : AlertPort {
                override fun endOfHalf() = Unit
                override fun goalTick() = Unit
                override fun shootoutDecided() = Unit
                override fun sideline(on: Boolean) = Unit
            },
            object : TimeSource { override fun nowMs() = 1_000L; override fun epochMs() = 1_000L },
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
        var closed = 0
        override fun intent(block: (MatchController) -> Unit) = block(c)
        override val gate: StartGate get() = throw UnsupportedOperationException()
        override fun startMatch() = false
        override fun requestPermissions() = Unit
        override fun finish() = Unit
    }
    private fun show(f: Fixture): Fixture {
        // The seam WearRoot calls; the SettingsModel comes through SettingsAccess.
        rule.setContent { SettingsScreen(f) { f.closed++ } }
        return f
    }
    /**
     * Brings the item [tag] of the lazy column [container] on screen: swipes until it is composed
     * (performScrollToNode alone does not reach far items of a ScalingLazyColumn), then centres it.
     */
    private fun reveal(container: String, tag: String) {
        search@ for (up in listOf(true, false)) {
            repeat(80) {
                if (rule.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()) break@search
                rule.onNodeWithTag(container).performTouchInput { if (up) swipeUp() else swipeDown() }
                rule.waitForIdle()
            }
        }
        rule.onNodeWithTag(container).performScrollToNode(hasTestTag(tag))
        rule.waitForIdle()
    }
    private fun open(id: Id) {
        reveal(SETTINGS_LIST_TAG, settingTag(id))
        rule.onNodeWithTag(settingTag(id)).performClick()
    }
    private fun pick(value: Int?) {
        reveal(PICKER_TAG, choiceTag(value))
        rule.onNodeWithTag(choiceTag(value)).performClick()
        rule.waitForIdle()
    }
    @Test
    fun listHasTheSettingsItemsOnly() {
        val f = show(Fixture())
        for (id in listOf(Id.HALF_LENGTH, Id.ET_LENGTH, Id.POSITION, Id.SCORE_TRACKING, Id.COUNT_DOWN, Id.KNOCKOUT, Id.MAX_HR)) {
            reveal(SETTINGS_LIST_TAG, settingTag(id))
        }
        // Number of Periods is fixed at 2 (F28) and the Recording tip is Garmin-only (6.5).
        val labels = SettingsUi(f::intent, f.settings).menu().items.map { it.label }
        assertEquals(7, labels.size)
        assertTrue(labels.none { it.contains("Period") || it.contains("Recording") })
    }
    @Test
    fun halfLengthPickerPersistsAndRefreshesTheList() {
        val f = show(Fixture())
        open(Id.HALF_LENGTH)
        pick(1) // lower bound
        assertEquals(Stored.Int(1), f.store.values[SettingsModel.KEY_HALF_LEN])
        // ET Length is capped to the new Half Length and saved too.
        assertEquals(Stored.Int(1), f.store.values[SettingsModel.KEY_ET_LEN])
        open(Id.HALF_LENGTH)
        pick(60) // upper bound
        assertEquals(Stored.Int(60), f.store.values[SettingsModel.KEY_HALF_LEN])
        rule.onNodeWithText("60 min").assertIsDisplayed()
    }
    @Test
    fun etLengthPickerIsCappedByHalfLength() {
        val f = show(Fixture(mapOf(SettingsModel.KEY_HALF_LEN to Stored.Int(20))))
        val ui = SettingsUi(f::intent, f.settings)
        assertEquals((1..20).toList(), ui.choices(Id.ET_LENGTH)!!.items.map { it.value })
        open(Id.ET_LENGTH)
        pick(20)
        assertEquals(Stored.Int(20), f.store.values[SettingsModel.KEY_ET_LEN])
        // Invalid values are rejected by the Core and nothing is written.
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.ET_LENGTH, 21))
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.HALF_LENGTH, 61))
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.HALF_LENGTH, "30"))
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.HALF_LENGTH, 4294967326L))
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.POSITION, 5))
        assertEquals(Stored.Int(20), f.store.values[SettingsModel.KEY_ET_LEN])
        assertEquals(Stored.Int(20), f.store.values[SettingsModel.KEY_HALF_LEN])
        assertNull(f.store.values[SettingsModel.KEY_POSITION])
    }
    @Test
    fun positionPickerPersists() {
        val f = show(Fixture())
        open(Id.POSITION)
        pick(3)
        assertEquals(Stored.Int(3), f.store.values[SettingsModel.KEY_POSITION])
        rule.onNodeWithText("MID").assertIsDisplayed()
    }
    @Test
    fun togglesFlipAndPersist() {
        val f = show(Fixture())
        for ((id, key) in listOf(
            Id.SCORE_TRACKING to SettingsModel.KEY_SCORE_ON,
            Id.COUNT_DOWN to SettingsModel.KEY_CLOCK_DOWN,
            Id.KNOCKOUT to SettingsModel.KEY_KNOCKOUT,
        )) {
            reveal(SETTINGS_LIST_TAG, settingTag(id))
            val before = (f.store.values[key] as Stored.Bool?)?.value
                ?: if (id == Id.KNOCKOUT) false else true
            rule.onNodeWithTag(settingTag(id)).performClick()
            rule.waitForIdle()
            assertEquals(Stored.Bool(!before), f.store.values[key])
            if (before) rule.onNodeWithTag(settingTag(id)).assertIsOff() else rule.onNodeWithTag(settingTag(id)).assertIsOn()
        }
    }
    @Test
    fun maxHrBoundsAndOff() {
        val f = show(Fixture())
        val ui = SettingsUi(f::intent, f.settings)
        val list = ui.choices(Id.MAX_HR)!!
        assertEquals(listOf<Int?>(null) + (100..230).toList(), list.items.map { it.value })
        assertEquals(0, list.focus) // Off by default
        open(Id.MAX_HR)
        pick(100)
        assertEquals(Stored.Int(100), f.store.values[SettingsModel.KEY_MAX_HR])
        open(Id.MAX_HR)
        pick(230)
        assertEquals(Stored.Int(230), f.store.values[SettingsModel.KEY_MAX_HR])
        reveal(SETTINGS_LIST_TAG, settingTag(Id.MAX_HR)) // last item, below the fold
        rule.onNodeWithText("230").assertIsDisplayed()
        open(Id.MAX_HR)
        pick(null)
        assertEquals(Stored.Int(SettingsModel.MAX_HR_OFF_STORED), f.store.values[SettingsModel.KEY_MAX_HR])
        assertNull(f.settings.maxHr())
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.MAX_HR, 99))
        assertEquals(SettingsUi.Result.REJECTED, ui.apply(Id.MAX_HR, 231))
        assertNull(f.settings.maxHr())
    }
    @Test
    fun failedWriteShowsNotSavedAndKeepsTheValue() {
        val f = show(Fixture())
        f.store.fail = true
        open(Id.POSITION)
        pick(2)
        rule.onNodeWithTag(NOT_SAVED_TAG).assertIsDisplayed()
        assertEquals(2, f.settings.position())
        assertNull(f.store.values[SettingsModel.KEY_POSITION])
    }
    @Test
    fun inMatchScoreTrackingShowsNextMatch() {
        val f = Fixture()
        f.c.onButton() // kickoff
        show(f)
        reveal(SETTINGS_LIST_TAG, settingTag(Id.SCORE_TRACKING))
        rule.onNodeWithText("Next match").assertIsDisplayed()
    }
    @Test
    fun backClosesPickerThenSettings() {
        val f = show(Fixture())
        open(Id.HALF_LENGTH)
        rule.onNodeWithTag(PICKER_TAG).assertIsDisplayed()
        rule.runOnUiThread { rule.activity.onBackPressedDispatcher.onBackPressed() }
        rule.onNodeWithTag(SETTINGS_LIST_TAG).assertIsDisplayed()
        assertEquals(0, f.closed)
        rule.runOnUiThread { rule.activity.onBackPressedDispatcher.onBackPressed() }
        rule.waitForIdle()
        assertEquals(1, f.closed)
    }
    @OptIn(ExperimentalTestApi::class)
    @Test
    fun rotaryScrollsThePicker() {
        show(Fixture())
        open(Id.MAX_HR)
        rule.onNodeWithTag(choiceTag(null)).assertIsDisplayed()
        rule.onNodeWithTag(PICKER_TAG).performRotaryScrollInput { rotateToScrollVertically(3000f) }
        rule.waitForIdle()
        rule.onNodeWithTag(choiceTag(null)).assertDoesNotExist()
    }
}
