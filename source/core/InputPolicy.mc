import Toybox.Lang;
// Pure input rules shared by every in-match delegate (design: "Input mapping",
// "Views and delegates", "Lock"). The UI delegate (MatchInputDelegate, task
// 11.1) translates platform events into these plain values and maps the result
// to controller calls. No WatchUi or device-only modules here, so the lock
// rules (Property 22) are testable in core.
//
// Decisions:
// - Swipe directions are plain Numbers (SWIPE_UP..SWIPE_LEFT below). They use
//   the same numeric order as WatchUi.SWIPE_*, but the delegate maps them
//   explicitly rather than relying on that.
// - Swipe up = next page, swipe down = previous page, cyclic (Req 3.4).
//   Left/right swipes never change the page (right is "back", see onBack).
// - Taps return NONE while locked, in every state (Req 2.9, 7.4, 12.2, 12.3).
// - Paused Screen quadrants (integer w/2, h/2; bugfix Req 2.7):
//   y >= h/2 (whole bottom half, any x) -> END_HALF (the UI confirms first);
//   y < h/2 and x < w/2 (top-left) -> RESUME; y < h/2 and x >= w/2
//   (top-right) -> STOP.
// - Goals only on the primary Data Page (page 0) in PLAYING with score on:
//   x < w/2 -> GOAL_HOME (left), x >= w/2 -> GOAL_AWAY (right) (Req 12.2,
//   12.3, 12.7). Page 1 and other states never produce goals.
// - DISMISS_REMINDER only in PRE_MATCH; any tap there returns it and the
//   delegate ignores it if the reminder is not shown (the policy has no layout
//   for the reminder text).
// - Halftime, Full Time, Summary and SaveMenu taps are NONE (Summary: "Taps
//   ignored"; spec extra-time-and-penalties Req 11.6).
// - Shootout Screen quadrants (integer w/2, h/2; spec extra-time-and-penalties
//   Req 5.2, 5.10): x < w/2 -> home, x >= w/2 -> away; y < h/2 -> scored,
//   y >= h/2 -> missed. The lock check stays first, so locked gives NONE.
module InputPolicy {
    // END_HALF and the KICK_* values are appended last so the existing numeric
    // values do not shift.
    enum Action { NONE, RESUME, STOP, GOAL_HOME, GOAL_AWAY, DISMISS_REMINDER, END_HALF,
                  KICK_HOME_SCORED, KICK_HOME_MISSED, KICK_AWAY_SCORED, KICK_AWAY_MISSED }

    const SWIPE_UP = 0;
    const SWIPE_RIGHT = 1;
    const SWIPE_DOWN = 2;
    const SWIPE_LEFT = 3;

    const PRIMARY_PAGE = 0;

    // Maps a tap at (x, y) on a w x h screen to an action.
    function onTap(state as MatchState.Id, locked as Boolean, page as Number,
            x as Number, y as Number, w as Number, h as Number,
            scoreOn as Boolean) as Action {
        if (locked) {
            return NONE;
        }
        if (state == MatchState.SHOOTOUT) {
            var home = x < w / 2;
            var scored = y < h / 2;
            return home ? (scored ? KICK_HOME_SCORED : KICK_HOME_MISSED)
                        : (scored ? KICK_AWAY_SCORED : KICK_AWAY_MISSED);
        }
        if (state == MatchState.PAUSED) {
            // Integer w/2 and h/2 match the divider lines drawn by PausedView.
            if (y >= h / 2) {
                return END_HALF;
            }
            return (x < w / 2) ? RESUME : STOP;
        }
        if (state == MatchState.PLAYING) {
            if (scoreOn && page == PRIMARY_PAGE) {
                return (x < w / 2) ? GOAL_HOME : GOAL_AWAY;
            }
            return NONE;
        }
        if (state == MatchState.PRE_MATCH) {
            return DISMISS_REMINDER;
        }
        return NONE;
    }

    // Returns the page index after a swipe. Unchanged while locked, for
    // left/right swipes, or when pageCount < 2.
    function onSwipe(locked as Boolean, dir as Number, page as Number,
            pageCount as Number) as Number {
        if (locked || pageCount < 2) {
            return page;
        }
        if (dir == SWIPE_UP) {
            return (page + 1) % pageCount;
        }
        if (dir == SWIPE_DOWN) {
            return (page - 1 + pageCount) % pageCount;
        }
        return page;
    }

    // Returns true when back (swipe right / KEY_ESC) must be swallowed with no
    // action: always while locked, and in PLAYING, PAUSED, HALFTIME, FULL_TIME
    // and SHOOTOUT (Req 7.4, 7.6; extra-time-and-penalties Req 6.9, 11.7).
    // Returns false when the screen's own back behaviour applies: PRE_MATCH
    // exits the app (no Session), SUMMARY calls onSummaryDone, and SAVE_MENU is
    // a Menu2 whose onBack is overridden separately.
    function onBack(locked as Boolean, state as MatchState.Id) as Boolean {
        if (locked) {
            return true;
        }
        return state == MatchState.PLAYING || state == MatchState.PAUSED
            || state == MatchState.HALFTIME || state == MatchState.FULL_TIME
            || state == MatchState.SHOOTOUT;
    }

    // Returns true when an input the delegate has no mapping for (a key other
    // than ENTER / START / ESC / MENU, or hold / KEY_MENU with no menu) must be
    // swallowed, so the system default never applies during a Match (spec
    // in-match-focus-loss-hardening 2.4, 2.6): every Match state (PLAYING,
    // PAUSED, HALFTIME, FULL_TIME, SHOOTOUT, SUMMARY, SAVE_MENU). False only in
    // PRE_MATCH, where the system default (no Session yet) still applies.
    function consumesUnmapped(state as MatchState.Id) as Boolean {
        return state != MatchState.PRE_MATCH;
    }
}
