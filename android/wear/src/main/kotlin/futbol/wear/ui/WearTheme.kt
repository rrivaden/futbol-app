package futbol.wear.ui
import androidx.compose.ui.graphics.Color
import futbol.core.Theme
/** Core [Theme.Role] colours as Compose colours (design "Theme"). */
val Theme.Role.color: Color get() = Color(0xFF000000.toInt() or rgb)
object WearColors {
    val bg = Theme.Role.BG.color
    val text = Theme.Role.TEXT.color
    val muted = Theme.Role.MUTED.color
    val dim = Theme.Role.DIM.color
    val accent = Theme.Role.ACCENT.color
    val stoppage = Theme.Role.STOPPAGE.color
    val bad = Theme.Role.BAD.color
    val home = Theme.Role.HOME.color
    val away = Theme.Role.AWAY.color
}
