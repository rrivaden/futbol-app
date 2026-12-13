package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonDefaults
import futbol.core.Periods
import futbol.core.Theme
import futbol.core.present.OverlayEvents
/** How long each one-shot overlay stays (Garmin Toast timings: banners longer than toasts). */
fun overlayDurationMs(e: OverlayEvents.Event): Long = when (e) {
    is OverlayEvents.EndOfHalfBanner, is OverlayEvents.DecidedBanner -> 4_000L
    is OverlayEvents.GoalFlash -> 1_500L
    is OverlayEvents.RecorderLostToast -> 4_000L
    is OverlayEvents.Toast -> 2_500L
}
/** A full-screen event overlay: opaque black, an icon, the text and the sub-text in Hero, and on round screens a ring in [colour]. */
@Composable
private fun EventOverlay(icon: WearIcon, colour: Color, text: String, sub: String?) {
    val round = LocalConfiguration.current.isScreenRound
    Box(
        Modifier.fillMaxSize().background(WearColors.bg).then(if (round) Modifier.border(6.dp, colour, CircleShape) else Modifier).testTag("overlay"),
        contentAlignment = Alignment.Center,
    ) {
        Column(Modifier.padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Glyph(icon, colour, 40.dp)
            Line(text, WearType.overlayTitle, colour, lines = 2, align = TextAlign.Center)
            sub?.let { FitText(it, WearType.hero, colour, Modifier.fillMaxWidth()) }
        }
    }
}
/**
 * One-shot overlay. Event overlays (end-of-half banners, decided banner, GOAL flash) cover the
 * whole screen; toasts are an opaque capsule at the centre. It never changes Match state; back or
 * its timer closes it. No click handler: taps fall through to the content box, as before.
 */
@Composable
fun OverlayView(e: OverlayEvents.Event) {
    val text = OverlayEvents.text(e)
    val sub = OverlayEvents.subText(e)
    when (e) {
        is OverlayEvents.EndOfHalfBanner -> {
            val half = e.endKind == Periods.EndKind.END_HALF_TIME || e.endKind == Periods.EndKind.END_ET_HALF_TIME
            EventOverlay(WearIcon.WHISTLE, if (half) WearColors.stoppage else WearColors.text, text, sub)
        }
        is OverlayEvents.DecidedBanner -> EventOverlay(WearIcon.TROPHY, if (e.homeWins) WearColors.home else WearColors.away, text, sub)
        is OverlayEvents.GoalFlash -> EventOverlay(WearIcon.BALL, if (e.home) WearColors.home else WearColors.away, text, sub)
        is OverlayEvents.RecorderLostToast, is OverlayEvents.Toast -> {
            val kind = (e as? OverlayEvents.Toast)?.kind ?: OverlayEvents.ToastKind.ERROR
            val role = if (kind == OverlayEvents.ToastKind.ERROR) Theme.Role.BAD else Theme.Role.ACCENT
            val ink = WearColors.textOn(role)
            Box(Modifier.fillMaxSize().testTag("overlay"), contentAlignment = Alignment.Center) {
                Row(
                    Modifier.fillMaxWidth(0.8f).heightIn(min = 48.dp).background(role.color, RoundedCornerShape(24.dp)).padding(horizontal = 12.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
                ) {
                    if (kind == OverlayEvents.ToastKind.OK) Glyph(WearIcon.CHECK, ink, 18.dp)
                    Line(text, WearType.bodyBold, ink, lines = 2, align = TextAlign.Center)
                }
            }
        }
    }
}
/**
 * Confirmation ("End 1st half?", "End match?", "Discard match?"): the question, then a round
 * dismiss button (tag `confirmNo`) and a pill labelled with the action (tag `confirmYes`), filled
 * BAD with TEXT when [destructive], else ACCENT with BG. Full screen and opaque.
 */
@Composable
fun ConfirmDialog(text: String, confirmLabel: String, destructive: Boolean, onYes: () -> Unit, onNo: () -> Unit) {
    Column(
        Modifier.fillMaxSize().background(WearColors.bg).padding(horizontal = if (LocalConfiguration.current.isScreenRound) 16.dp else 8.dp).testTag("confirm"),
        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Line(text, WearType.bodyBold, WearColors.text, lines = 2, align = TextAlign.Center)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Button(
                onClick = onNo,
                modifier = Modifier.size(52.dp).testTag("confirmNo"),
                colors = ButtonDefaults.filledTonalButtonColors(),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(0.dp),
            ) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Glyph(WearIcon.CLOSE, WearColors.text, 24.dp) }
            }
            val fill = if (destructive) Theme.Role.BAD else Theme.Role.ACCENT
            val ink = WearColors.textOn(fill)
            Button(
                onClick = onYes,
                modifier = Modifier.weight(1f, fill = false).heightIn(min = 52.dp).testTag("confirmYes"),
                colors = ButtonDefaults.buttonColors(containerColor = fill.color, contentColor = ink, iconColor = ink),
                icon = { Glyph(WearIcon.CHECK, ink, 20.dp) },
                // Two lines at most, so a long action ("End shootout") wraps instead of being cut.
                label = { if (confirmLabel.isNotEmpty()) Line(confirmLabel, WearType.bodyBold, ink, lines = 2) },
            )
        }
    }
}
