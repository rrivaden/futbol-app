package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.OverlayEvents
/** How long each one-shot overlay stays (Garmin Toast timings: banners longer than toasts). */
fun overlayDurationMs(e: OverlayEvents.Event): Long = when (e) {
    is OverlayEvents.EndOfHalfBanner, is OverlayEvents.DecidedBanner -> 4_000L
    is OverlayEvents.GoalFlash -> 1_500L
    is OverlayEvents.RecorderLostToast -> 4_000L
    is OverlayEvents.Toast -> 2_500L
}
/**
 * One-shot overlay: end-of-half banner (amber), decided banner, GOAL flash (ring in the scorer's
 * colour), recorder-lost and result toasts. It never changes Match state; back or its timer
 * closes it.
 */
@Composable
fun OverlayView(e: OverlayEvents.Event) {
    val text = OverlayEvents.text(e)
    val sub = OverlayEvents.subText(e)
    when (e) {
        is OverlayEvents.EndOfHalfBanner, is OverlayEvents.DecidedBanner ->
            Box(Modifier.fillMaxSize().background(WearColors.bg.copy(alpha = 0.9f)).testTag("overlay"), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(text, color = if (e is OverlayEvents.EndOfHalfBanner) WearColors.stoppage else WearColors.accent, fontSize = 22.sp, textAlign = TextAlign.Center)
                    sub?.let { Text(it, color = WearColors.muted, fontSize = 16.sp) }
                }
            }
        is OverlayEvents.GoalFlash ->
            Box(
                Modifier.fillMaxSize().background(WearColors.bg).border(6.dp, if (e.home) WearColors.home else WearColors.away, CircleShape).testTag("overlay"),
                contentAlignment = Alignment.Center,
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(text, color = if (e.home) WearColors.home else WearColors.away, fontSize = 28.sp)
                    sub?.let { Text(it, color = WearColors.text, fontSize = 22.sp) }
                }
            }
        is OverlayEvents.RecorderLostToast, is OverlayEvents.Toast -> {
            val kind = (e as? OverlayEvents.Toast)?.kind ?: OverlayEvents.ToastKind.ERROR
            val bg = when (kind) {
                OverlayEvents.ToastKind.OK -> WearColors.accent
                OverlayEvents.ToastKind.ERROR -> WearColors.bad
                OverlayEvents.ToastKind.INFO -> WearColors.dim
            }
            Box(Modifier.fillMaxSize().testTag("overlay"), contentAlignment = Alignment.Center) {
                Text(
                    text,
                    color = Color.White,
                    fontSize = 15.sp,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(0.8f).background(bg, RoundedCornerShape(12.dp)).padding(8.dp),
                )
            }
        }
    }
}
/** Confirmation dialog ("End 1st half?", "End match?", "Discard match?"): text, check (yes) / cross (no), as the Garmin Confirmation. */
@Composable
fun ConfirmDialog(text: String, onYes: () -> Unit, onNo: () -> Unit) {
    Column(
        Modifier.fillMaxSize().background(WearColors.bg).testTag("confirm"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(text, color = WearColors.text, fontSize = 18.sp, textAlign = TextAlign.Center)
        MenuRow("\u2713", null, true, null, onYes, "confirmYes")
        MenuRow("\u2717", null, true, null, onNo, "confirmNo")
    }
}
