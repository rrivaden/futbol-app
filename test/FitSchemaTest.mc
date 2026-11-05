import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module FitSchemaTests {
    // Example checks for FitSchema (task 5.4): ids 0..13 unique and in range,
    // tables match docs/fit-schema.md, stoppageSec examples.
    (:test)
    function fitSchemaTest(logger as Test.Logger) as Boolean {
        var ids = [FitSchema.FIELD_PERIOD, FitSchema.FIELD_STOPPAGE_TIME, FitSchema.FIELD_HALF_LENGTH,
                   FitSchema.FIELD_NUM_PERIODS, FitSchema.FIELD_POSITION, FitSchema.FIELD_HOME_SCORE,
                   FitSchema.FIELD_AWAY_SCORE, FitSchema.FIELD_ET_LENGTH, FitSchema.FIELD_PEN_HOME,
                   FitSchema.FIELD_PEN_AWAY, FitSchema.FIELD_PLAYING_TIME,
                   FitSchema.FIELD_SIDELINE_TIME, FitSchema.FIELD_TOTAL_PLAYING_TIME,
                   FitSchema.FIELD_TOTAL_SIDELINE_TIME] as Array<Number>;
        var ok = FitSchema.FIELD_COUNT == 14 && ids.size() == FitSchema.FIELD_COUNT;
        var seen = new [14] as Array<Boolean?>;
        for (var i = 0; i < ids.size(); i++) {
            var id = ids[i];
            if (id < 0 || id > 13 || seen[id] == true) {
                ok = false;
            } else {
                seen[id] = true;
            }
        }
        ok = ok && FitSchema.NAMES.size() == 14 && FitSchema.TYPES.size() == 14
            && FitSchema.MESGS.size() == 14 && FitSchema.UNITS.size() == 14;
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

    // Time fields 10..13 (in-match-focus-loss-hardening task 3.6, Req 2.14):
    // ids, names, uint16 seconds, lap / session messages.
    (:test)
    function fitSchemaTimeFieldsTest(logger as Test.Logger) as Boolean {
        var ok = FitSchema.FIELD_PLAYING_TIME == 10 && FitSchema.FIELD_SIDELINE_TIME == 11
            && FitSchema.FIELD_TOTAL_PLAYING_TIME == 12 && FitSchema.FIELD_TOTAL_SIDELINE_TIME == 13;
        ok = ok && FitSchema.NAMES[10].equals("playing_time")
            && FitSchema.NAMES[11].equals("sideline_time")
            && FitSchema.NAMES[12].equals("total_playing_time")
            && FitSchema.NAMES[13].equals("total_sideline_time");
        ok = ok && FitSchema.MESGS[10] == FitSchema.MESG_LAP
            && FitSchema.MESGS[11] == FitSchema.MESG_LAP
            && FitSchema.MESGS[12] == FitSchema.MESG_SESSION
            && FitSchema.MESGS[13] == FitSchema.MESG_SESSION;
        for (var id = 10; id <= 13; id++) {
            ok = ok && FitSchema.TYPES[id] == FitSchema.TYPE_UINT16
                && FitSchema.UNITS[id].equals("s");
        }
        if (!ok) {
            logger.error("FitSchema time fields check failed");
        }
        return ok;
    }

    // secU16 and stoppageSec: min(65535, ms / 1000), 0 for ms <= 0.
    (:test)
    function fitSchemaSecU16Test(logger as Test.Logger) as Boolean {
        var ins = [0, 999, 1000, 65535999, 65536000, -1500] as Array<Number>;
        var exp = [0, 0, 1, 65535, 65535, 0] as Array<Number>;
        var ok = true;
        for (var i = 0; i < ins.size(); i++) {
            var a = FitSchema.secU16(ins[i]);
            var b = FitSchema.stoppageSec(ins[i]);
            if (a != exp[i] || b != exp[i]) {
                logger.error("ms " + ins[i] + ": secU16 " + a + " stoppageSec " + b
                    + ", expected " + exp[i]);
                ok = false;
            }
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

    // Full inSpec table: ids -1..14 x all (score, knockout) combinations
    // (task 4.3, Req 8.2, 8.3; ids 10..13 always, task 3.6).
    (:test)
    function fitSchemaInSpecTableTest(logger as Test.Logger) as Boolean {
        var ok = true;
        for (var c = 0; c < 4; c++) {
            var score = (c & 1) != 0;
            var knockout = (c & 2) != 0;
            for (var id = -1; id <= 14; id++) {
                var expected = false;
                if (id < 0 || id > 13) {
                    expected = false;
                } else if (id >= 10 || id <= 4) {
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
