package futbol.phone
import androidx.activity.compose.BackHandler
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import futbol.phone.live.LiveScreen
import futbol.phone.settings.SettingsScreen
import futbol.phone.store.MatchStore
import futbol.phone.ui.MatchDetailScreen
import futbol.phone.ui.MatchListScreen
import futbol.phone.ui.PrivacyScreen
/** Every screen of the companion (plan D7). Written once in task 6.1; screens replace their own files. */
sealed interface Route {
    data object List : Route
    data class Detail(val id: String) : Route
    data object Settings : Route
    data object Live : Route
    data object Privacy : Route
    companion object {
        fun encode(r: Route): String = when (r) {
            List -> "list"
            is Detail -> "detail:" + r.id
            Settings -> "settings"
            Live -> "live"
            Privacy -> "privacy"
        }
        fun decode(s: String): Route = when {
            s == "settings" -> Settings
            s == "live" -> Live
            s == "privacy" -> Privacy
            s.startsWith("detail:") && MatchStore.isValidId(s.removePrefix("detail:")) -> Detail(s.removePrefix("detail:"))
            else -> List
        }
        val saver: Saver<Route, String> = Saver(save = { encode(it) }, restore = { decode(it) })
    }
}
/** Plain state-based navigation: the list is the root, every other route goes back to it. */
@Composable
fun AppNav(store: MatchStore) {
    var route by rememberSaveable(stateSaver = Route.saver) { mutableStateOf<Route>(Route.List) }
    val back = { route = Route.List }
    BackHandler(enabled = route != Route.List) { back() }
    when (val r = route) {
        Route.List -> MatchListScreen(
            store = store,
            onOpen = { id -> route = Route.Detail(id) },
            onSettings = { route = Route.Settings },
            onLive = { route = Route.Live },
            onPrivacy = { route = Route.Privacy },
        )
        is Route.Detail -> MatchDetailScreen(store = store, id = r.id, onBack = back)
        Route.Settings -> SettingsScreen(onBack = back)
        Route.Live -> LiveScreen(onBack = back)
        Route.Privacy -> PrivacyScreen(onBack = back)
    }
}
