package futbol.wear

import androidx.activity.ComponentActivity
import androidx.wear.ambient.AmbientLifecycleObserver
import futbol.wear.ongoing.TestMatch
import futbol.wear.ui.AmbientModel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner

/** Requirements 4.1, 4.3: ambient state and updates, and the ambient model (Period, score, minutes). */
@RunWith(RobolectricTestRunner::class)
class AmbientControllerTest {
    @Test
    fun enterUpdateExitDriveTheFlows() {
        val ac = Robolectric.buildActivity(ComponentActivity::class.java).create()
        val activity = ac.get()
        var created = 0
        var started = 0
        val a = AmbientController(activity) { _, _ ->
            created++
            object : AmbientLifecycleObserver {
                override val isAmbient = false
                override fun onStart(owner: androidx.lifecycle.LifecycleOwner) { started++ }
            }
        }
        a.attach()
        a.attach() // idempotent
        assertEquals(1, created)
        ac.start() // the observer is registered on the activity lifecycle
        assertEquals(1, started)
        assertFalse(a.ambient.value)
        a.onEnterAmbient(AmbientLifecycleObserver.AmbientDetails(burnInProtectionRequired = true, deviceHasLowBitAmbient = false))
        assertTrue(a.ambient.value)
        val t = a.ambientTick.value
        a.onUpdateAmbient()
        assertEquals(t + 1, a.ambientTick.value)
        a.onExitAmbient()
        assertFalse(a.ambient.value)
    }

    @Test
    fun modelCountUpRoundsMinutesDown() {
        val m = TestMatch(clockDown = false)
        assertNull(AmbientModel.build(m.c, m.settings)) // PreMatch
        m.c.onButton()
        m.advance(12 * 60_000L + 34_000)
        m.c.onGoal(true)
        val a = AmbientModel.build(m.c, m.settings)!!
        assertEquals(AmbientModel("1H", "1-0", "12'"), a)
    }

    @Test
    fun modelCountDownRoundsMinutesUpAndHidesScoreWhenOff() {
        val m = TestMatch(clockDown = true, scoreOn = false, halfLen = 45)
        m.c.onButton()
        m.advance(10 * 60_000L + 30_000) // 34:30 left
        assertEquals(AmbientModel("1H", null, "35'"), AmbientModel.build(m.c, m.settings))
        m.advance(35 * 60_000L) // 45:30, past the Period Length: counts up
        assertEquals("45'", AmbientModel.build(m.c, m.settings)!!.clockText)
    }
}
