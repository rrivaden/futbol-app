package futbol.core.present

import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Periods
import futbol.core.Strings

/**
 * Primary_Action label per state (design "Strings", paragraph after list (c)): PreMatch ActStart;
 * Playing Sideline, or the half prompt id (HalfPrompt, FullPrompt, EtHalfPrompt, EndOfEtPrompt)
 * once the half is due; Sideline screen (PAUSED) ActOnPitch; Break the next Period name (Half2nd,
 * EtHalf1st, EtHalf2nd, or "Period n"); FULL TIME Break ActOptions; Shootout EndShootout; Summary
 * ActOptions. SAVE_MENU has no Action_Bar (the menu covers the screen), so [build] returns null.
 * The button acts even while locked (Garmin MatchInputDelegate: the button is deliberate), so
 * [enabled] is true in every state that has a bar.
 */
data class ActionBarModel(val labelId: String, val label: String, val enabled: Boolean = true) {
    companion object {
        fun build(c: MatchController): ActionBarModel? {
            val p = c.getPeriod()
            val n = c.numPeriods()
            val id = when (c.getState()) {
                MatchState.Id.PRE_MATCH -> "ActStart"
                MatchState.Id.PLAYING ->
                    if (c.endHalfDue()) Labels.endTextId(Periods.endKind(p, n), true) else "Sideline"
                MatchState.Id.PAUSED -> "ActOnPitch"
                MatchState.Id.HALFTIME -> Labels.periodNameId(p + 1, n)
                MatchState.Id.FULL_TIME -> "ActOptions"
                MatchState.Id.SHOOTOUT -> "EndShootout"
                MatchState.Id.SUMMARY -> "ActOptions"
                MatchState.Id.SAVE_MENU -> return null
            }
            val label = if (id == "PeriodFormat") Strings.format(id, p + 1) else Strings.text(id)
            return ActionBarModel(id, label)
        }
    }
}
