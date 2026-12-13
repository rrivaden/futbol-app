package futbol.wear.ui
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import futbol.core.Format
import futbol.core.Theme
import futbol.core.present.DataPageModel
/**
 * The Data Page 0 progress ring, drawn at full-screen level behind the content as on Garmin: a
 * circle concentric with the screen (the shorter side on a non-round screen) near the edge, DIM
 * track plus accent (amber in stoppage) progress from 12 o'clock clockwise.
 */
@Composable
fun ProgressRing(p: DataPageModel.Primary, modifier: Modifier = Modifier) {
    Canvas(modifier.fillMaxSize().testTag("ring")) {
        val w = 6.dp.toPx()
        val d = minOf(size.width, size.height) - 2 * 4.dp.toPx() - w
        val tl = androidx.compose.ui.geometry.Offset((size.width - d) / 2, (size.height - d) / 2)
        val sz = androidx.compose.ui.geometry.Size(d, d)
        drawArc(WearColors.dim, -90f, 360f, false, tl, sz, style = Stroke(w))
        drawArc(if (p.inStoppage) WearColors.stoppage else WearColors.accent, -90f, (360 * p.ringFraction).toFloat(), false, tl, sz, style = Stroke(w))
    }
}
/**
 * What the Data Page 0 layout draws, from the awake model ([of]) or the ambient model
 * ([ambient]); one layout serves both, so the rows stay at the same positions (Requirement 7.6).
 */
data class Page0(
    val scoreShown: Boolean,
    val home: String?,
    val away: String?,
    val clock: String,
    val left: String?,
    val stoppage: String?,
    val inStoppage: Boolean,
    val fraction: Double,
    val distance: String,
    val noGps: Boolean,
    val hr: String,
    val hrZone: Int?,
    val hrZoneColor: Theme.Role,
    /** Ambient: outline pills, no progress, metrics kept as invisible space. */
    val ambient: Boolean = false,
) {
    companion object {
        fun of(p: DataPageModel.Primary) = Page0(
            p.scoreShown, p.homeScoreText, p.awayScoreText, p.clockText, p.countDownText, p.stoppageText,
            p.inStoppage, p.ringFraction, p.distanceText, p.noGps, p.hrText, p.hrZone, p.hrZoneColor,
        )
        fun ambient(m: AmbientModel) = Page0(
            scoreShown = m.homeScoreText != null && m.awayScoreText != null,
            home = m.homeScoreText, away = m.awayScoreText, clock = m.clockText,
            left = null, stoppage = null, inStoppage = false, fraction = 0.0,
            distance = Format.NO_VALUE, noGps = false, hr = Format.NO_VALUE, hrZone = null, hrZoneColor = Theme.Role.MUTED,
            ambient = true,
        )
    }
}
/** Height of a one-line text of [style] at the current density and font scale. */
@Composable
internal fun lineHeight(style: TextStyle) = with(LocalDensity.current) { style.lineHeight.toDp() }
@Composable
private fun ScoreRow(d: Page0, middle: String?) {
    val box = LocalContentBox.current
    val centres = if (middle != null) listOf(box.xInBody(0.3f), box.xInBody(0.5f), box.xInBody(0.7f)) else listOf(box.xInBody(0.3f), box.xInBody(0.7f))
    CentredAt(centres, Modifier.fillMaxWidth().testTag("score")) {
        ScorePill(d.home ?: Format.NO_VALUE, Theme.Role.HOME, WearType.score, outline = d.ambient)
        middle?.let { Line(it, WearType.label, WearColors.stoppage) }
        ScorePill(d.away ?: Format.NO_VALUE, Theme.Role.AWAY, WearType.score, outline = d.ambient)
    }
}
@Composable
private fun Clock(d: Page0, style: TextStyle) {
    Box(Modifier.fillMaxWidth().height(lineHeight(style)), contentAlignment = Alignment.Center) {
        FitText(d.clock, style, WearColors.text, Modifier.fillMaxWidth().testTag("clock"))
    }
}
/** Round: the count-down marker and the Stoppage Time under the clock. Square: the progress row. */
@Composable
private fun ProgressLine(d: Page0, round: Boolean) {
    val hide = Modifier.alpha(if (d.ambient) 0f else 1f)
    if (round) {
        Row(hide.fillMaxWidth().heightIn(min = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
            // An invisible marker keeps the row's text height when both texts are absent.
            Line(d.left ?: "", WearType.label, WearColors.muted)
            d.stoppage?.let { Line(it, WearType.label, WearColors.stoppage) }
        }
    } else {
        ProgressBarRow(d.fraction, d.inStoppage, d.left, d.stoppage, hidden = d.ambient)
    }
}
@Composable
private fun Metrics(d: Page0, distance: Boolean, zoneBar: Boolean) {
    val hide = Modifier.alpha(if (d.ambient) 0f else 1f)
    Row(hide.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.Top) {
        if (distance) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                if (d.noGps) Glyph(WearIcon.GPS_NONE, WearColors.muted, 16.dp, Modifier.testTag("noGps"))
                else Glyph(WearIcon.DISTANCE, WearColors.muted, 16.dp)
                Line(d.distance, WearType.value, WearColors.text)
            }
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                val none = d.hr == Format.NO_VALUE
                val zone = d.hrZone
                Glyph(
                    if (none) WearIcon.HEART_NONE else WearIcon.HEART,
                    when {
                        none -> WearColors.muted
                        zone == null -> WearColors.text
                        zone >= 5 -> WearColors.badText
                        else -> d.hrZoneColor.color
                    },
                    16.dp,
                )
                Line(d.hr, WearType.value, WearColors.text)
            }
            if (zoneBar) {
                val zone = d.hrZone
                Box(Modifier.height(5.dp), contentAlignment = Alignment.BottomCenter) {
                    if (zone != null) ZoneBar(zone, if (zone >= 5) WearColors.badText else d.hrZoneColor.color)
                }
            }
        }
    }
}
/**
 * The Data Page 0 body (watch-ui-redesign "Screens (Wear OS)"): score pills over the goal halves,
 * the Match Clock, the count-down / Stoppage row (round, under the ring) or the progress row
 * (square), distance and HR with the zone bar. Variants: B Hero 42 sp without the zone bar; C
 * without the progress row and the distance, Stoppage Time between the pills, capped Hero.
 */
@Composable
fun DataPage0Body(d: Page0) {
    val round = LocalConfiguration.current.isScreenRound
    val heroB = WearType.hero.resized(42.sp)
    val heroC = capped(WearType.hero)
    FitFirst(
        "data0",
        {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(3.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (d.scoreShown) ScoreRow(d, null)
                Clock(d, WearType.hero)
                ProgressLine(d, round)
                Metrics(d, distance = true, zoneBar = true)
            }
        },
        {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (d.scoreShown) ScoreRow(d, null)
                Clock(d, heroB)
                ProgressLine(d, round)
                Metrics(d, distance = true, zoneBar = false)
            }
        },
        {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (d.scoreShown) ScoreRow(d, if (d.ambient) null else d.stoppage)
                Clock(d, heroC)
                if (!d.scoreShown && !d.ambient) d.stoppage?.let { Line(it, WearType.label, WearColors.stoppage) }
                Metrics(d, distance = false, zoneBar = false)
            }
        },
        modifier = Modifier.fillMaxSize(),
    )
}
/** Data page 0 of PLAYING. */
@Composable
fun DataPagePrimary(p: DataPageModel.Primary) {
    Box(Modifier.fillMaxSize().testTag("page:0")) { DataPage0Body(Page0.of(p)) }
}
@Composable
private fun MetricRow(icon: WearIcon?, tint: androidx.compose.ui.graphics.Color, value: String, unit: String, stacked: Boolean) {
    if (stacked) {
        Column {
            Line(unit, WearType.label, WearColors.muted)
            Line(value, WearType.value, WearColors.text)
        }
    } else {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            IconSlot(18.dp) { icon?.let { Glyph(it, tint, 16.dp) } }
            Line(value, WearType.value, WearColors.text)
            Line(unit, WearType.label, WearColors.muted)
        }
    }
}
/**
 * Data page 1: Playing Time, speed, max speed and calories, each with an icon and its label or
 * unit (no time of day, Q4). The rows are a left-aligned block centred in the body, so the first
 * and last rows stay inside the circle. Variant B puts each label above its value, no icons.
 */
@Composable
fun DataPageSecondary(s: DataPageModel.Secondary) {
    val speedIcon = if (s.noGps) WearIcon.GPS_NONE else WearIcon.SPEED
    val maxIcon = if (s.noGps) WearIcon.GPS_NONE else WearIcon.MAX_SPEED
    val speedTint = WearColors.muted
    Box(Modifier.fillMaxSize().testTag("page:1")) {
        FitFirst(
            "data1",
            {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    MetricRow(WearIcon.PLAY, WearColors.accent, s.playingTimeText, s.playingTimeLabel, false)
                    Box(if (s.noGps) Modifier.testTag("noGps") else Modifier) { MetricRow(speedIcon, speedTint, s.speedText, s.speedUnit, false) }
                    MetricRow(maxIcon, speedTint, s.maxSpeedText, s.maxSpeedUnit, false)
                    MetricRow(WearIcon.CALORIES, WearColors.stoppage, s.caloriesText, s.caloriesUnit, false)
                }
            },
            {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    MetricRow(null, WearColors.text, s.playingTimeText, s.playingTimeLabel, true)
                    MetricRow(null, WearColors.text, s.speedText, s.speedUnit, true)
                    MetricRow(null, WearColors.text, s.maxSpeedText, s.maxSpeedUnit, true)
                    MetricRow(null, WearColors.text, s.caloriesText, s.caloriesUnit, true)
                }
            },
            modifier = Modifier.fillMaxSize(),
        )
    }
}
/** The two data pages of PLAYING; [page] is 0 or 1. */
@Composable
fun DataPageScreen(m: DataPageModel, page: Int) {
    if (page == 0) DataPagePrimary(m.primary) else DataPageSecondary(m.secondary)
}
