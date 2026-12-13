package futbol.wear.ui
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.ListHeader
import androidx.wear.compose.material3.SwitchButton
import androidx.wear.compose.material3.Text
import futbol.core.MatchController
import futbol.core.SettingsModel
import futbol.core.Strings
import futbol.core.present.MenuModel
import kotlinx.coroutines.delay
/**
 * Settings logic behind [SettingsScreen] (Requirements 6.1, 6.3, 6.5). Lists come from the Core
 * MenuModel (Settings and its value lists; Max HR from [maxHrChoices]); every change goes through
 * the MatchController `apply*` methods, which call SettingsModel with its validation and the
 * in-Match rules (ET cap, alert re-arm, Score tracking from the next Match, journal entry).
 * Number of Periods is not offered: it is fixed at 2 (Parity F28). The Recording tip is
 * Garmin-only and absent (6.5). [run] is [WearActions.intent]: the Core is read on the main thread.
 */
class SettingsUi(
    private val run: ((MatchController) -> Unit) -> Unit,
    private val settings: SettingsModel,
    /** Called with the Settings_Push key after each accepted change (task 6.29: the watch value wins). */
    private val onChanged: (String) -> Unit = {},
) {
    enum class Result { SAVED, NOT_SAVED, REJECTED }
    fun menu(): MenuModel {
        var m: MenuModel? = null
        run { c -> m = MenuModel.settings(c, settings) }
        return m!!
    }
    /** The value list of a picker item, null for a toggle item. */
    fun choices(id: MenuModel.Id): MenuModel? = when (id) {
        MenuModel.Id.HALF_LENGTH -> MenuModel.halfLengthChoices(settings)
        MenuModel.Id.ET_LENGTH -> MenuModel.etLengthChoices(settings)
        MenuModel.Id.POSITION -> MenuModel.positionChoices(settings)
        MenuModel.Id.MAX_HR -> maxHrChoices(settings)
        else -> null
    }
    /**
     * Applies [value] to the setting [id]. REJECTED: the Core refused it (nothing changed or
     * written). NOT_SAVED: the value applies for this run but the store write failed ("Not saved").
     */
    fun apply(id: MenuModel.Id, value: Any?): Result {
        var ok = false
        run { c ->
            ok = when (id) {
                MenuModel.Id.HALF_LENGTH -> c.applyHalfLength(value)
                MenuModel.Id.ET_LENGTH -> c.applyEtLength(value)
                MenuModel.Id.POSITION -> c.applyPosition(value)
                MenuModel.Id.SCORE_TRACKING -> c.applyScoreEnabled(value)
                MenuModel.Id.COUNT_DOWN -> c.applyClockDown(value)
                MenuModel.Id.KNOCKOUT -> c.applyKnockout(value)
                MenuModel.Id.MAX_HR -> c.applyMaxHr(value)
                else -> false
            }
        }
        if (ok) pushKey(id)?.let(onChanged)
        return when {
            !ok -> Result.REJECTED
            settings.lastWriteFailed() -> Result.NOT_SAVED
            else -> Result.SAVED
        }
    }
    private fun pushKey(id: MenuModel.Id): String? = when (id) {
        MenuModel.Id.HALF_LENGTH -> "halfLen"
        MenuModel.Id.ET_LENGTH -> "etLen"
        MenuModel.Id.POSITION -> "position"
        MenuModel.Id.SCORE_TRACKING -> "scoreOn"
        MenuModel.Id.COUNT_DOWN -> "clockDown"
        MenuModel.Id.KNOCKOUT -> "knockout"
        MenuModel.Id.MAX_HR -> "maxHr"
        else -> null
    }
}
/**
 * Implemented by the [WearActions] owner to hand the Settings overlay the SettingsModel the
 * MatchController uses (MatchService.settings); null until the service is bound. MainActivity
 * implements it as `override val settings get() = service.value?.settings`.
 */
interface SettingsAccess {
    val settings: SettingsModel?
    /** A setting changed on the watch (Settings_Push key); MainActivity forwards it to MatchService. */
    fun onSettingChanged(key: String) {}
}
/**
 * The seam WearRoot calls: resolves the SettingsModel through [SettingsAccess]. Without one
 * (service not bound yet) only back works, and it closes the overlay.
 */
@Composable
fun SettingsScreen(actions: WearActions, onClose: () -> Unit) {
    val s = (actions as? SettingsAccess)?.settings
    if (s != null) SettingsScreen(actions, s, onClose) else BackHandler { onClose() }
}
const val SETTINGS_LIST_TAG = "settings:list"
const val NOT_SAVED_TAG = "settings:notSaved"
/** Test tag of a Settings list item: `setting:<Id name>`. */
fun settingTag(id: MenuModel.Id): String = "setting:" + id.name
/**
 * Settings overlay: the Settings list (toggles flip in place, other items open a [NumberPicker]).
 * Back in a picker returns to the list; back on the list calls [onClose]. A failed store write
 * shows "Not saved" for 2 s (Requirement 6.2, Parity F22). [settings] is MatchService.settings,
 * the same SettingsModel the MatchController uses.
 */
@Composable
fun SettingsScreen(actions: WearActions, settings: SettingsModel, onClose: () -> Unit) {
    val ui = remember(actions, settings) {
        SettingsUi(actions::intent, settings) { k -> (actions as? SettingsAccess)?.onSettingChanged(k) }
    }
    var picker by remember { mutableStateOf<MenuModel.Id?>(null) }
    // Bumped after each change so the list re-reads the Core.
    var revision by remember { mutableIntStateOf(0) }
    var notSaved by remember { mutableIntStateOf(0) }
    fun change(id: MenuModel.Id, v: Any?) {
        if (ui.apply(id, v) == SettingsUi.Result.NOT_SAVED) notSaved++
        revision++
    }
    BackHandler { if (picker != null) picker = null else onClose() }
    Box(Modifier.fillMaxSize().background(WearColors.bg)) {
        val open = picker?.let { ui.choices(it) }
        if (open != null) {
            NumberPicker(open) { v ->
                change(picker!!, v)
                picker = null
            }
        } else {
            val menu = remember(revision) { ui.menu() }
            val state = rememberScalingLazyListState()
            ScalingLazyColumn(Modifier.fillMaxSize().testTag(SETTINGS_LIST_TAG), state = state) {
                item { ListHeader { Text(menu.title ?: "") } }
                items(menu.items) { item ->
                    val t = item.toggle
                    if (t != null) {
                        SwitchButton(
                            checked = t,
                            onCheckedChange = { change(item.id, it) },
                            modifier = Modifier.fillMaxWidth().testTag(settingTag(item.id)),
                            label = { Text(item.label) },
                            secondaryLabel = item.sublabel?.let { s -> { Text(s) } },
                        )
                    } else {
                        Button(
                            onClick = { picker = item.id },
                            modifier = Modifier.fillMaxWidth().testTag(settingTag(item.id)),
                            colors = ButtonDefaults.filledTonalButtonColors(),
                            label = { Text(item.label) },
                            // The current value, in ACCENT (watch-ui-redesign "Menus, Save menu and Settings (Wear OS)").
                            secondaryLabel = item.sublabel?.let { s -> { Text(s, color = WearColors.accent) } },
                        )
                    }
                }
            }
        }
        if (notSaved > 0) {
            var visible by remember(notSaved) { mutableStateOf(true) }
            LaunchedEffect(notSaved) {
                delay(2000)
                visible = false
            }
            if (visible) {
                Text(Strings.text("NotSaved"), Modifier.align(Alignment.Center).testTag(NOT_SAVED_TAG))
            }
        }
    }
}
