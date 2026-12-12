package futbol.wear.ui
import android.content.Context
import android.view.KeyEvent
import android.view.ViewConfiguration
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitVerticalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.verticalDrag
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.rotary.onRotaryScrollEvent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import futbol.core.InputPolicy
import futbol.wear.ScreenState
import kotlin.math.abs
/** Hold time of the Match Menu / unlock gesture (design "Input on Wear OS": 0.8 s). */
const val HOLD_MS = 800L
/** Vertical drag that changes the page. */
val PAGE_DRAG = 48.dp
/**
 * Taps, 0.8 s hold, vertical page drag and rotary page change on the content area.
 *
 * Taps and holds share one detector (the design's hold snippet) that records cancellation
 * separately: a drag consumed by the page detector below gives neither a tap nor a hold; a
 * finger still down at 800 ms gives one hold and its later up is ignored; an up inside touch
 * slop gives one tap at content-area pixels (with the area's [IntSize], so `InputPolicy.onTap`
 * keeps its integer w/2, h/2 rules). The page detector sits after the tap/hold detector in the
 * chain, so it sees the Main pass first and its consumption cancels the hold. [onPage] gets
 * `InputPolicy.SWIPE_UP` (drag up, rotary forward) or `SWIPE_DOWN`.
 */
fun Modifier.matchInput(
    onTap: (Offset, IntSize) -> Unit,
    onHold: () -> Unit,
    onPage: (Int) -> Unit,
): Modifier = composed {
    val tap by rememberUpdatedState(onTap)
    val hold by rememberUpdatedState(onHold)
    val page by rememberUpdatedState(onPage)
    val dragPx = with(LocalDensity.current) { PAGE_DRAG.toPx() }
    val context = LocalContext.current
    val detent = remember(context) { ViewConfiguration.get(context).scaledVerticalScrollFactor.coerceAtLeast(1f) }
    val focus = remember { FocusRequester() }
    val rotary = remember { floatArrayOf(0f) }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    this
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown()
                var cancelled = false
                val up = withTimeoutOrNull(HOLD_MS) {
                    waitForUpOrCancellation().also { if (it == null) cancelled = true }
                }
                when {
                    cancelled -> Unit // consumed by the page detector or left the bounds
                    up == null -> hold() // 800 ms with the finger still down; the later up is ignored
                    (up.position - down.position).getDistance() < viewConfiguration.touchSlop -> tap(down.position, size)
                }
            }
        }
        .pointerInput(Unit) {
            // Page drag: past touch slop the pointer is consumed (which cancels the tap/hold
            // detector); on up, the whole vertical distance from the down decides the page.
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                var last = down.position
                val start = awaitVerticalTouchSlopOrCancellation(down.id) { change, _ ->
                    change.consume()
                    last = change.position
                } ?: return@awaitEachGesture
                last = start.position
                val ended = verticalDrag(start.id) { change ->
                    change.consume()
                    last = change.position
                }
                val dy = last.y - down.position.y
                if (ended && abs(dy) > dragPx) page(if (dy < 0) InputPolicy.SWIPE_UP else InputPolicy.SWIPE_DOWN)
            }
        }
        .onRotaryScrollEvent { e ->
            rotary[0] += e.verticalScrollPixels
            if (abs(rotary[0]) >= detent) {
                page(if (rotary[0] > 0) InputPolicy.SWIPE_UP else InputPolicy.SWIPE_DOWN)
                rotary[0] = 0f
            }
            true
        }
        .focusRequester(focus)
        .focusable()
}
/**
 * Bridge from MainActivity.onKeyDown to the composed root: WearRoot registers its
 * Primary_Action while composed. [hasStemButtons] stands for
 * `WearableButtons.getButtonCount(context) > 1`; `androidx.wear:wear-input` is not a dependency,
 * and a watch only sends KEYCODE_STEM_1 when it has a multifunction button, so it defaults to true.
 */
object KeyBridge {
    @Volatile var primary: (() -> Unit)? = null
    @Volatile var hasStemButtons: (Context) -> Boolean = { true }
}
/**
 * Hardware keys forwarded by MainActivity. KEYCODE_STEM_1 is the Primary_Action (first press
 * only; repeats are consumed). Back is never consumed here (BackHandler owns it). Any other key,
 * STEM_2/STEM_3 included, is consumed with no action while `InputPolicy.consumesUnmapped`.
 */
fun onWearKey(state: ScreenState?, actions: WearActions, keyCode: Int, event: KeyEvent): Boolean {
    if (keyCode == KeyEvent.KEYCODE_BACK) return false
    if (keyCode == KeyEvent.KEYCODE_STEM_1) {
        val ctx = actions as? Context
        val primary = KeyBridge.primary
        if (primary != null && (ctx == null || KeyBridge.hasStemButtons(ctx))) {
            if (event.repeatCount == 0) primary()
            return true
        }
    }
    val st = state?.view?.state ?: return false
    return InputPolicy.consumesUnmapped(st)
}
