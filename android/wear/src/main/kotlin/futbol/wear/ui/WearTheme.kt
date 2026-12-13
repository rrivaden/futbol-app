package futbol.wear.ui
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.ColorScheme
import androidx.wear.compose.material3.MaterialTheme
import futbol.core.Theme
/** Core [Theme.Role] colours as Compose colours (design "Theme"). */
val Theme.Role.color: Color get() = Color(0xFF000000.toInt() or rgb)
/** The colour of a role used for text or a glyph on black: BAD and ZONE_5 become badText (6.2:1). */
val Theme.Role.ink: Color get() = if (this == Theme.Role.BAD || this == Theme.Role.ZONE_5) WearColors.badText else color
/** A 0xRRGGBB value as an opaque Compose colour. */
fun rgbColor(rgb: Int): Color = Color(0xFF000000.toInt() or rgb)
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
    /** Red for text and glyphs on black (Theme.BAD_TEXT, 6.2:1); BAD stays the fill. */
    val badText = rgbColor(Theme.BAD_TEXT)
    /** Menu, Settings and dismiss rows (watch-ui-redesign "Colour (Wear OS)"). */
    const val SURFACE_RGB = 0x1F1F1F
    val surface = rgbColor(SURFACE_RGB)
    /** Locked or disabled Action_Bar. */
    const val LOCKED_RGB = 0x333333
    val locked = rgbColor(LOCKED_RGB)
    /** BG or TEXT on a [role] fill, whichever contrasts more (Theme.textOn). */
    fun textOn(role: Theme.Role): Color = Theme.textOn(role).color
}
/**
 * The text styles of the watch-ui-redesign "Type scale (Wear OS)". All sizes are in sp, so they
 * follow the font scale; no fontSize literal appears outside this object. Line heights are set so
 * row heights do not depend on the glyphs drawn (the ambient screen keeps the awake positions).
 */
object WearType {
    private const val TNUM = "tnum"
    private val tight = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.Both)
    /** A style of [size] sp whose line height is [line] times the size (kept in sp, so it can convert to px). */
    private fun style(size: Float, line: Float, weight: FontWeight = FontWeight.Normal, tnum: Boolean = false, trim: Boolean = false) = TextStyle(
        fontSize = size.sp,
        lineHeight = (size * line).sp,
        fontWeight = weight,
        fontFeatureSettings = if (tnum) TNUM else null,
        lineHeightStyle = if (trim) tight else null,
        // No font padding, so a line is exactly its line height (rows keep their positions).
        platformStyle = PlatformTextStyle(includeFontPadding = false),
    )
    val hero = style(50f, 1.0f, FontWeight.SemiBold, tnum = true, trim = true)
    val heroSmall = hero.resized(38.sp)
    val sidelineClock = hero.resized(32.sp)
    val fullTimePill = hero.resized(28.sp).copy(fontWeight = FontWeight.Bold)
    val preMatchHalf = hero.resized(28.sp)
    val score = style(24f, 0.85f, FontWeight.Bold, tnum = true, trim = true)
    val value = style(18f, 1.15f, FontWeight.SemiBold, tnum = true)
    val tileValue = style(16f, 1.0f, FontWeight.SemiBold, tnum = true, trim = true)
    val body = style(15f, 1.2f)
    val bodyBold = style(15f, 1.2f, FontWeight.Bold)
    val action = style(16f, 1.2f, FontWeight.SemiBold)
    val label = style(13f, 1.15f)
    /** The label line of a stat tile: tighter, so four tile rows fit the Summary page. */
    val tileLabel = style(13f, 0.95f, trim = true)
    val overlayTitle = style(22f, 1.15f, FontWeight.Bold)
}
/** [this] at [size], with the line height scaled in proportion. */
fun TextStyle.resized(size: TextUnit): TextStyle {
    val ratio = if (fontSize.value > 0f) lineHeight.value / fontSize.value else 1.2f
    return copy(fontSize = size, lineHeight = (size.value * ratio).sp)
}
/**
 * [base] scaled so that its rendered size is at most [base] at font scale [cap]: the last layout
 * variant of a match screen uses it for the Hero, Hero small and Score roles (Requirement 7.2).
 */
@Composable
fun cappedSp(base: TextUnit, cap: Float = 1f): TextUnit {
    val scale = LocalDensity.current.fontScale
    return if (scale <= cap) base else (base.value * cap / scale).sp
}
/** [style] with its font size capped by [cappedSp]. */
@Composable
fun capped(style: TextStyle): TextStyle = style.resized(cappedSp(style.fontSize))
/**
 * The Wear Material 3 colour scheme of the app ("Colour (Wear OS)"): black background, dark rows,
 * ACCENT for the selected or on state, so lists and pickers lose the default lavender.
 */
private val futbolScheme = ColorScheme(
    primary = WearColors.accent,
    primaryDim = WearColors.accent,
    primaryContainer = WearColors.accent,
    onPrimary = WearColors.bg,
    onPrimaryContainer = WearColors.bg,
    surfaceContainerLow = WearColors.surface,
    surfaceContainer = WearColors.surface,
    surfaceContainerHigh = WearColors.locked,
    onSurface = WearColors.text,
    onSurfaceVariant = WearColors.muted,
    outline = WearColors.muted,
    outlineVariant = WearColors.dim,
    background = WearColors.bg,
    onBackground = WearColors.text,
    error = WearColors.badText,
    onError = WearColors.bg,
    errorContainer = WearColors.bad,
    onErrorContainer = WearColors.text,
)
/** Wraps the whole [WearRoot] (awake and ambient) in the app scheme. */
@Composable
fun FutbolWearTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = futbolScheme, content = content)
}
