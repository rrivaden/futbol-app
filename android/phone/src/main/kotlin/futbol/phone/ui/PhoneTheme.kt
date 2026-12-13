package futbol.phone.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import futbol.core.Theme

private fun c(r: Theme.Role) = Color(0xFF000000.toInt() or r.rgb)

/** Core Theme tokens mapped onto a Material3 dark scheme (plan D7). */
@Composable
fun PhoneTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = c(Theme.Role.ACCENT),
            onPrimary = c(Theme.onColor(Theme.Role.ACCENT)),
            background = c(Theme.Role.BG),
            onBackground = c(Theme.Role.TEXT),
            surface = c(Theme.Role.BG),
            onSurface = c(Theme.Role.TEXT),
            onSurfaceVariant = c(Theme.Role.MUTED),
            error = c(Theme.Role.BAD),
        ),
        content = content,
    )
}
