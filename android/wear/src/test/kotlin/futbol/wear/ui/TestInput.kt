package futbol.wear.ui
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
/**
 * Gesture helpers for tests that run with `mainClock.autoAdvance = false`: the clock moves only
 * here, so the 800 ms hold timeout sees real elapsed time, and every step applies pending
 * snapshot writes before the next frame.
 */
fun ComposeTestRule.frame(ms: Long = 50) {
    Snapshot.sendApplyNotifications()
    mainClock.advanceTimeBy(ms)
    Snapshot.sendApplyNotifications()
    mainClock.advanceTimeByFrame()
}
/** Finger down at [at] (default the centre), held for [ms], then up. */
fun ComposeTestRule.press(tag: String, ms: Long, at: (TouchInjectionScope.() -> Offset)? = null) {
    onNodeWithTag(tag).performTouchInput { down(at?.invoke(this) ?: center) }
    mainClock.advanceTimeBy(ms)
    onNodeWithTag(tag).performTouchInput { up() }
    frame()
}
/** A vertical drag of [dyDp] (negative = up) in ten steps over [totalMs] of clock time. */
fun ComposeTestRule.drag(tag: String, dyDp: Float, totalMs: Long) {
    var dy = 0f
    onNodeWithTag(tag).performTouchInput {
        dy = dyDp.dp.toPx()
        down(Offset(centerX, centerY - dy / 2))
    }
    repeat(10) {
        mainClock.advanceTimeBy(totalMs / 10)
        onNodeWithTag(tag).performTouchInput { moveBy(Offset(0f, dy / 10)) }
    }
    onNodeWithTag(tag).performTouchInput { up() }
    frame()
}
