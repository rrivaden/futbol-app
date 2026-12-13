package futbol.wear.ui
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.itemsIndexed
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.ListHeader
import androidx.wear.compose.material3.Text
import futbol.core.SettingsModel
import futbol.core.Strings
import futbol.core.present.MenuModel
/**
 * Max HR value list (Requirement 6.3): Off, then 100..230 bpm, focus on the current value. The
 * Core MenuModel has no Max HR list (it is new on these apps), so it is built here from the
 * SettingsModel bounds; Off is the CHOICE item whose value is null.
 */
fun maxHrChoices(s: SettingsModel): MenuModel {
    val items = ArrayList<MenuModel.Item>(SettingsModel.MAX_HR_MAX - SettingsModel.MAX_HR_MIN + 2)
    items += MenuModel.Item(MenuModel.Id.CHOICE, Strings.text("MaxHrOff"), value = null)
    for (v in SettingsModel.MAX_HR_MIN..SettingsModel.MAX_HR_MAX) items += MenuModel.Item(MenuModel.Id.CHOICE, v.toString(), value = v)
    val cur = s.maxHr()
    return MenuModel(Strings.text("MaxHr"), items, if (cur == null) 0 else cur - SettingsModel.MAX_HR_MIN + 1)
}
/** Test tag of a value item: `choice:<value>`, `choice:off` for the null (Off) value. */
fun choiceTag(value: Int?): String = "choice:" + (value?.toString() ?: "off")
const val PICKER_TAG = "settings:picker"
/**
 * Value picker for one setting: the [model] title and its CHOICE items in a ScalingLazyColumn,
 * centred on [MenuModel.focus]. The column takes rotary (crown/bezel) input by default and
 * requests focus for it when shown. Tapping an item calls [onPick] with its value.
 */
@Composable
fun NumberPicker(model: MenuModel, onPick: (Int?) -> Unit) {
    // Item 0 is the title, so the focused value is item focus + 1.
    val state = rememberScalingLazyListState(initialCenterItemIndex = model.focus + 1)
    ScalingLazyColumn(Modifier.fillMaxSize().testTag(PICKER_TAG), state = state) {
        item { ListHeader { Text(model.title ?: "", textAlign = TextAlign.Center) } }
        itemsIndexed(model.items) { i, item ->
            // The current value is the filled ACCENT row, the others tonal (app scheme).
            Button(
                onClick = { onPick(item.value) },
                modifier = Modifier.fillMaxWidth().testTag(choiceTag(item.value)),
                colors = if (i == model.focus) ButtonDefaults.buttonColors() else ButtonDefaults.filledTonalButtonColors(),
                label = { Text(item.label) },
            )
        }
    }
}
