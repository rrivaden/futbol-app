package futbol.wear.ui
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntSize
import androidx.wear.compose.material3.Text
import futbol.core.InputPolicy
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Strings
import futbol.core.present.MenuModel
import futbol.core.present.OverlayEvents
import futbol.wear.PreMatchStarter
import futbol.wear.ScreenState
import futbol.wear.StartBlock
import futbol.wear.platform.Haptics
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
/**
 * What the UI may call; MatchService implements it (MainActivity passes the bound service).
 * [intent] runs a Core intent on the main thread.
 */
interface WearActions {
    fun intent(block: (futbol.core.MatchController) -> Unit)
    /** The Start gate the PreMatch UI awaits before [startMatch]. */
    val gate: futbol.wear.StartGate
    /** MatchService.startMatch: foreground + onButton; false leaves PreMatch ("Can't start"). */
    fun startMatch(): Boolean
    fun requestPermissions()
    fun finish()
}
/** Local overlays opened by the UI over the state screen; back closes only the overlay. */
sealed interface LocalOverlay {
    data object MatchMenu : LocalOverlay
    data object HalfPrompt : LocalOverlay
    data object FullTimeMenu : LocalOverlay
    data object Settings : LocalOverlay
    enum class Ask { END_HALF, END_MATCH, END_SHOOTOUT, DISCARD }
    data class Confirm(val ask: Ask) : LocalOverlay
}
/** Toast text id of a Start gate block (by name, so new StartBlock values need no UI change). */
fun startBlockTextId(blockName: String): String = when (blockName) {
    "PERMISSIONS" -> "PermissionsNeeded"
    "HEALTH_ACCESS" -> "HealthAccessNeeded"
    "OTHER_WORKOUT" -> "AnotherWorkout"
    else -> "CantStart"
}
/**
 * State router (phase 5 plan §4): PRE_MATCH → PreMatchScreen; PLAYING → two data pages; PAUSED →
 * SidelineScreen; HALFTIME/FULL_TIME → BreakScreen (Full-Time Decision from the Action_Bar);
 * SHOOTOUT → ShootoutScreen; SUMMARY → paged SummaryScreen; SAVE_MENU → Save menu. The Match
 * Menu, half prompt, confirmations and Settings are local overlays; OverlayEvents arrive as
 * numbered one-shot banners, toasts and the GOAL flash. [state] is null until MainActivity has
 * bound MatchService.
 */
@Composable
fun WearRoot(state: ScreenState?, ambient: Boolean, actions: WearActions) {
    val view = state?.view as? WearView
    FutbolWearTheme {
        if (ambient) {
            AmbientScreen(view?.ambient, view?.actionBar?.label)
            return@FutbolWearTheme
        }
        Box(Modifier.fillMaxSize().background(WearColors.bg)) {
            if (view == null || state.recovering) {
                Text("\u2026", color = WearColors.muted, modifier = Modifier.align(Alignment.Center).testTag("loading"))
            } else {
                MatchUi(view, actions)
            }
        }
    }
}
/** The header title and its colour for the state screen (watch-ui-redesign "Screens (Wear OS)"); null title: time only. */
fun headerTitle(v: WearView, page: Int): Pair<String?, Color> = when (v.state) {
    MatchState.Id.PRE_MATCH -> v.preMatch?.title to WearColors.text
    MatchState.Id.PLAYING -> v.dataPage?.primary?.periodLabel to WearColors.text
    MatchState.Id.PAUSED -> v.sideline?.title to WearColors.text
    MatchState.Id.HALFTIME, MatchState.Id.FULL_TIME -> v.breakModel?.let { it.title to breakTitleColor(it) } ?: (null to WearColors.text)
    MatchState.Id.SHOOTOUT -> v.shootout?.title to WearColors.text
    MatchState.Id.SUMMARY -> v.summary?.let { summaryTitle(it, page) } to WearColors.text
    MatchState.Id.SAVE_MENU -> null to WearColors.text
}
@Composable
private fun MatchUi(view: WearView, actions: WearActions) {
    val st = view.state
    val current by rememberUpdatedState(view)
    var overlay by remember { mutableStateOf<LocalOverlay?>(null) }
    var page by remember(st) { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val haptics = remember(context) { runCatching { Haptics.of(context) }.getOrNull() }
    // One-shot overlays: Core events by sequence number (old ones skipped on first composition), plus UI toasts.
    val shown = remember { mutableStateListOf<OverlayEvents.Event>() }
    var lastSeq by remember { mutableLongStateOf(view.events.maxOfOrNull { it.seq } ?: 0L) }
    LaunchedEffect(view.events) {
        view.events.filter { it.seq > lastSeq }.forEach { shown += it.event }
        lastSeq = maxOf(lastSeq, view.events.maxOfOrNull { it.seq } ?: 0L)
    }
    // Overlays opened for a state close when the state moves on (e.g. Save menu after Summary).
    LaunchedEffect(st) {
        val o = overlay
        if (o is LocalOverlay.HalfPrompt && st != MatchState.Id.PLAYING) overlay = null
        if (o is LocalOverlay.FullTimeMenu && st != MatchState.Id.FULL_TIME) overlay = null
        if (o is LocalOverlay.MatchMenu && view.matchMenu == null) overlay = null
    }
    fun toast(e: OverlayEvents.Event) { shown += e }
    fun act(block: (MatchController) -> Unit) = actions.intent(block)
    val starter = remember(actions, scope) {
        PreMatchStarter(
            scope = scope,
            gate = { try { actions.gate.check() } catch (e: Exception) { StartBlock.PERMISSIONS } },
            isPreMatch = { current.state == MatchState.Id.PRE_MATCH && overlay == null },
            start = { actions.startMatch().also { if (!it) toast(OverlayEvents.cantStart()) } },
            onBlock = { toast(OverlayEvents.Toast(startBlockTextId(it.name), OverlayEvents.ToastKind.ERROR)) },
        )
    }
    fun primary() {
        val v = current
        if (overlay != null) return
        when (v.state) {
            MatchState.Id.PRE_MATCH -> {
                starter.press()
            }
            MatchState.Id.PLAYING ->
                if (v.endHalfDue && v.halfPrompt != null) overlay = LocalOverlay.HalfPrompt else act { it.onButton() }
            MatchState.Id.PAUSED, MatchState.Id.HALFTIME, MatchState.Id.SUMMARY -> act { it.onButton() }
            MatchState.Id.FULL_TIME -> if (v.fullTimeMenu != null) overlay = LocalOverlay.FullTimeMenu
            MatchState.Id.SHOOTOUT -> overlay = LocalOverlay.Confirm(LocalOverlay.Ask.END_SHOOTOUT)
            MatchState.Id.SAVE_MENU -> Unit
        }
    }
    fun hold() {
        val v = current
        if (overlay != null) return
        when {
            v.locked -> {
                act { it.setLocked(false) }
                runCatching { haptics?.unlock() } // separate 100 ms pulse (phase 5 plan §3)
            }
            v.state == MatchState.Id.PRE_MATCH -> overlay = LocalOverlay.Settings
            v.matchMenu != null -> overlay = LocalOverlay.MatchMenu
        }
    }
    fun tap(pos: Offset, size: IntSize) {
        val v = current
        if (overlay != null) return
        val x = pos.x.toInt().coerceIn(0, (size.width - 1).coerceAtLeast(0))
        val y = pos.y.toInt().coerceIn(0, (size.height - 1).coerceAtLeast(0))
        val action = InputPolicy.onTap(v.state, v.locked, page, x, y, size.width, size.height, v.scoreOn)
        when (action) {
            InputPolicy.Action.NONE, InputPolicy.Action.DISMISS_REMINDER -> Unit
            InputPolicy.Action.RESUME -> act { it.onResumeTapped() }
            InputPolicy.Action.STOP -> act { it.onStopTapped() }
            InputPolicy.Action.END_HALF -> overlay = LocalOverlay.Confirm(LocalOverlay.Ask.END_HALF)
            InputPolicy.Action.GOAL_HOME, InputPolicy.Action.GOAL_AWAY -> {
                val home = action == InputPolicy.Action.GOAL_HOME
                var flash: OverlayEvents.GoalFlash? = null
                act { it.onGoal(home); flash = OverlayEvents.goalFlash(it, home) }
                flash?.let { toast(it) }
            }
            InputPolicy.Action.KICK_HOME_SCORED -> act { it.onKick(true, true) }
            InputPolicy.Action.KICK_HOME_MISSED -> act { it.onKick(true, false) }
            InputPolicy.Action.KICK_AWAY_SCORED -> act { it.onKick(false, true) }
            InputPolicy.Action.KICK_AWAY_MISSED -> act { it.onKick(false, false) }
        }
    }
    fun pageCount(v: WearView): Int = when (v.state) {
        MatchState.Id.PLAYING -> 2
        MatchState.Id.SUMMARY -> v.summary?.pages?.size ?: 1
        else -> 1
    }
    fun swipe(dir: Int) {
        if (overlay != null) return
        val v = current
        page = InputPolicy.onSwipe(v.locked, dir, page, pageCount(v))
    }
    fun onMenuItem(item: MenuModel.Item) {
        val close = { overlay = null }
        when (item.id) {
            MenuModel.Id.END_HALF -> overlay = LocalOverlay.Confirm(LocalOverlay.Ask.END_HALF)
            MenuModel.Id.END_MATCH ->
                if (current.state == MatchState.Id.FULL_TIME) { close(); act { it.onFullTimeEndMatch() } }
                else overlay = LocalOverlay.Confirm(LocalOverlay.Ask.END_MATCH)
            MenuModel.Id.UNDO_KICK -> { close(); var ok = true; act { ok = it.onUndoKick() }; if (!ok) toast(OverlayEvents.noKicks()) }
            MenuModel.Id.END_SHOOTOUT -> overlay = LocalOverlay.Confirm(LocalOverlay.Ask.END_SHOOTOUT)
            MenuModel.Id.SETTINGS -> overlay = LocalOverlay.Settings
            MenuModel.Id.LOCK -> { close(); act { it.setLocked(true) } }
            MenuModel.Id.UNDO_GOAL -> { close(); var ok = true; act { ok = it.onUndoGoal() }; if (!ok) toast(OverlayEvents.noGoals()) }
            MenuModel.Id.PAUSE -> { close(); act { it.onButton() } }
            MenuModel.Id.EXTRA_TIME -> { close(); act { it.onExtraTimeChosen() } }
            MenuModel.Id.PENALTIES -> { close(); act { it.onPenaltiesChosen() } }
            MenuModel.Id.SAVE -> { var ok = false; act { ok = it.onSaveChosen() }; toast(OverlayEvents.saveResult(ok)) }
            MenuModel.Id.DISCARD -> overlay = LocalOverlay.Confirm(LocalOverlay.Ask.DISCARD)
            MenuModel.Id.RESUME -> act { it.onResumeChosen() }
            else -> Unit // Settings items are handled by SettingsScreen (task 5.6)
        }
    }
    fun onConfirm(ask: LocalOverlay.Ask) {
        overlay = null
        when (ask) {
            LocalOverlay.Ask.END_HALF -> act { it.onEndHalfConfirmed() }
            LocalOverlay.Ask.END_MATCH -> act { it.onEndMatchConfirmed() }
            LocalOverlay.Ask.END_SHOOTOUT -> act { it.onEndShootoutConfirmed() }
            LocalOverlay.Ask.DISCARD -> { var ok = true; act { ok = it.onDiscardConfirmed() }; if (!ok) toast(OverlayEvents.discardFailed()) }
        }
    }
    val primaryRef by rememberUpdatedState({ primary() })
    DisposableEffect(Unit) {
        val p: () -> Unit = { primaryRef() }
        KeyBridge.primary = p
        onDispose { if (KeyBridge.primary === p) KeyBridge.primary = null }
    }
    // Back: the root handler first, overlays after it so they take precedence (last enabled wins).
    BackHandler(enabled = true) {
        val v = current
        when {
            InputPolicy.onBack(v.locked, v.state) -> Unit // swallowed during a Match
            v.state == MatchState.Id.PRE_MATCH -> actions.finish()
            v.state == MatchState.Id.SUMMARY -> act { it.onSummaryDone() }
            else -> Unit // SAVE_MENU: the menu stays; back never exits during a Match
        }
    }
    BackHandler(enabled = overlay != null) { overlay = null }
    BackHandler(enabled = shown.isNotEmpty()) { if (shown.isNotEmpty()) shown.removeAt(0) }
    val round = LocalConfiguration.current.isScreenRound
    Box(Modifier.fillMaxSize()) {
        // The bezel ring on round screens only; square screens show the progress row instead.
        if (round && st == MatchState.Id.PLAYING && page == 0) view.dataPage?.let { ProgressRing(it.primary) }
        val inset = if (round && st == MatchState.Id.PLAYING && page == 0) WearMetrics.ringInset else 0.dp
        Column(Modifier.fillMaxSize()) {
            Box(
                Modifier.fillMaxWidth().weight(1f).testTag("content").matchInput(::tap, ::hold, ::swipe),
            ) {
                if (st == MatchState.Id.SAVE_MENU) {
                    view.saveMenu?.let { MenuScreen(it, ::onMenuItem) }
                } else {
                    WearMatchScaffold(pageCount(view), page, headerExtra = inset) {
                        when (st) {
                            MatchState.Id.PRE_MATCH -> view.preMatch?.let { PreMatchScreen(it) }
                            MatchState.Id.PLAYING -> view.dataPage?.let { DataPageScreen(it, page) }
                            MatchState.Id.PAUSED -> view.sideline?.let { SidelineScreen(it) }
                            MatchState.Id.HALFTIME, MatchState.Id.FULL_TIME -> view.breakModel?.let { BreakScreen(it) }
                            MatchState.Id.SHOOTOUT -> view.shootout?.let { ShootoutScreen(it) }
                            MatchState.Id.SUMMARY -> view.summary?.let { SummaryScreen(it, page) }
                            MatchState.Id.SAVE_MENU -> Unit
                        }
                    }
                }
            }
            view.actionBar?.let { ActionBar(it, ::primary, locked = view.locked) }
        }
        if (st != MatchState.Id.SAVE_MENU) {
            val (title, colour) = headerTitle(view, page)
            HeaderTime(title, colour, ringInset = inset)
        }
        when (val o = overlay) {
            null -> Unit
            LocalOverlay.MatchMenu -> view.matchMenu?.let { MenuScreen(it, ::onMenuItem) }
            LocalOverlay.HalfPrompt -> view.halfPrompt?.let { MenuScreen(it, ::onMenuItem) }
            LocalOverlay.FullTimeMenu -> view.fullTimeMenu?.let { MenuScreen(it, ::onMenuItem) }
            LocalOverlay.Settings -> SettingsScreen(actions) { overlay = null }
            is LocalOverlay.Confirm -> ConfirmDialog(
                confirmText(o.ask, view),
                confirmLabel(o.ask, view),
                destructive = o.ask != LocalOverlay.Ask.END_HALF,
                onYes = { onConfirm(o.ask) },
                onNo = { overlay = null },
            )
        }
        shown.firstOrNull()?.let { e ->
            OverlayView(e)
            LaunchedEffect(e, shown.size) {
                delay(overlayDurationMs(e))
                if (shown.firstOrNull() === e) shown.removeAt(0)
            }
        }
    }
}
private fun confirmText(ask: LocalOverlay.Ask, v: WearView): String = when (ask) {
    LocalOverlay.Ask.END_HALF -> v.endHalfConfirmText
    LocalOverlay.Ask.END_MATCH -> MenuModel.endMatchConfirmText()
    LocalOverlay.Ask.END_SHOOTOUT -> MenuModel.endShootoutConfirmText()
    LocalOverlay.Ask.DISCARD -> MenuModel.discardConfirmText()
}
/** The confirm button label: the action from the Strings_Table (Requirement 2.7). */
fun confirmLabel(ask: LocalOverlay.Ask, v: WearView): String = when (ask) {
    LocalOverlay.Ask.END_HALF -> v.endHalfActionText
    LocalOverlay.Ask.END_MATCH -> Strings.text("EndMatch")
    LocalOverlay.Ask.END_SHOOTOUT -> Strings.text("EndShootout")
    LocalOverlay.Ask.DISCARD -> Strings.text("Discard")
}
