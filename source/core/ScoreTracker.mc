import Toybox.Lang;
// Team score tracking (design: "ScoreTracker (core)", Req 12.2-12.4).
// Goals are kept as an ordered history (true = home, false = away) so undo()
// removes the most recent goal regardless of side. Per-side counts are kept
// alongside the history so home()/away() are O(1); they always equal the
// number of true/false entries in the history.
// Each side is capped at MAX_GOALS (the FIT home_score/away_score fields are
// uint8, 0..255). addGoal() for a side already at the cap is a no-op: nothing
// is pushed, so a later undo() still removes the last goal actually recorded.
class ScoreTracker {
    static const MAX_GOALS = 255;
    private var _history as Array<Boolean> = [] as Array<Boolean>;
    private var _home as Number = 0;
    private var _away as Number = 0;
    function initialize() {
    }
    // Adds one goal to home (true) or away (false). Ignored at the per-side cap.
    function addGoal(home as Boolean) as Void {
        if (home) {
            if (_home >= MAX_GOALS) {
                return;
            }
            _home += 1;
        } else {
            if (_away >= MAX_GOALS) {
                return;
            }
            _away += 1;
        }
        _history.add(home);
    }
    // Removes the most recent goal. Returns false and changes nothing if empty.
    function undo() as Boolean {
        var n = _history.size();
        if (n == 0) {
            return false;
        }
        var last = _history[n - 1];
        _history = _history.slice(0, n - 1);
        if (last) {
            _home -= 1;
        } else {
            _away -= 1;
        }
        return true;
    }
    function home() as Number {
        return _home;
    }
    function away() as Number {
        return _away;
    }
}
