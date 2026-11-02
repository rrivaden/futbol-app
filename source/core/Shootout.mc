import Toybox.Lang;
// Penalty Shootout (design: "Shootout (core, new class)", Req 5.5-5.8,
// 5.12, 5.13, 6.8). Pure class, no WatchUi or device-only modules.
// Kicks are kept in Kick order in one Array<Number>, each entry
// TEAM_AWAY_BIT (away) | SCORED_BIT (scored). The counters _kh, _ka (Kicks
// taken) and _sh, _sa (scored Kicks) are kept in step by add() and undo(), so
// they always equal the counts over the array.
class Shootout {
    static const MAX_KICKS = 30;        // per team (Req 5.7)
    enum Winner { NONE, HOME, AWAY }
    private const TEAM_AWAY_BIT = 1;
    private const SCORED_BIT = 2;
    private var _kicks as Array<Number> = [] as Array<Number>;
    private var _kh as Number = 0;
    private var _ka as Number = 0;
    private var _sh as Number = 0;
    private var _sa as Number = 0;
    function initialize() {
    }
    // Appends a Kick. Returns false (and changes nothing) if that team
    // already has MAX_KICKS Kicks. Any team order is accepted (Req 5.8).
    function add(home as Boolean, scored as Boolean) as Boolean {
        if (home) {
            if (_kh >= MAX_KICKS) {
                return false;
            }
            _kh += 1;
            if (scored) {
                _sh += 1;
            }
        } else {
            if (_ka >= MAX_KICKS) {
                return false;
            }
            _ka += 1;
            if (scored) {
                _sa += 1;
            }
        }
        _kicks.add((home ? 0 : TEAM_AWAY_BIT) | (scored ? SCORED_BIT : 0));
        return true;
    }
    // Removes the most recent Kick of either team; false if none (Req 5.5, 5.6).
    function undo() as Boolean {
        var n = _kicks.size();
        if (n == 0) {
            return false;
        }
        var last = _kicks[n - 1];
        _kicks = _kicks.slice(0, n - 1);
        var scored = (last & SCORED_BIT) != 0;
        if ((last & TEAM_AWAY_BIT) == 0) {
            _kh -= 1;
            if (scored) {
                _sh -= 1;
            }
        } else {
            _ka -= 1;
            if (scored) {
                _sa -= 1;
            }
        }
        return true;
    }
    // Kicks taken by the team.
    function kicks(home as Boolean) as Number {
        return home ? _kh : _ka;
    }
    // Scored Kicks of the team.
    function score(home as Boolean) as Number {
        return home ? _sh : _sa;
    }
    // All Kicks of both teams.
    function size() as Number {
        return _kicks.size();
    }
    // i-th Kick of the team in Kick order (0-based): true scored, false
    // missed. False when the team has no i-th Kick.
    function kickAt(home as Boolean, i as Number) as Boolean {
        var team = home ? 0 : TEAM_AWAY_BIT;
        var seen = 0;
        for (var k = 0; k < _kicks.size(); k++) {
            var e = _kicks[k];
            if ((e & TEAM_AWAY_BIT) == team) {
                if (seen == i) {
                    return (e & SCORED_BIT) != 0;
                }
                seen += 1;
            }
        }
        return false;
    }
    // Decided Shootout (Req 6.8). In the first 5 Kicks per team a side is
    // decided once the other cannot catch up with its remaining Kicks; after
    // that (sudden death) once both have taken the same number and differ.
    // At kh == ka == 5 both branches agree.
    function isDecided() as Boolean {
        if (_kh <= 5 && _ka <= 5) {
            return _sh > _sa + (5 - _ka) || _sa > _sh + (5 - _kh);
        }
        return _kh == _ka && _sh != _sa;
    }
    // HOME or AWAY when decided, NONE otherwise.
    function winner() as Winner {
        if (!isDecided()) {
            return NONE;
        }
        return _sh > _sa ? HOME : AWAY;
    }
}
