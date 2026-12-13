package futbol.phone.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import futbol.core.Strings
import futbol.core.record.RoutePoint
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow

/**
 * Local projection of a route for drawing (north up): an equirectangular projection around the
 * route's centre in metres, scaled to fit a [w] x [h] box with [pad] on each side, aspect kept.
 */
object RouteProjection {
    private const val R_M = 6_371_008.8

    data class Projected(val points: List<Pair<Float, Float>>, val metresPerPx: Double)

    fun project(route: List<RoutePoint>, w: Float, h: Float, pad: Float): Projected? {
        if (route.isEmpty() || w <= 2 * pad || h <= 2 * pad) return null
        val lat0 = (route.minOf { it.lat } + route.maxOf { it.lat }) / 2
        val lon0 = (route.minOf { it.lon } + route.maxOf { it.lon }) / 2
        val k = Math.toRadians(1.0) * R_M
        val xs = route.map { (it.lon - lon0) * k * cos(Math.toRadians(lat0)) }
        val ys = route.map { (it.lat - lat0) * k }
        val spanX = max(xs.max() - xs.min(), 1.0)
        val spanY = max(ys.max() - ys.min(), 1.0)
        val scale = minOf((w - 2 * pad) / spanX, (h - 2 * pad) / spanY) // px per metre
        val cx = w / 2.0
        val cy = h / 2.0
        val midX = (xs.max() + xs.min()) / 2
        val midY = (ys.max() + ys.min()) / 2
        val pts = xs.indices.map { i -> ((cx + (xs[i] - midX) * scale).toFloat() to (cy - (ys[i] - midY) * scale).toFloat()) }
        return Projected(pts, 1.0 / scale)
    }

    /** Largest 1, 2 or 5 x 10^n metres not above [maxM] (scale bar length); at least 1 m. */
    fun niceLength(maxM: Double): Double {
        if (maxM < 1.0) return 1.0
        val p = 10.0.pow(floor(log10(maxM)))
        return listOf(5.0, 2.0, 1.0).map { it * p }.first { it <= maxM }
    }

    fun lengthText(m: Double): String = if (m >= 1000) "${(m / 1000).toInt()} km" else "${m.toInt()} m"
}

/** The route section: a north-up polyline with a scale bar, or "No route" when there are no samples. */
@Composable
fun RouteCanvas(route: List<RoutePoint>, modifier: Modifier = Modifier) {
    val line = MaterialTheme.colorScheme.primary
    val bar = MaterialTheme.colorScheme.onSurface
    BoxWithConstraints(modifier.fillMaxWidth().aspectRatio(1.4f), contentAlignment = Alignment.Center) {
        if (route.isEmpty()) {
            Text(Strings.text("NoRoute"), Modifier.testTag("noRoute"), color = MaterialTheme.colorScheme.onSurfaceVariant)
            return@BoxWithConstraints
        }
        val density = LocalDensity.current
        val w = with(density) { maxWidth.toPx() }
        val h = with(density) { maxHeight.toPx() }
        val pad = with(density) { 16.dp.toPx() }
        val p = remember(route, w, h) { RouteProjection.project(route, w, h, pad) } ?: return@BoxWithConstraints
        val len = RouteProjection.niceLength(w / 4 * p.metresPerPx)
        val barPx = (len / p.metresPerPx).toFloat()
        Canvas(Modifier.fillMaxSize().testTag("routeCanvas")) {
            val path = Path()
            p.points.forEachIndexed { i, (x, y) -> if (i == 0) path.moveTo(x, y) else path.lineTo(x, y) }
            drawPath(path, line, style = Stroke(width = 3.dp.toPx()))
            val y = size.height - pad / 2
            drawLine(bar, Offset(pad, y), Offset(pad + barPx, y), strokeWidth = 2.dp.toPx())
        }
        Text(
            RouteProjection.lengthText(len),
            Modifier.align(Alignment.BottomStart).padding(start = 16.dp, bottom = 12.dp).testTag("routeScale"),
            style = MaterialTheme.typography.labelSmall,
        )
    }
}
