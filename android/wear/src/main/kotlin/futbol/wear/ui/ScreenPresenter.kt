package futbol.wear.ui
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.core.UnitSystem
import futbol.core.present.ActionBarModel
import futbol.core.present.BreakModel
import futbol.core.present.DataPageModel
import futbol.core.present.Labels
import futbol.core.present.MenuModel
import futbol.core.present.OverlayEvents
import futbol.core.present.PreMatchModel
import futbol.core.present.ShootoutModel
import futbol.core.present.SidelineModel
import futbol.core.present.SummaryModel
/**
 * Immutable view of the current screen, built on the main thread by MatchService after each
 * update so Compose never reads the Core.
 */
interface ScreenView {
    val state: MatchState.Id
}
/** One overlay event with its sequence number; the UI shows each sequence number once. */
data class SeqEvent(val seq: Long, val event: OverlayEvents.Event)
/**
 * Every Core presenter model the current state needs (phase 5 plan §4); a model a state does
 * not show is null. [events] holds the most recent overlay events (at most [EventLog.KEEP]) so
 * a conflated StateFlow loses none between two compositions.
 */
data class WearView(
    override val state: MatchState.Id,
    val locked: Boolean,
    val scoreOn: Boolean,
    val endHalfDue: Boolean,
    val preMatch: PreMatchModel? = null,
    val dataPage: DataPageModel? = null,
    val sideline: SidelineModel? = null,
    val breakModel: BreakModel? = null,
    val shootout: ShootoutModel? = null,
    val summary: SummaryModel? = null,
    val actionBar: ActionBarModel? = null,
    val matchMenu: MenuModel? = null,
    val halfPrompt: MenuModel? = null,
    val fullTimeMenu: MenuModel? = null,
    val saveMenu: MenuModel? = null,
    /** "End 1st half?" for the End half confirmation (Sideline bottom half, Match Menu). */
    val endHalfConfirmText: String = "",
    /** "End 1st half" for the End half confirm button (watch-ui-redesign "Confirmation (Wear OS)"). */
    val endHalfActionText: String = "",
    val ambient: AmbientModel? = null,
    val events: List<SeqEvent> = emptyList(),
) : ScreenView
/** Overlay events polled from the controller plus UI-pushed ones (GOAL flash), numbered. */
class EventLog {
    private var owner: MatchController? = null
    private var overlays = OverlayEvents()
    private var seq = 0L
    private var seenRecovered = 0
    private val recent = ArrayDeque<SeqEvent>()
    /** [recovered] is the `:wear` "Match recovered" counter (RecoveredEvent); each increase pushes one toast. */
    fun poll(c: MatchController, recovered: Int = 0): List<SeqEvent> {
        if (owner !== c) {
            owner = c
            overlays = OverlayEvents()
            seenRecovered = 0
        }
        if (recovered > seenRecovered) {
            seenRecovered = recovered
            push(matchRecovered())
        }
        overlays.poll(c).forEach { push(it) }
        return recent.toList()
    }
    fun push(e: OverlayEvents.Event) {
        recent.addLast(SeqEvent(++seq, e))
        while (recent.size > KEEP) recent.removeFirst()
    }
    companion object {
        const val KEEP = 8
        /** The process-wide log MatchService's [present] uses (one service per process). */
        val shared = EventLog()
    }
}
/** The "Match recovered" toast (Strings.MatchRecovered). */
fun matchRecovered(): OverlayEvents.Toast = OverlayEvents.Toast("MatchRecovered", OverlayEvents.ToastKind.INFO)
fun present(c: MatchController, settings: SettingsModel, unsynced: Int, units: UnitSystem = UnitSystem.METRIC, recovered: Int = 0): ScreenView =
    present(c, settings, unsynced, EventLog.shared, units, recovered)
fun present(c: MatchController, settings: SettingsModel, unsynced: Int, log: EventLog, units: UnitSystem = UnitSystem.METRIC, recovered: Int = 0): WearView {
    val st = c.getState()
    val events = log.poll(c, recovered)
    val base = WearView(
        state = st,
        locked = c.isLocked(),
        scoreOn = c.scoreEnabled(),
        endHalfDue = c.endHalfDue(),
        actionBar = ActionBarModel.build(c),
        matchMenu = MenuModel.matchMenu(c, settings),
        ambient = AmbientModel.build(c, settings),
        events = events,
    )
    return when (st) {
        MatchState.Id.PRE_MATCH -> base.copy(preMatch = PreMatchModel.build(c, settings, unsynced))
        MatchState.Id.PLAYING -> base.copy(
            dataPage = DataPageModel.build(c, settings, units),
            halfPrompt = MenuModel.halfPrompt(c),
            endHalfConfirmText = MenuModel.endHalfConfirmText(c),
            endHalfActionText = Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), false),
        )
        MatchState.Id.PAUSED -> base.copy(
            sideline = SidelineModel.build(c, settings),
            endHalfConfirmText = MenuModel.endHalfConfirmText(c),
            endHalfActionText = Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), false),
        )
        MatchState.Id.HALFTIME -> base.copy(breakModel = BreakModel.build(c, units))
        MatchState.Id.FULL_TIME -> base.copy(breakModel = BreakModel.build(c, units), fullTimeMenu = MenuModel.fullTimeDecision(c))
        MatchState.Id.SHOOTOUT -> base.copy(shootout = ShootoutModel.build(c))
        MatchState.Id.SUMMARY -> base.copy(summary = SummaryModel.build(c, settings, units))
        MatchState.Id.SAVE_MENU -> base.copy(saveMenu = MenuModel.saveMenu(c))
    }
}
