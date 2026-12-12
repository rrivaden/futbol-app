package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.ActionBarModel
/** Height share of the Action_Bar (design "Input on Wear OS": bottom 20 %). */
const val ACTION_BAR_FRACTION = 0.2f
/**
 * The Primary_Action bar at the bottom 20 % of the screen. On round screens the label is kept
 * to the middle 60 % of the width so it stays inside the chord. The button acts while locked
 * (the model's [ActionBarModel.enabled] is true in every state with a bar).
 */
@Composable
fun BoxScope.ActionBar(model: ActionBarModel, onPrimary: () -> Unit) {
    val round = LocalConfiguration.current.isScreenRound
    Box(
        Modifier
            .align(Alignment.BottomCenter)
            .fillMaxWidth()
            .fillMaxHeight(ACTION_BAR_FRACTION)
            .background(WearColors.accent)
            .testTag("actionBar")
            .clickable(enabled = model.enabled, role = Role.Button, onClick = onPrimary),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            model.label,
            color = WearColors.bg,
            fontSize = 14.sp,
            maxLines = 1,
            modifier = if (round) Modifier.fillMaxWidth(0.6f) else Modifier,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
        )
    }
}
