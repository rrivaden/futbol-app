package futbol.wear.ui
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.Text
import futbol.core.GpsQuality
import futbol.core.Theme
import futbol.core.present.MenuModel
import futbol.wear.R
/**
 * The icons of the watch-ui-redesign icon table: Material Symbols Rounded as vector drawables in
 * res/drawable (Apache License 2.0). Each role names its drawable; tint comes from [Glyph].
 */
enum class WearIcon(@DrawableRes val res: Int) {
    BALL(R.drawable.ic_sports_soccer),
    WHISTLE(R.drawable.ic_sports),
    FINISH(R.drawable.ic_sports_score),
    TROPHY(R.drawable.ic_emoji_events),
    DISTANCE(R.drawable.ic_distance),
    GPS_OK(R.drawable.ic_location_on),
    GPS_WEAK(R.drawable.ic_location_searching),
    GPS_NONE(R.drawable.ic_location_off),
    HEART(R.drawable.ic_favorite),
    HEART_NONE(R.drawable.ic_heart_broken),
    LOCK(R.drawable.ic_lock),
    PLAY(R.drawable.ic_play_arrow),
    STOP(R.drawable.ic_stop),
    PAUSE(R.drawable.ic_pause),
    UNDO(R.drawable.ic_undo),
    SETTINGS(R.drawable.ic_settings),
    TIMER(R.drawable.ic_timer),
    SAVE(R.drawable.ic_download),
    DISCARD(R.drawable.ic_delete),
    CHECK(R.drawable.ic_check),
    CLOSE(R.drawable.ic_close),
    SYNC(R.drawable.ic_sync),
    SPEED(R.drawable.ic_chevron_right),
    MAX_SPEED(R.drawable.ic_keyboard_double_arrow_right),
    CALORIES(R.drawable.ic_local_fire_department),
    ;
    companion object {
        fun gps(q: GpsQuality): WearIcon = when (q) {
            GpsQuality.OK -> GPS_OK
            GpsQuality.WEAK -> GPS_WEAK
            GpsQuality.NONE -> GPS_NONE
        }
        /** The icon of a menu row by item id (Apple "Menus and prompts"); null for Settings items. */
        fun menu(id: MenuModel.Id): WearIcon? = when (id) {
            MenuModel.Id.END_HALF -> WHISTLE
            MenuModel.Id.END_MATCH, MenuModel.Id.END_SHOOTOUT -> FINISH
            MenuModel.Id.UNDO_GOAL, MenuModel.Id.UNDO_KICK -> UNDO
            MenuModel.Id.SETTINGS -> SETTINGS
            MenuModel.Id.LOCK -> LOCK
            MenuModel.Id.PAUSE -> PAUSE
            MenuModel.Id.EXTRA_TIME -> TIMER
            MenuModel.Id.PENALTIES -> BALL
            MenuModel.Id.SAVE -> SAVE
            MenuModel.Id.DISCARD -> DISCARD
            MenuModel.Id.RESUME -> PLAY
            else -> null
        }
    }
}
/** One [WearIcon] tinted [tint], [size] square, decoration unless [description] is given. */
@Composable
fun Glyph(icon: WearIcon, tint: Color, size: Dp, modifier: Modifier = Modifier, description: String? = null) {
    Icon(painterResource(icon.res), contentDescription = description, modifier = modifier.size(size), tint = tint)
}
/**
 * A one-line text that shrinks to fit its width (the Compose form of minimumScaleFactor):
 * [minScale] of the style size at the smallest. Used for the Hero roles and the Action_Bar label.
 */
@Composable
fun FitText(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier, minScale: Float = 0.6f, align: TextAlign = TextAlign.Center) {
    val max = style.fontSize
    BasicText(
        text,
        modifier,
        style = style.copy(color = color, textAlign = align),
        maxLines = 1,
        softWrap = false,
        autoSize = TextAutoSize.StepBased(minFontSize = max * minScale, maxFontSize = max, stepSize = max * 0.05f),
    )
}
/** A Wear Material 3 one-line (or [lines]-line) text with ellipsis, in [style] and [color]. */
@Composable
fun Line(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier, lines: Int = 1, align: TextAlign? = null) {
    Text(text, modifier, color = color, style = style, maxLines = lines, overflow = TextOverflow.Ellipsis, textAlign = align)
}
/** Five segments, [zone] (1..5) of them filled in the zone colour: the HR zone by count as well as colour. */
@Composable
fun ZoneBar(zone: Int, colour: Color, modifier: Modifier = Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        for (i in 1..5) {
            Box(Modifier.size(width = 7.dp, height = 3.dp).background(if (i <= zone) colour else WearColors.dim, CircleShape))
        }
    }
}
/** One Kick of the Shootout by shape: a check (ACCENT) when scored, a cross (badText) when missed. */
@Composable
fun KickMark(scored: Boolean) {
    Glyph(if (scored) WearIcon.CHECK else WearIcon.CLOSE, if (scored) WearColors.accent else WearColors.badText, 11.dp)
}
/** A score pill: filled in the team colour with digits in textOn, or (ambient) a 2 dp TEXT outline with TEXT digits (no team colour). */
@Composable
fun ScorePill(text: String, role: Theme.Role, style: TextStyle, modifier: Modifier = Modifier, outline: Boolean = false, minWidth: Dp = 48.dp, vertical: Dp = 2.dp) {
    val shape = RoundedCornerShape(50)
    val frame = if (outline) Modifier.border(2.dp, WearColors.text, shape) else Modifier.background(role.color, shape)
    Box(modifier.widthIn(min = minWidth).then(frame).padding(horizontal = 10.dp, vertical = vertical), contentAlignment = Alignment.Center) {
        Text(text, color = if (outline) WearColors.text else WearColors.textOn(role), style = style, maxLines = 1)
    }
}
/** A stat tile: Label over Value, or inline (Label then Value) when [inline]. Optional leading glyph on the label. */
@Composable
fun StatTile(label: String, value: String, modifier: Modifier = Modifier, icon: WearIcon? = null, inline: Boolean = false) {
    if (inline) {
        Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            icon?.let { Glyph(it, WearColors.muted, 12.dp) }
            Line(label, WearType.label, WearColors.muted)
            Line(value, WearType.tileValue, WearColors.text)
        }
    } else {
        Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                icon?.let { Glyph(it, WearColors.muted, 12.dp) }
                Line(label, WearType.tileLabel, WearColors.muted)
            }
            Line(value, WearType.tileValue, WearColors.text)
        }
    }
}
/** Tiles two per row, closing up when one is missing. */
@Composable
fun TileGrid(tiles: List<@Composable (Modifier) -> Unit>, modifier: Modifier = Modifier, gap: Dp = 2.dp) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(gap)) {
        tiles.chunked(2).forEach { row ->
            Row(Modifier.fillMaxWidth()) {
                row.forEach { t -> Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { t(Modifier) } }
                if (row.size == 1) Box(Modifier.weight(1f))
            }
        }
    }
}
/**
 * The square-screen progress row (and Data Page 0 on round screens without the ring): the
 * count-down marker at the leading edge, a 4 dp capsule track with the fill in the middle and the
 * Stoppage Time at the trailing edge. Invisible when [hidden] (ambient keeps its space).
 */
@Composable
fun ProgressBarRow(fraction: Double, inStoppage: Boolean, left: String?, stoppage: String?, modifier: Modifier = Modifier, hidden: Boolean = false) {
    Row(modifier.fillMaxWidth().heightIn(min = 18.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        if (!hidden && left != null) Line(left, WearType.label, WearColors.muted)
        Box(Modifier.weight(1f).height(4.dp).background(if (hidden) Color.Transparent else WearColors.dim, CircleShape)) {
            if (!hidden) {
                val f = if (inStoppage) 1f else fraction.toFloat().coerceIn(0f, 1f)
                Box(Modifier.fillMaxWidth(f).height(4.dp).background(if (inStoppage) WearColors.stoppage else WearColors.accent, CircleShape))
            }
        }
        if (!hidden && stoppage != null) Line(stoppage, WearType.label, WearColors.stoppage)
    }
}
/** A thin bar of [fill] (0..1) for the Summary period pages. */
@Composable
fun FillBar(fill: Double?, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth(0.7f).height(4.dp).background(WearColors.dim, CircleShape)) {
        if (fill != null) Box(Modifier.fillMaxWidth(fill.toFloat().coerceIn(0f, 1f)).height(4.dp).background(WearColors.accent, CircleShape))
    }
}
/**
 * Places its children with their horizontal centres at [centres] (px, in this layout's width;
 * the goal-half pill centres of "Region lines"), vertically centred in the tallest child.
 */
@Composable
fun CentredAt(centres: List<Int>, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Layout(content, modifier) { measurables, c ->
        val loose = c.copy(minWidth = 0, minHeight = 0)
        val ps = measurables.map { it.measure(loose) }
        val h = ps.maxOfOrNull { it.height } ?: 0
        val w = if (c.hasBoundedWidth) c.maxWidth else ps.sumOf { it.width }
        layout(w, h) {
            ps.forEachIndexed { i, p ->
                val cx = centres.getOrElse(i) { w / 2 }
                p.place((cx - p.width / 2).coerceIn(0, (w - p.width).coerceAtLeast(0)), (h - p.height) / 2)
            }
        }
    }
}
/** A fixed-width spacer column for icon alignment in rows. */
@Composable
fun IconSlot(width: Dp, content: @Composable () -> Unit) {
    Box(Modifier.width(width), contentAlignment = Alignment.Center) { content() }
}
