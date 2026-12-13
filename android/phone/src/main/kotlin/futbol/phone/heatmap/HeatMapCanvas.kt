package futbol.phone.heatmap

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import futbol.core.Theme
import futbol.core.heat.HeatMap
import futbol.core.heat.HeatMapModel

private fun c(r: Theme.Role) = Color(0xFF000000.toInt() or r.rgb)

/** Cell colour for an intensity 1..255: ZONE_2 (low) to ZONE_4 to ZONE_5 (high), more opaque when hotter. */
internal fun heatColor(intensity: Int): Color {
    val t = intensity.coerceIn(0, 255) / 255f
    val base = if (t < 0.5f) lerp(c(Theme.Role.ZONE_2), c(Theme.Role.ZONE_4), t * 2) else lerp(c(Theme.Role.ZONE_4), c(Theme.Role.ZONE_5), t * 2 - 1)
    return base.copy(alpha = 0.35f + 0.6f * t)
}

/**
 * The Heat_Map grid on a plain pitch outline (no tiles, Requirement 15). The canvas has the
 * frame's proportions (u across, v up, row 0 at the bottom); the pitch is a 105 × 68 outline
 * centred on the frame with halfway line, centre circle and penalty areas. Cells with count 0
 * are not drawn.
 */
@Composable
fun HeatMapCanvas(grid: HeatMapModel.Grid, modifier: Modifier = Modifier) {
    val ratio = (grid.width.toFloat() / grid.height.toFloat()).coerceIn(0.5f, 3f)
    val grass = c(Theme.Role.BG)
    val line = c(Theme.Role.DIM)
    Canvas(modifier.fillMaxWidth().aspectRatio(ratio).testTag("heatMapCanvas")) {
        drawRect(grass)
        val cw = size.width / HeatMap.COLS
        val ch = size.height / HeatMap.ROWS
        for (row in 0 until HeatMap.ROWS) {
            for (col in 0 until HeatMap.COLS) {
                if (grid.counts[row][col] == 0) continue
                val top = size.height - (row + 1) * ch
                drawRect(heatColor(grid.intensity[row][col]), Offset(col * cw, top), Size(cw, ch))
            }
        }
        pitch(line, 1.5.dp.toPx())
    }
}

/** Pitch lines in 105 × 68 proportions, fitted with a margin and centred. */
private fun DrawScope.pitch(color: Color, w: Float) {
    val margin = 0.04f * minOf(size.width, size.height)
    val k = minOf((size.width - 2 * margin) / 105f, (size.height - 2 * margin) / 68f)
    val pw = 105f * k
    val ph = 68f * k
    val left = (size.width - pw) / 2
    val top = (size.height - ph) / 2
    val stroke = Stroke(width = w)
    drawRect(color, Offset(left, top), Size(pw, ph), style = stroke)
    drawLine(color, Offset(left + pw / 2, top), Offset(left + pw / 2, top + ph), strokeWidth = w)
    drawCircle(color, 9.15f * k, Offset(left + pw / 2, top + ph / 2), style = stroke)
    val boxW = 16.5f * k
    val boxH = 40.32f * k
    val boxTop = top + (ph - boxH) / 2
    drawRect(color, Offset(left, boxTop), Size(boxW, boxH), style = stroke)
    drawRect(color, Offset(left + pw - boxW, boxTop), Size(boxW, boxH), style = stroke)
}
