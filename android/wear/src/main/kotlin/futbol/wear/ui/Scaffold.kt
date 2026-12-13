package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.CurvedTextStyle
import androidx.wear.compose.material3.TimeSource
import androidx.wear.compose.material3.TimeText
import androidx.wear.compose.material3.TimeTextDefaults
import androidx.wear.compose.material3.timeTextCurvedText
import androidx.wear.compose.material3.timeTextSeparator
/** Fixed sizes of the Wear scaffold (watch-ui-redesign "Layout (Wear OS)"). */
object WearMetrics {
    /** Header reserve at the top of the content box: 24 dp on 227 dp screens, 20 dp on 192 dp screens. */
    fun headerHeight(screenWidth: Dp): Dp = if (screenWidth >= 210.dp) 24.dp else 20.dp
    /** Side padding of the body: 11 % of the width on round screens, 8 dp on square screens. */
    fun sidePadding(round: Boolean, screenWidth: Dp): Dp = if (round) screenWidth * 0.11f else 8.dp
    /** Extra trailing padding on paged screens, for the page indicator. */
    val pagedPadding = 6.dp
    /** How far the round header moves inward on Data Page 0, inside the progress ring. */
    val ringInset = 12.dp
    /** Largest sweep of the curved header (title, separator and time). */
    const val headerSweep = 100f
    /** Distance of the page indicator from the trailing edge. */
    fun indicatorPadding(round: Boolean): Dp = if (round) 14.dp else 4.dp
}
/**
 * The `content` box and the body inside it, in pixels. The drawn region lines sit at the
 * content-box halves `InputPolicy.onTap` uses (integer `w / 2`, `h / 2`), given here in body
 * coordinates ("Region lines").
 */
data class ContentBox(
    val widthPx: Int,
    val heightPx: Int,
    val bodyTopPx: Int,
    val bodyStartPx: Int,
    val bodyHeightPx: Int,
    val bodyWidthPx: Int,
) {
    val splitXInBody: Int get() = widthPx / 2 - bodyStartPx
    val splitYInBody: Int get() = heightPx / 2 - bodyTopPx
    /** An x position given as a fraction of the content width, in body coordinates (the pill centres). */
    fun xInBody(fraction: Float): Int = (widthPx * fraction).toInt() - bodyStartPx
}
val LocalContentBox = compositionLocalOf { ContentBox(0, 0, 0, 0, 0, 0) }
/** Null in production (the system time); the screenshot tests provide a fixed "10:09". */
val LocalTimeSource = staticCompositionLocalOf<TimeSource?> { null }
/** Set by FitTest: (tag, chosen variant or -1, measured heights). Null in production. */
val LocalFitReport = staticCompositionLocalOf<((String, Int, List<Int>) -> Unit)?> { null }
/**
 * The frame of every match screen, placed inside the unchanged `content` box: a header reserve
 * at the top (the time text itself is drawn by [HeaderTime] from the root), side padding, and the
 * page indicator at the trailing edge when [pageCount] > 1. Provides [LocalContentBox].
 * [headerExtra] adds room below the header (the ring inset on round Data Page 0).
 */
@Composable
fun WearMatchScaffold(
    pageCount: Int = 1,
    page: Int = 0,
    headerExtra: Dp = 0.dp,
    /** False on the ambient screen: it keeps the paged padding but draws no dots. */
    showIndicator: Boolean = true,
    content: @Composable BoxScope.() -> Unit,
) {
    val conf = LocalConfiguration.current
    val round = conf.isScreenRound
    val screenW = conf.screenWidthDp.dp
    val density = LocalDensity.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val top = WearMetrics.headerHeight(screenW) + headerExtra
        val side = WearMetrics.sidePadding(round, screenW)
        val end = side + if (pageCount > 1) WearMetrics.pagedPadding else 0.dp
        val box = with(density) {
            val topPx = top.roundToPx()
            val sidePx = side.roundToPx()
            ContentBox(
                widthPx = constraints.maxWidth,
                heightPx = constraints.maxHeight,
                bodyTopPx = topPx,
                bodyStartPx = sidePx,
                bodyHeightPx = (constraints.maxHeight - topPx).coerceAtLeast(0),
                bodyWidthPx = (constraints.maxWidth - sidePx - end.roundToPx()).coerceAtLeast(0),
            )
        }
        CompositionLocalProvider(LocalContentBox provides box) {
            Box(Modifier.fillMaxSize().padding(top = top, start = side, end = end), content = content)
        }
        if (pageCount > 1 && showIndicator) {
            PageIndicator(pageCount, page, Modifier.align(Alignment.CenterEnd).padding(end = WearMetrics.indicatorPadding(round)))
        }
    }
}
/** Vertical dots: the current page 7 dp TEXT, the others 5 dp MUTED, 5 dp apart. Decoration only. */
@Composable
fun PageIndicator(count: Int, current: Int, modifier: Modifier = Modifier) {
    if (count <= 1) return
    val cur = current.coerceIn(0, count - 1)
    Column(modifier.clearAndSetSemantics {}, verticalArrangement = Arrangement.spacedBy(5.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        for (i in 0 until count) {
            val on = i == cur
            Box(Modifier.size(if (on) 7.dp else 5.dp).background(if (on) WearColors.text else WearColors.muted, CircleShape))
        }
    }
}
/**
 * The time of day at the top of a match screen with the screen [title] as a leading segment,
 * drawn from the full-screen root box: the curved Wear Material 3 TimeText on round screens
 * ([ringInset] moves it inside the progress ring), a straight row on square screens. No pointer
 * input, so taps reach the `content` box below it.
 */
@Composable
fun HeaderTime(title: String?, titleColor: Color = WearColors.text, ringInset: Dp = 0.dp, timeColor: Color = WearColors.text) {
    val source = LocalTimeSource.current ?: TimeTextDefaults.rememberTimeSource(TimeTextDefaults.timeFormat())
    val conf = LocalConfiguration.current
    if (conf.isScreenRound) {
        val pad = TimeTextDefaults.ContentPadding
        TimeText(
            modifier = Modifier.clearAndSetSemantics {},
            maxSweepAngle = WearMetrics.headerSweep,
            backgroundColor = Color.Transparent,
            timeSource = source,
            contentPadding = PaddingValues(top = pad.calculateTopPadding() + ringInset),
        ) { time ->
            if (title != null) {
                timeTextCurvedText(title, CurvedTextStyle(color = titleColor, fontSize = WearType.label.fontSize))
                timeTextSeparator(CurvedTextStyle(color = WearColors.muted, fontSize = WearType.label.fontSize))
            }
            timeTextCurvedText(time, CurvedTextStyle(color = timeColor, fontSize = WearType.label.fontSize))
        }
    } else {
        val time = source.currentTime()
        val text = buildAnnotatedString {
            if (title != null) {
                withStyle(SpanStyle(color = titleColor)) { append(title) }
                withStyle(SpanStyle(color = WearColors.muted)) { append(" \u00B7 ") }
            }
            withStyle(SpanStyle(color = timeColor)) { append(time) }
        }
        val h = WearMetrics.headerHeight(conf.screenWidthDp.dp)
        Box(Modifier.fillMaxWidth().height(h).padding(horizontal = 12.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            val max = WearType.label.fontSize
            BasicText(
                text,
                style = WearType.label.copy(textAlign = TextAlign.Center),
                maxLines = 1,
                softWrap = false,
                autoSize = TextAutoSize.StepBased(minFontSize = max * 0.7f, maxFontSize = max, stepSize = max * 0.05f),
            )
        }
    }
}
/**
 * Compose's ViewThatFits: shows the first of [variants] whose height (measured at the incoming
 * width, unbounded height) fits the incoming maximum height, else the last one, clipped. The
 * variants are measured under cleared semantics and never placed; only the chosen one is composed
 * again under the "placed" slot with semantics, placed at its measured height and aligned by
 * [alignment]. Variants use no weight or fillMaxHeight. Reports to [LocalFitReport].
 */
@Composable
fun FitFirst(tag: String, vararg variants: @Composable () -> Unit, modifier: Modifier = Modifier, alignment: Alignment = Alignment.Center) {
    val report = LocalFitReport.current
    val list = variants.toList()
    SubcomposeLayout(modifier.clipToBounds()) { c ->
        val loose = Constraints(maxWidth = c.maxWidth)
        val heights = ArrayList<Int>(list.size)
        var chosen = -1
        for (i in list.indices) {
            val v = list[i]
            val h = subcompose("measure" to i) { Box(Modifier.clearAndSetSemantics {}) { v() } }.maxOfOrNull { it.measure(loose).height } ?: 0
            heights += h
            if (h <= c.maxHeight) { chosen = i; break }
        }
        val pick = if (chosen >= 0) chosen else list.lastIndex
        val placed = subcompose("placed") { list[pick]() }.map { it.measure(loose) }
        report?.invoke(tag, chosen, heights)
        val w = if (c.hasBoundedWidth) c.maxWidth else (placed.maxOfOrNull { it.width } ?: 0)
        val h = if (c.hasBoundedHeight) c.maxHeight else (placed.maxOfOrNull { it.height } ?: 0)
        layout(w, h) {
            placed.forEach { p ->
                val pos = alignment.align(androidx.compose.ui.unit.IntSize(p.width, p.height), androidx.compose.ui.unit.IntSize(w, h), layoutDirection)
                p.place(pos)
            }
        }
    }
}
