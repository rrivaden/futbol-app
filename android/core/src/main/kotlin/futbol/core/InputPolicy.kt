package futbol.core

/**
 * Pure input rules shared by every in-match screen (port of `garmin/source/core/InputPolicy.mc`;
 * design "Input mapping"). The UI translates platform events into these plain values and maps
 * the result to controller calls.
 *
 * - Swipe directions are plain Ints ([SWIPE_UP]..[SWIPE_LEFT]). Swipe up = next page, swipe
 *   down = previous page, cyclic. Left/right swipes never change the page.
 * - Taps return NONE while locked, in every state.
 * - Paused Screen quadrants (integer w/2, h/2): y >= h/2 (whole bottom half) -> END_HALF (the UI
 *   confirms first); top-left -> RESUME; top-right -> STOP.
 * - Goals only on the primary Data Page (page 0) in PLAYING with score on: x < w/2 -> GOAL_HOME,
 *   x >= w/2 -> GOAL_AWAY.
 * - DISMISS_REMINDER only in PRE_MATCH; any tap there returns it (the new platforms have no
 *   recording reminder, so their UI ignores it; kept for Garmin parity of the tap tables).
 * - Halftime, Full Time, Summary and SaveMenu taps are NONE.
 * - Shootout quadrants (integer w/2, h/2): x < w/2 -> home, else away; y < h/2 -> scored, else
 *   missed. The lock check stays first.
 */
object InputPolicy {
    // END_HALF and the KICK_* values are appended last, as on Garmin.
    enum class Action {
        NONE, RESUME, STOP, GOAL_HOME, GOAL_AWAY, DISMISS_REMINDER, END_HALF,
        KICK_HOME_SCORED, KICK_HOME_MISSED, KICK_AWAY_SCORED, KICK_AWAY_MISSED,
    }

    const val SWIPE_UP = 0
    const val SWIPE_RIGHT = 1
    const val SWIPE_DOWN = 2
    const val SWIPE_LEFT = 3

    const val PRIMARY_PAGE = 0

    /** Maps a tap at (x, y) on a w x h screen to an action. */
    fun onTap(
        state: MatchState.Id,
        locked: Boolean,
        page: Int,
        x: Int,
        y: Int,
        w: Int,
        h: Int,
        scoreOn: Boolean,
    ): Action {
        if (locked) return Action.NONE
        return when (state) {
            MatchState.Id.SHOOTOUT -> {
                val home = x < w / 2
                val scored = y < h / 2
                if (home) {
                    if (scored) Action.KICK_HOME_SCORED else Action.KICK_HOME_MISSED
                } else {
                    if (scored) Action.KICK_AWAY_SCORED else Action.KICK_AWAY_MISSED
                }
            }
            MatchState.Id.PAUSED ->
                when {
                    y >= h / 2 -> Action.END_HALF
                    x < w / 2 -> Action.RESUME
                    else -> Action.STOP
                }
            MatchState.Id.PLAYING ->
                if (scoreOn && page == PRIMARY_PAGE) {
                    if (x < w / 2) Action.GOAL_HOME else Action.GOAL_AWAY
                } else {
                    Action.NONE
                }
            MatchState.Id.PRE_MATCH -> Action.DISMISS_REMINDER
            else -> Action.NONE
        }
    }

    /**
     * Returns the page index after a swipe. Unchanged while locked, for left/right swipes, or
     * when pageCount < 2.
     */
    fun onSwipe(locked: Boolean, dir: Int, page: Int, pageCount: Int): Int {
        if (locked || pageCount < 2) return page
        return when (dir) {
            SWIPE_UP -> (page + 1) % pageCount
            SWIPE_DOWN -> (page - 1 + pageCount) % pageCount
            else -> page
        }
    }

    /**
     * True when back must be swallowed with no action: always while locked, and in PLAYING,
     * PAUSED, HALFTIME, FULL_TIME and SHOOTOUT. False when the screen's own back behaviour
     * applies (PRE_MATCH exits, SUMMARY calls onSummaryDone, SAVE_MENU handles it itself).
     */
    fun onBack(locked: Boolean, state: MatchState.Id): Boolean {
        if (locked) return true
        return state == MatchState.Id.PLAYING || state == MatchState.Id.PAUSED ||
            state == MatchState.Id.HALFTIME || state == MatchState.Id.FULL_TIME ||
            state == MatchState.Id.SHOOTOUT
    }

    /**
     * True when an input with no mapping must be swallowed so the system default never applies
     * during a Match: every state except PRE_MATCH.
     */
    fun consumesUnmapped(state: MatchState.Id): Boolean = state != MatchState.Id.PRE_MATCH
}
