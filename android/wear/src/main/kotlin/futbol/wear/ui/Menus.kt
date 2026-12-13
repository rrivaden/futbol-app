package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.ListHeader
import androidx.wear.compose.material3.Text
import futbol.core.present.MenuModel
/** Rows that end or discard something: badText label and icon on the tonal row. */
private val DESTRUCTIVE = setOf(MenuModel.Id.END_MATCH, MenuModel.Id.END_SHOOTOUT, MenuModel.Id.DISCARD)
/**
 * One menu item as a Wear Material 3 button (at least 52 dp tall): the icon of its id, the label,
 * the sublabel (MUTED) and, for a toggle that is on, a trailing check (ACCENT). Save is the filled
 * ACCENT row, the destructive rows are tonal with badText; the others tonal.
 */
@Composable
fun MenuRow(item: MenuModel.Item, onClick: () -> Unit) {
    val destructive = item.id in DESTRUCTIVE
    val save = item.id == MenuModel.Id.SAVE
    val colors = if (save) ButtonDefaults.buttonColors() else ButtonDefaults.filledTonalButtonColors()
    val ink = when {
        save -> WearColors.bg
        destructive -> WearColors.badText
        else -> WearColors.text
    }
    val icon = WearIcon.menu(item.id)
    Button(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("menu:${item.id}"),
        enabled = item.enabled,
        colors = colors,
        icon = icon?.let { i -> { Glyph(i, if (item.enabled) ink else WearColors.muted, 24.dp) } },
        secondaryLabel = item.sublabel?.let { s -> { Line(s, WearType.label, if (save) WearColors.bg else WearColors.muted) } },
        label = {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Line(item.label, WearType.body, if (item.enabled) ink else WearColors.muted, Modifier.weight(1f, fill = false), lines = 2)
                if (item.toggle == true) Glyph(WearIcon.CHECK, WearColors.accent, 18.dp)
            }
        },
    )
}
/**
 * A Core [MenuModel] as a ScalingLazyColumn (Match Menu, half prompt, Full-Time Decision, Save
 * menu): the title as a list header, then one row per item with the test tag `menu:<Id>`. The
 * outer container stays opaque and full size, so it covers the header and the state screen.
 */
@Composable
fun MenuScreen(model: MenuModel, onItem: (MenuModel.Item) -> Unit) {
    val state = rememberScalingLazyListState(initialCenterItemIndex = if (model.title != null) 1 else 0)
    ScalingLazyColumn(Modifier.fillMaxSize().background(WearColors.bg).testTag("menu"), state = state) {
        model.title?.let { t ->
            item { ListHeader { Text(t, color = WearColors.text, style = WearType.bodyBold, textAlign = TextAlign.Center) } }
        }
        items(model.items) { item -> MenuRow(item) { onItem(item) } }
    }
}
