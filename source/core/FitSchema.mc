import Toybox.Lang;

// FIT developer-field schema (design: "FIT Schema", docs/fit-schema.md, Req 9.4).
// The only source SessionRecorder uses for field ids, names, types and units.
// Ids and names are fixed forever: a new field gets a new id, an id is never reused.
//
// Data types and message types are plain Numbers holding the FIT protocol values
// (FIT base type numbers, FIT global message numbers). Core must stay free of
// device-only modules, and Toybox.FitContributor needs the FitContributor permission
// and is not usable from core/tests. platform/SessionRecorder.mc maps these to
// FitContributor.DATA_TYPE_* and FitContributor/Fit MESG_TYPE_* explicitly.
module FitSchema {
    // Field ids (FitContributor field id = FIT developer field_definition_number).
    const FIELD_PERIOD = 0;
    const FIELD_STOPPAGE_TIME = 1;
    const FIELD_HALF_LENGTH = 2;
    const FIELD_NUM_PERIODS = 3;
    const FIELD_POSITION = 4;
    const FIELD_HOME_SCORE = 5;
    const FIELD_AWAY_SCORE = 6;
    // Created only when Knockout At Kickoff is on (Req 8.2, 8.3).
    const FIELD_ET_LENGTH = 7;
    const FIELD_PEN_HOME = 8;
    const FIELD_PEN_AWAY = 9;
    const FIELD_COUNT = 10;

    // Field names (the FIT developer field_name).
    const NAME_PERIOD = "period";
    const NAME_STOPPAGE_TIME = "stoppage_time";
    const NAME_HALF_LENGTH = "half_length";
    const NAME_NUM_PERIODS = "num_periods";
    const NAME_POSITION = "position";
    const NAME_HOME_SCORE = "home_score";
    const NAME_AWAY_SCORE = "away_score";
    const NAME_ET_LENGTH = "et_length";
    const NAME_PEN_HOME = "pen_home";
    const NAME_PEN_AWAY = "pen_away";

    // FIT base type numbers (same values as FitContributor.DATA_TYPE_UINT8/UINT16).
    const TYPE_UINT8 = 2;
    const TYPE_UINT16 = 132;

    // FIT global message numbers (same values as Fit/FitContributor MESG_TYPE_LAP/SESSION).
    const MESG_LAP = 19;
    const MESG_SESSION = 18;

    // Units strings ("" = no units).
    const UNITS_NONE = "";
    const UNITS_SECONDS = "s";
    const UNITS_MINUTES = "min";

    // Position values written to `position`.
    const POSITION_NONE = 0;
    const POSITION_GK = 1;
    const POSITION_DEF = 2;
    const POSITION_MID = 3;
    const POSITION_FWD = 4;

    // Largest value of a uint16 field.
    const UINT16_MAX = 65535;

    // `pen_home` / `pen_away` value when no Shootout was played. 255 is the FIT
    // uint8 invalid value, so a 0-0 Shootout stays distinct (Req 8.6).
    const PEN_NOT_PLAYED = 255;

    // Per-field tables, indexed by field id.
    const NAMES = [NAME_PERIOD, NAME_STOPPAGE_TIME, NAME_HALF_LENGTH, NAME_NUM_PERIODS,
                   NAME_POSITION, NAME_HOME_SCORE, NAME_AWAY_SCORE,
                   NAME_ET_LENGTH, NAME_PEN_HOME, NAME_PEN_AWAY] as Array<String>;
    const TYPES = [TYPE_UINT8, TYPE_UINT16, TYPE_UINT8, TYPE_UINT8,
                   TYPE_UINT8, TYPE_UINT8, TYPE_UINT8,
                   TYPE_UINT8, TYPE_UINT8, TYPE_UINT8] as Array<Number>;
    const MESGS = [MESG_LAP, MESG_LAP, MESG_SESSION, MESG_SESSION,
                   MESG_SESSION, MESG_SESSION, MESG_SESSION,
                   MESG_SESSION, MESG_SESSION, MESG_SESSION] as Array<Number>;
    const UNITS = [UNITS_NONE, UNITS_SECONDS, UNITS_MINUTES, UNITS_NONE,
                   UNITS_NONE, UNITS_NONE, UNITS_NONE,
                   UNITS_MINUTES, UNITS_NONE, UNITS_NONE] as Array<String>;

    // True when field `id` exists in a Session created with this spec:
    // ids 0..4 always, 5..6 iff score, 7..9 iff knockout. False outside 0..9.
    function inSpec(id as Number, score as Boolean, knockout as Boolean) as Boolean {
        if (id < 0 || id >= FIELD_COUNT) {
            return false;
        }
        if (id >= FIELD_ET_LENGTH) {
            return knockout;
        }
        if (id >= FIELD_HOME_SCORE) {
            return score;
        }
        return true;
    }

    // Value for `stoppage_time`: min(65535, ms/1000) with integer division.
    // A negative input (never produced by MatchClock) is clamped to 0 so the
    // value always fits a uint16.
    function stoppageSec(ms as Number) as Number {
        if (ms <= 0) {
            return 0;
        }
        var s = ms / 1000;
        return s > UINT16_MAX ? UINT16_MAX : s;
    }
}
