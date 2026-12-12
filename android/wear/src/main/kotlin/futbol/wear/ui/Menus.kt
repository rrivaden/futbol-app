package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.MenuModel
/** One menu item: label, optional sublabel, optional on/off toggle value. */
@Composable
fun MenuRow(label: String, sublabel: String?, enabled: Boolean, toggle: Boolean?, onClick: () -> Unit, tag: String) {
    Column(
        Modifier
            .fillMaxWidth(0.85f)
            .padding(vertical = 2.dp)
            .background(WearColors.dim.copy(alpha = if (enabled) 1f else 0.4f), RoundedCornerShape(16.dp))
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .testTag(tag),
    ) {
        Text(label, color = if (enabled) WearColors.text else WearColors.muted, fontSize = 15.sp)
        val sub = sublabel ?: toggle?.let { if (it) "\u25CF" else "\u25CB" }
        sub?.let { Text(it, color = WearColors.muted, fontSize = 12.sp) }
    }
}
/**
 * A Core [MenuModel] as a scrolling list (Match Menu, half prompt, Full-Time Decision, Save menu).
 * Each row has the test tag `menu:<Id>`.
 */
@Composable
fun MenuScreen(model: MenuModel, onItem: (MenuModel.Item) -> Unit) {
    Column(
        Modifier.fillMaxSize().background(WearColors.bg).verticalScroll(rememberScrollState()).padding(vertical = 24.dp).testTag("menu"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        model.title?.let { Text(it, color = WearColors.text, fontSize = 16.sp, textAlign = TextAlign.Center) }
        model.items.forEach { item ->
            MenuRow(item.label, item.sublabel, item.enabled, item.toggle, { onItem(item) }, "menu:${item.id}")
        }
    }
}
