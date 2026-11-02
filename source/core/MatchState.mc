import Toybox.Lang;

// Core match state ids and transition guards (design: "MatchState (core)" and
// the state diagram). Pure module, no WatchUi or device-only modules.
// MatchController checks allows() before acting on any intent; an intent that
// is not allowed is a no-op. Overlays (Match Menu, End Half confirmation,
// Settings, pickers, DiscardConfirm) are not states: DiscardConfirm is a
// confirmation shown on SAVE_MENU, so DISCARD means "Discard confirmed".
module MatchState {
    // FULL_TIME (Full-Time Decision and its Break screen) and SHOOTOUT are
    // appended so the existing numeric values do not shift.
    enum Id { PRE_MATCH, PLAYING, PAUSED, HALFTIME, SUMMARY, SAVE_MENU, FULL_TIME, SHOOTOUT }

    // ENDED_AT_HALFTIME: End Match chosen in Halftime after Period k. Summary and
    // Save behave as FINISHED; Resume returns to Halftime instead of Playing.
    // ENDED_AT_SHOOTOUT: End shootout confirmed. Summary and Save behave as
    // FINISHED; Resume returns to the Shootout.
    enum EndReason { STOPPED, FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT }

    enum Intent {
        BUTTON, RESUME_TAP, STOP_TAP, END_HALF, SUMMARY_DONE, SAVE, DISCARD, RESUME, GOAL, UNDO, END_MATCH,
        EXTRA_TIME, PENALTIES, KICK, UNDO_KICK, END_SHOOTOUT
    }

    // Returns true when intent i has a transition (or, for GOAL/UNDO, an
    // in-state action) from state s in the state diagram:
    //   BUTTON       PreMatch->Playing, Playing->Paused, Paused->Playing,
    //                Halftime->Playing, Summary->SaveMenu (not in SaveMenu)
    //   RESUME_TAP   Paused->Playing
    //   STOP_TAP     Paused->Summary(STOPPED)
    //   END_HALF     Playing|Paused -> Halftime or Summary(FINISHED)
    //   SUMMARY_DONE Summary->SaveMenu (back key)
    //   SAVE, DISCARD, RESUME  SaveMenu only
    //   GOAL, UNDO   Playing|Paused only (Match Menu / score input during a Period)
    //   END_MATCH    Halftime -> Summary(ENDED_AT_HALFTIME) (Match Menu, confirmed),
    //                FullTime -> Summary(FINISHED) (Full-Time Decision)
    //   EXTRA_TIME, PENALTIES  FullTime only (Full-Time Decision)
    //   KICK, UNDO_KICK, END_SHOOTOUT  Shootout only
    // In FullTime and Shootout the button is a UI action, not a transition.
    function allows(s as Id, i as Intent) as Boolean {
        switch (i) {
            case BUTTON:
                return s == PRE_MATCH || s == PLAYING || s == PAUSED || s == HALFTIME || s == SUMMARY;
            case RESUME_TAP:
            case STOP_TAP:
                return s == PAUSED;
            case END_HALF:
            case GOAL:
            case UNDO:
                return s == PLAYING || s == PAUSED;
            case SUMMARY_DONE:
                return s == SUMMARY;
            case END_MATCH:
                return s == HALFTIME || s == FULL_TIME;
            case EXTRA_TIME:
            case PENALTIES:
                return s == FULL_TIME;
            case KICK:
            case UNDO_KICK:
            case END_SHOOTOUT:
                return s == SHOOTOUT;
            case SAVE:
            case DISCARD:
            case RESUME:
                return s == SAVE_MENU;
        }
        return false;
    }

    // True when Period `period` is the last regulation half (Number of Periods
    // `numPeriods`). Ending it goes to Summary(FINISHED), and the UI says
    // "FULL TIME" / "Full time?" instead of "HALF TIME" / "Half time?".
    // Delegates to Periods.isLastRegulation (p == n); for p <= n this equals
    // the old p >= n rule.
    function isLastPeriod(period as Number, numPeriods as Number) as Boolean {
        return Periods.isLastRegulation(period, numPeriods);
    }
}
