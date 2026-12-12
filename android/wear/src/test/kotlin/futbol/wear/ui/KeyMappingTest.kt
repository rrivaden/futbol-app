package futbol.wear.ui
import android.view.KeyEvent
import futbol.core.MatchState
import futbol.wear.ScreenState
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
/** Requirement 3.7, Parity F19: KEYCODE_STEM_1 is the Primary_Action; unmapped keys are consumed during a Match. */
@RunWith(RobolectricTestRunner::class)
class KeyMappingTest {
    private val wear = FakeWear()
    private var primaries = 0
    private fun state(st: MatchState.Id) =
        ScreenState(1, WearView(st, locked = false, scoreOn = true, endHalfDue = false), recovering = false, foreground = false)
    private fun key(code: Int, st: MatchState.Id, repeat: Int = 0): Boolean =
        onWearKey(state(st), wear, code, KeyEvent(0, 0, KeyEvent.ACTION_DOWN, code, repeat))
    @After fun tearDown() { KeyBridge.primary = null }
    @Test
    fun stem1RunsThePrimaryActionOncePerPress() {
        KeyBridge.primary = { primaries++ }
        assertTrue(key(KeyEvent.KEYCODE_STEM_1, MatchState.Id.PRE_MATCH))
        assertTrue(key(KeyEvent.KEYCODE_STEM_1, MatchState.Id.PLAYING))
        assertTrue(key(KeyEvent.KEYCODE_STEM_1, MatchState.Id.PLAYING, repeat = 1))
        assertEquals(2, primaries)
    }
    @Test
    fun unmappedKeysAreConsumedDuringAMatchOnly() {
        for (st in MatchState.Id.entries) {
            val inMatch = st != MatchState.Id.PRE_MATCH
            assertEquals(st.name, inMatch, key(KeyEvent.KEYCODE_STEM_2, st))
            assertEquals(st.name, inMatch, key(KeyEvent.KEYCODE_STEM_3, st))
            assertEquals(st.name, inMatch, key(KeyEvent.KEYCODE_VOLUME_UP, st))
            assertFalse(st.name, key(KeyEvent.KEYCODE_BACK, st))
        }
        assertFalse(onWearKey(null, wear, KeyEvent.KEYCODE_STEM_2, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_STEM_2)))
    }
}
