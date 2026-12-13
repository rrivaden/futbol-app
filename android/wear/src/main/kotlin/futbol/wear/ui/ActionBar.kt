package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import futbol.core.Theme
import futbol.core.present.ActionBarModel
/** Height share of the Action_Bar (design "Input on Wear OS": bottom 20 %). */
const val ACTION_BAR_FRACTION = 0.2f
/** Action_Bar label ids of a due half prompt: the bar turns STOPPAGE (watch-ui-redesign "Action_Bar"). */
val PROMPT_LABEL_IDS = setOf("HalfPrompt", "FullPrompt", "EtHalfPrompt", "EndOfEtPrompt")
/**
 * The bottom segment of the round screen: the bar's rectangle clipped to the screen circle (the
 * bar is the bottom 20 % of a screen as wide as it is tall), so its bottom edge follows the bezel.
 */
private object RoundBarShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val r = size.width / 2
        val circle = Path().apply { addOval(Rect(0f, size.height - 2 * r, 2 * r, size.height)) }
        val bar = Path().apply { addRect(Rect(0f, 0f, size.width, size.height)) }
        return Outline.Generic(Path().apply { op(bar, circle, PathOperation.Intersect) })
    }
}
/**
 * The Primary_Action bar at the bottom 20 % of the screen. On round screens the label is kept
 * to the middle 60 % of the width so it stays inside the chord. The button acts while locked
 * (the model's [ActionBarModel.enabled] is true in every state with a bar); [locked] only changes
 * its look (dark fill, lock glyph with tag `locked`, MUTED label).
 */
@Composable
fun ActionBar(model: ActionBarModel, onPrimary: () -> Unit, locked: Boolean = false) {
    val (fill, ink) = when {
        locked || !model.enabled -> WearColors.locked to WearColors.muted
        model.labelId in PROMPT_LABEL_IDS -> WearColors.stoppage to WearColors.textOn(Theme.Role.STOPPAGE)
        else -> WearColors.accent to WearColors.textOn(Theme.Role.ACCENT)
    }
    BarFrame(
        Modifier.background(fill).testTag("actionBar").clickable(enabled = model.enabled, role = Role.Button, onClick = onPrimary),
    ) { BarLabel(model.label, ink, lock = locked) }
}
/** The ambient Action_Bar: the same shape as a 2 dp MUTED outline with the [label], no fill, no action. */
@Composable
fun AmbientActionBar(label: String?) {
    val round = LocalConfiguration.current.isScreenRound
    BarFrame(Modifier.border(2.dp, WearColors.muted, if (round) RoundBarShape else RectangleShape)) {
        label?.let { BarLabel(it, WearColors.muted, lock = false) }
    }
}
@Composable
private fun BarFrame(modifier: Modifier, content: @Composable () -> Unit) {
    val round = LocalConfiguration.current.isScreenRound
    Box(
        Modifier
            .fillMaxWidth()
            .fillMaxHeight(ACTION_BAR_FRACTION)
            .clip(if (round) RoundBarShape else RectangleShape)
            .then(modifier),
        contentAlignment = Alignment.Center,
    ) { content() }
}
@Composable
private fun BarLabel(label: String, ink: Color, lock: Boolean) {
    val round = LocalConfiguration.current.isScreenRound
    Row(
        if (round) Modifier.fillMaxWidth(0.6f) else Modifier.fillMaxWidth().padding(horizontal = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (lock) Glyph(WearIcon.LOCK, ink, 16.dp, Modifier.testTag("locked"))
        FitText(label, WearType.action, ink, Modifier.weight(1f, fill = false), minScale = 0.7f)
    }
}
