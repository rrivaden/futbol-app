import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module FitSchemaTests {
    // Example checks for FitSchema (task 5.4): ids 0..9 unique and in range,
    // tables match docs/fit-schema.md, stoppageSec examples.
    (:test)
    function fitSchemaTest(logger as Test.Logger) as Boolean {
        var ids = [FitSchema.FIELD_PERIOD, FitSchema.FIELD_STOPPAGE_TIME, FitSchema.FIELD_HALF_LENGTH,
                   FitSchema.FIELD_NUM_PERIODS, FitSchema.FIELD_POSITION, FitSchema.FIELD_HOME_SCORE,
                   FitSchema.FIELD_AWAY_SCORE, FitSchema.FIELD_ET_LENGTH, FitSchema.FIELD_PEN_HOME,
                   FitSchema.FIELD_PEN_AWAY] as Array<Number>;
        var ok = FitSchema.FIELD_COUNT == 10 && ids.size() == FitSchema.FIELD_COUNT;
        var seen = [false, false, false, false, false, false, false, false, false, false] as Array<Boolean>;
        for (var i = 0; i < ids.size(); i++) {
            var id = ids[i];
            if (id < 0 || id > 9 || seen[id]) {
                ok = false;
            } else {
                seen[id] = true;
            }
        }
        ok = ok && FitSchema.NAMES.size() == 10 && FitSchema.TYPES.size() == 10
            && FitSchema.MESGS.size() == 10 && FitSchema.UNITS.size() == 10;
        ok = ok && FitSchema.NAMES[FitSchema.FIELD_STOPPAGE_TIME].equals("stoppage_time");
        ok = ok && FitSchema.TYPES[FitSchema.FIELD_STOPPAGE_TIME] == FitSchema.TYPE_UINT16;
        ok = ok && FitSchema.MESGS[FitSchema.FIELD_PERIOD] == FitSchema.MESG_LAP;
        ok = ok && FitSchema.MESGS[FitSchema.FIELD_AWAY_SCORE] == FitSchema.MESG_SESSION;
        ok = ok && FitSchema.UNITS[FitSchema.FIELD_HALF_LENGTH].equals("min");
        ok = ok && FitSchema.stoppageSec(0) == 0;
        ok = ok && FitSchema.stoppageSec(59999) == 59;
        ok = ok && FitSchema.stoppageSec(70000000) == 65535;
        if (!ok) {
            logger.error("FitSchema check failed");
        }
        return ok;
    }

    // Knockout fields 7..9 match docs/fit-schema.md and PEN_NOT_PLAYED is the
    // uint8 invalid value (task 4.3, Req 8.2, 8.6, 8.7).
    (:test)
    function fitSchemaKnockoutFieldsTest(logger as Test.Logger) as Boolean {
        var ok = FitSchema.FIELD_ET_LENGTH == 7 && FitSchema.FIELD_PEN_HOME == 8
            && FitSchema.FIELD_PEN_AWAY == 9;
        ok = ok && FitSchema.NAMES[7].equals("et_length")
            && FitSchema.NAMES[8].equals("pen_home")
            && FitSchema.NAMES[9].equals("pen_away");
        ok = ok && FitSchema.UNITS[7].equals("min")
            && FitSchema.UNITS[8].equals("")
            && FitSchema.UNITS[9].equals("");
        for (var id = 7; id <= 9; id++) {
            ok = ok && FitSchema.TYPES[id] == FitSchema.TYPE_UINT8
                && FitSchema.MESGS[id] == FitSchema.MESG_SESSION;
        }
        ok = ok && FitSchema.PEN_NOT_PLAYED == 255;
        if (!ok) {
            logger.error("FitSchema knockout fields check failed");
        }
        return ok;
    }

    // Full inSpec table: ids -1..10 x all (score, knockout) combinations
    // (task 4.3, Req 8.2, 8.3).
    (:test)
    function fitSchemaInSpecTableTest(logger as Test.Logger) as Boolean {
        var ok = true;
        for (var c = 0; c < 4; c++) {
            var score = (c & 1) != 0;
            var knockout = (c & 2) != 0;
            for (var id = -1; id <= 10; id++) {
                var expected = false;
                if (id < 0 || id > 9) {
                    expected = false;
                } else if (id <= 4) {
                    expected = true;
                } else if (id <= 6) {
                    expected = score;
                } else {
                    expected = knockout;
                }
                if (FitSchema.inSpec(id, score, knockout) != expected) {
                    logger.error("inSpec(" + id + ", " + score + ", " + knockout + ") != " + expected);
                    ok = false;
                }
            }
        }
        return ok;
    }
}
