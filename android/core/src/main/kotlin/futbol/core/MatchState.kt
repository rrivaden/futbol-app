package futbol.core

/**
 * Core match state ids and transition guards (port of `garmin/source/core/MatchState.mc`).
 * Enums keep the Garmin declaration order so ordinal-based test ports stay valid; values added
 * by the new platforms (`EndReason.LOST`, any new `Intent`) are appended after the existing ones.
 * Overlays (Match Menu, confirmations, Settings, pickers) are not states: DISCARD means
 * "Discard confirmed" on SAVE_MENU.
 */
object MatchState {
    // FULL_TIME and SHOOTOUT are appended so the existing values do not shift.
    enum class Id { PRE_MATCH, PLAYING, PAUSED, HALFTIME, SUMMARY, SAVE_MENU, FULL_TIME, SHOOTOUT }

    // ENDED_AT_HALFTIME: Resume returns to Halftime. ENDED_AT_SHOOTOUT: Resume returns to the Shootout.
    // LOST (new platforms only): the platform ended the workout; Save and Discard only, no Resume.
    enum class EndReason { STOPPED, FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT, LOST }

    enum class Intent {
        BUTTON, RESUME_TAP, STOP_TAP, END_HALF, SUMMARY_DONE, SAVE, DISCARD, RESUME, GOAL, UNDO, END_MATCH,
        EXTRA_TIME, PENALTIES, KICK, UNDO_KICK, END_SHOOTOUT,
    }

    /**
     * True when intent [i] has a transition (or, for GOAL/UNDO, an in-state action) from state
     * [s] in the state diagram:
     *   BUTTON       PreMatch, Playing, Paused, Halftime, Summary (not SaveMenu, FullTime, Shootout)
     *   RESUME_TAP, STOP_TAP  Paused
     *   END_HALF, GOAL, UNDO  Playing|Paused
     *   SUMMARY_DONE Summary
     *   END_MATCH    Halftime, FullTime
     *   EXTRA_TIME, PENALTIES  FullTime
     *   KICK, UNDO_KICK, END_SHOOTOUT  Shootout
     *   SAVE, DISCARD, RESUME  SaveMenu (RESUME not while [endReason] is LOST)
     */
    fun allows(s: Id, i: Intent, endReason: EndReason? = null): Boolean = when (i) {
        Intent.BUTTON -> s == Id.PRE_MATCH || s == Id.PLAYING || s == Id.PAUSED || s == Id.HALFTIME || s == Id.SUMMARY
        Intent.RESUME_TAP, Intent.STOP_TAP -> s == Id.PAUSED
        Intent.END_HALF, Intent.GOAL, Intent.UNDO -> s == Id.PLAYING || s == Id.PAUSED
        Intent.SUMMARY_DONE -> s == Id.SUMMARY
        Intent.END_MATCH -> s == Id.HALFTIME || s == Id.FULL_TIME
        Intent.EXTRA_TIME, Intent.PENALTIES -> s == Id.FULL_TIME
        Intent.KICK, Intent.UNDO_KICK, Intent.END_SHOOTOUT -> s == Id.SHOOTOUT
        Intent.SAVE, Intent.DISCARD -> s == Id.SAVE_MENU
        Intent.RESUME -> s == Id.SAVE_MENU && endReason != EndReason.LOST
    }

    /** True when [period] is the last regulation half for [numPeriods] (Periods.isLastRegulation). */
    fun isLastPeriod(period: Int, numPeriods: Int): Boolean = Periods.isLastRegulation(period, numPeriods)
}
