// Feature: match-clock-and-labels-fix, Property 8: Team colours (C2)
//
// Theme.HOME and Theme.AWAY are palette colours (each RGB channel 00, 55, AA
// or FF), distinct from each other and from Theme.STOPPAGE, Theme.ACCENT,
// Theme.BAD and Theme.BG, have Rec. 601 luma >= 128 (readable on black), and
// Theme.onColor(HOME) / Theme.onColor(AWAY) return Theme.BG (dark pill text).
// **Validates: Requirements 2.2, 2.3**
//
// Bug condition exploration: unfixed HOME = 0x0055AA (luma ~69) and
// AWAY = 0xAA0000 (== Theme.BAD, luma ~50), so this test is expected to FAIL
// there.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module ThemeColoursTests {
    (:test)
    module TcCheck {
        function isPaletteChannel(c as Number) as Boolean {
            return c == 0x00 || c == 0x55 || c == 0xAA || c == 0xFF;
        }
        function isPalette(rgb as Number) as Boolean {
            return isPaletteChannel((rgb >> 16) & 0xFF) && isPaletteChannel((rgb >> 8) & 0xFF)
                && isPaletteChannel(rgb & 0xFF);
        }
        function luma(rgb as Number) as Number {
            return (299 * ((rgb >> 16) & 0xFF) + 587 * ((rgb >> 8) & 0xFF) + 114 * (rgb & 0xFF)) / 1000;
        }
        function hex(rgb as Number) as String {
            return "0x" + rgb.format("%06X");
        }
        // Checks one team colour; returns false and logs each violation.
        function team(logger as Test.Logger, name as String, c as Number) as Boolean {
            var ok = true;
            var tag = "Property 8 failed: " + name + " " + hex(c);
            if (!isPalette(c)) {
                logger.error(tag + " is not a palette colour");
                ok = false;
            }
            var others = [Theme.STOPPAGE, Theme.ACCENT, Theme.BAD, Theme.BG] as Array<Number>;
            var names = ["STOPPAGE", "ACCENT", "BAD", "BG"] as Array<String>;
            for (var i = 0; i < others.size(); i++) {
                if (c == others[i]) {
                    logger.error(tag + " equals Theme." + names[i]);
                    ok = false;
                }
            }
            if (luma(c) < 128) {
                logger.error(tag + " luma " + luma(c) + " < 128 (not readable on black)");
                ok = false;
            }
            if (Theme.onColor(c) != Theme.BG) {
                logger.error(tag + " onColor " + hex(Theme.onColor(c)) + ", expected Theme.BG");
                ok = false;
            }
            return ok;
        }
    }

    (:test)
    function themeTeamColours(logger as Test.Logger) as Boolean {
        var ok = TcCheck.team(logger, "HOME", Theme.HOME);
        ok = TcCheck.team(logger, "AWAY", Theme.AWAY) && ok;
        if (Theme.HOME == Theme.AWAY) {
            logger.error("Property 8 failed: HOME == AWAY " + TcCheck.hex(Theme.HOME));
            ok = false;
        }
        return ok;
    }

    // Preservation (Property 8, second part): the non-team colours keep their
    // F values.
    // **Validates: Requirements 3.10, 3.11**
    // Observed on unfixed code (F): passes.
    (:test)
    function themeOtherColoursUnchanged(logger as Test.Logger) as Boolean {
        var ok = true;
        var got = [Theme.STOPPAGE, Theme.ACCENT, Theme.BAD] as Array<Number>;
        var want = [0xFFAA00, 0x00AA55, 0xAA0000] as Array<Number>;
        var names = ["STOPPAGE", "ACCENT", "BAD"] as Array<String>;
        for (var i = 0; i < got.size(); i++) {
            if (got[i] != want[i]) {
                logger.error("Preservation failed: Theme." + names[i] + " " + TcCheck.hex(got[i])
                    + ", expected " + TcCheck.hex(want[i]));
                ok = false;
            }
        }
        var zones = [0xAAAAAA, 0x00AAFF, 0x00AA55, 0xFFAA00, 0xAA0000] as Array<Number>;
        if (Theme.ZONES.size() != zones.size()) {
            logger.error("Preservation failed: Theme.ZONES has " + Theme.ZONES.size() + " entries, expected "
                + zones.size());
            return false;
        }
        for (var i = 0; i < zones.size(); i++) {
            if (Theme.ZONES[i] != zones[i]) {
                logger.error("Preservation failed: Theme.ZONES[" + i + "] " + TcCheck.hex(Theme.ZONES[i])
                    + ", expected " + TcCheck.hex(zones[i]));
                ok = false;
            }
        }
        return ok;
    }
}
