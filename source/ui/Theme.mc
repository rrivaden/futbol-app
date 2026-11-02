import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
// Shared colours and vector icons for the redesigned UI (one global).
//
// Colours: the vivoactive3m is a 64-colour MIP display, each RGB channel one
// of 00/55/AA/FF. Every constant below is a palette colour, so nothing is
// dithered. No gradients or anti-aliasing.
//
// Palette (phase 2, "broadcast" look): mostly white / grey on black, one
// pitch-green accent, team colours only in the score, amber only for
// stoppage and half time. ACCENT / BAD are dark enough that onColor() gives
// TEXT (white) on them (Rec. 601 luma 109 / 50). HOME / AWAY are light
// (luma 154 / 235), so team pills get dark text (BG) via onColor(); on the
// black GOAL flash they read as bright ring and scorer-number colours.
// AWAY can be switched to white 0xFFFFFF by editing its one line. HOME is
// close to HR zone 2 (0x00AAFF) but they never share a screen element.
//
// Icons are drawn with fillPolygon / fillCircle / fillRectangle / drawLine
// at a centre (cx, cy) and a nominal size s (px, the icon's height), meant
// for 14-40 px. Each sets its own colour and leaves the pen width at 1.
// All icons are original geometric drawings (no club, league or federation
// marks).
// APIs: fillPolygon, fillCircle, fillRoundedRectangle, drawArc are 1.0.0-1.2.0.
module Theme {
    const BG = 0x000000;
    const TEXT = 0xFFFFFF;
    const MUTED = 0xAAAAAA;
    const DIM = 0x555555;
    const ACCENT = 0x00AA55;     // pitch green: ring fill, highlights, Resume
    const STOPPAGE = 0xFFAA00;   // amber: stoppage and half time only
    const GOOD = ACCENT;
    const BAD = 0xAA0000;        // Stop, errors
    const HOME = 0x55AAFF;       // sky blue
    const AWAY = 0xFFFF55;       // yellow
    // HR zones 1..5 (index = zone - 1), Garmin's grey/blue/green/orange/red.
    const ZONES = [0xAAAAAA, 0x00AAFF, 0x00AA55, 0xFFAA00, 0xAA0000] as Array<Number>;
    // Zone colour for HrZones.zoneFor's result; MUTED when there is no zone.
    function zoneColor(zone as Number?) as Number {
        if (zone == null || zone < 1 || zone > ZONES.size()) {
            return MUTED;
        }
        return ZONES[zone - 1];
    }
    // Black or white, whichever contrasts more with bg (Rec. 601 luma).
    function onColor(bg as Number) as Number {
        var r = (bg >> 16) & 0xFF;
        var g = (bg >> 8) & 0xFF;
        var b = bg & 0xFF;
        return (299 * r + 587 * g + 114 * b) / 1000 >= 128 ? BG : TEXT;
    }
    // Draws the icon named by sym (:heart, :flag, :play, :stop, :clock,
    // :speed, :flame, :ball, :whistle, :shirt, :net, :pin, :lock, :gear,
    // :pause, :check, :cross). Unknown: nothing. bg is the colour behind the
    // icon, used for its cut-outs (whistle slot, pin and gear holes, collar,
    // flame core): BG on the app's own views, white in a Menu2 (ThemeIcon).
    function icon(dc as Graphics.Dc, sym as Symbol, cx as Number, cy as Number, s as Number,
            color as Number, bg as Number) as Void {
        if (sym == :heart) {
            heart(dc, cx, cy, s, color);
        } else if (sym == :flag) {
            flag(dc, cx, cy, s, color);
        } else if (sym == :play) {
            play(dc, cx, cy, s, color);
        } else if (sym == :stop) {
            stop(dc, cx, cy, s, color);
        } else if (sym == :clock) {
            clock(dc, cx, cy, s, color);
        } else if (sym == :speed) {
            speed(dc, cx, cy, s, color);
        } else if (sym == :flame) {
            flame(dc, cx, cy, s, color, bg);
        } else if (sym == :ball) {
            ball(dc, cx, cy, s);
        } else if (sym == :whistle) {
            whistle(dc, cx, cy, s, color, bg);
        } else if (sym == :shirt) {
            shirt(dc, cx, cy, s, color, bg);
        } else if (sym == :net) {
            net(dc, cx, cy, s, color, DIM);
        } else if (sym == :pin) {
            pin(dc, cx, cy, s, color, false, bg);
        } else if (sym == :lock) {
            lock(dc, cx, cy, s, color);
        } else if (sym == :gear) {
            gear(dc, cx, cy, s, color, bg);
        } else if (sym == :pause) {
            pause(dc, cx, cy, s, color);
        } else if (sym == :check) {
            check(dc, cx, cy, s, color);
        } else if (sym == :cross) {
            cross(dc, cx, cy, s, color);
        }
    }
    // ---- Icons -------------------------------------------------------------
    // Heart: two lobes over a downward triangle.
    function heart(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var q = s / 4;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx - q, cy - q / 2, q);
        dc.fillCircle(cx + q, cy - q / 2, q);
        dc.fillPolygon([[cx - 2 * q, cy - q / 2 + 1], [cx + 2 * q, cy - q / 2 + 1], [cx, cy + 2 * q]]);
    }
    // Location pin (GPS). With crossed = true a BAD slash marks "no fix".
    function pin(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number,
            crossed as Boolean, bg as Number) as Void {
        var r = (s * 3) / 10;
        var hy = cy - s / 2 + r;   // head centre
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, hy, r);
        dc.fillPolygon([[cx - r, hy + 1], [cx + r, hy + 1], [cx, cy + s / 2]]);
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, hy, r / 2);
        if (crossed) {
            dc.setColor(BAD, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(2);
            dc.drawLine(cx - s / 2, cy + s / 2, cx + s / 2, cy - s / 2);
            dc.setPenWidth(1);
        }
    }
    // Padlock: shackle arc over a filled body.
    function lock(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var bw = (s * 7) / 10;
        var bh = s / 2;
        var top = cy - s / 2;
        var r = bw / 2 - 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawArc(cx, top + r + 1, r, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
        dc.drawLine(cx - r, top + r + 1, cx - r, cy);
        dc.drawLine(cx + r, top + r + 1, cx + r, cy);
        dc.setPenWidth(1);
        dc.fillRectangle(cx - bw / 2, cy + s / 2 - bh, bw, bh);
    }
    // Soccer ball: white disc with a black outline, a black central pentagon,
    // seams from its corners and five partial patches cut by the edge (the
    // next ring of pentagons, in line with the central corners). Always
    // white/black, so it reads on black and on a team-colour background.
    function ball(dc as Graphics.Dc, cx as Number, cy as Number, s as Number) as Void {
        var r = s / 2;
        dc.setColor(TEXT, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, r);
        dc.setColor(BG, Graphics.COLOR_TRANSPARENT);
        var pr = r * 0.42;        // central pentagon circumradius
        var tip = r * 0.70;       // inner tip of an edge patch
        var spread = 0.42;        // half-angle of an edge patch, rad
        var pent = [] as Array<[Numeric, Numeric]>;
        for (var i = 0; i < 5; i++) {
            var a = Math.PI / 2 + i * 2 * Math.PI / 5;
            var ca = Math.cos(a);
            var sa = Math.sin(a);
            pent.add([cx + pr * ca, cy - pr * sa]);
            dc.fillPolygon([
                [cx + tip * ca, cy - tip * sa],
                [cx + r * Math.cos(a - spread), cy - r * Math.sin(a - spread)],
                [cx + r * Math.cos(a + spread), cy - r * Math.sin(a + spread)]
            ]);
            dc.drawLine(cx + pr * ca, cy - pr * sa, cx + tip * ca, cy - tip * sa);
        }
        dc.fillPolygon(pent);
        dc.setPenWidth(s >= 28 ? 2 : 1);
        dc.drawCircle(cx, cy, r);
        dc.setPenWidth(1);
    }
    // Referee whistle (side view): round barrel/chamber at the bottom left,
    // a straight mouthpiece rising slightly to the right from the top of the
    // chamber, a bg-coloured opening slot cut into the top where the two meet,
    // and a small lanyard ring at the chamber's upper left. Reads at 16 px.
    function whistle(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number,
            bg as Number) as Void {
        var r = s * 0.30;                    // chamber radius
        var ccx = cx - s * 0.18;             // chamber centre
        var ccy = cy + s * 0.18;
        var x0 = ccx;                        // mouthpiece top edge: chamber apex ...
        var y0 = ccy - r;
        var x1 = cx + s / 2.0;               // ... rising slightly to the right end
        var y1 = cy - s * 0.30;
        var t = s * 0.24;                    // mouthpiece thickness
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(ccx.toNumber(), ccy.toNumber(), r.toNumber());
        dc.fillPolygon([[x0, y0], [x1, y1], [x1, y1 + t], [x0, y0 + t]]);
        // Lanyard ring, touching the chamber at 135 degrees.
        var rr = s / 8 > 2 ? s / 8 : 2;
        var off = (r + rr) * 0.72;
        dc.setPenWidth(s >= 24 ? 2 : 1);
        dc.drawCircle((ccx - off).toNumber(), (ccy - off).toNumber(), rr);
        dc.setPenWidth(1);
        // Opening slot: a small notch in the top edge just right of the apex.
        var k = (y1 - y0) / (x1 - x0);
        var sx0 = ccx + s * 0.06;
        var sx1 = sx0 + s * 0.16;
        var d = s * 0.12;
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[sx0, y0 + k * (sx0 - x0) - 1], [sx1, y0 + k * (sx1 - x0) - 1],
            [sx1, y0 + k * (sx1 - x0) + d], [sx0, y0 + k * (sx0 - x0) + d]]);
    }
    // Goal: posts and crossbar (pen 2, color) with net lines (netColor).
    // Width is 1.5 s.
    function net(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number,
            netColor as Number) as Void {
        var hw = (s * 3) / 4;
        var top = cy - s / 2;
        var bottom = cy + s / 2;
        dc.setColor(netColor, Graphics.COLOR_TRANSPARENT);
        for (var k = -1; k <= 1; k++) {
            var x = cx + k * hw / 2;
            dc.drawLine(x, top, x, bottom);
        }
        dc.drawLine(cx - hw, top + s / 3, cx + hw, top + s / 3);
        dc.drawLine(cx - hw, top + (2 * s) / 3, cx + hw, top + (2 * s) / 3);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(cx - hw, bottom, cx - hw, top);
        dc.drawLine(cx - hw, top, cx + hw, top);
        dc.drawLine(cx + hw, top, cx + hw, bottom);
        dc.setPenWidth(1);
    }
    // Shirt (Position): body, two short sleeves, V collar notch.
    function shirt(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number,
            bg as Number) as Void {
        var a = s / 2.0;
        var bw = a * 0.55;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - bw, cy - a, 2 * bw, 2 * a);
        dc.fillPolygon([[cx - bw, cy - a], [cx - a, cy - a * 0.45], [cx - a * 0.75, cy - a * 0.1],
            [cx - bw, cy - a * 0.35]]);
        dc.fillPolygon([[cx + bw, cy - a], [cx + a, cy - a * 0.45], [cx + a * 0.75, cy - a * 0.1],
            [cx + bw, cy - a * 0.35]]);
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx - a * 0.25, cy - a], [cx + a * 0.25, cy - a], [cx, cy - a * 0.6]]);
    }
    // Pitch motif: a halfway line of half-width halfW through (cx, cy),
    // broken by a centre circle of radius r with a centre spot. Meant as a
    // thin DIM separator / background.
    function pitch(dc as Graphics.Dc, cx as Number, cy as Number, halfW as Number, r as Number,
            color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (halfW > r) {
            dc.drawLine(cx - halfW, cy, cx - r, cy);
            dc.drawLine(cx + r + 1, cy, cx + halfW, cy);
        }
        dc.drawCircle(cx, cy, r);
        dc.fillCircle(cx, cy, 1);
    }
    // Distance: a small flag on a pole.
    function flag(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var x = cx - s / 3;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(x, cy - s / 2, x, cy + s / 2);
        dc.setPenWidth(1);
        dc.fillPolygon([[x + 1, cy - s / 2], [cx + s / 2, cy - s / 4], [x + 1, cy]]);
    }
    // Play triangle pointing right.
    function play(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var h = s / 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx - h + 1, cy - h], [cx + h, cy], [cx - h + 1, cy + h]]);
    }
    // Stop square.
    function stop(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var h = (s * 2) / 5;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - h, cy - h, 2 * h, 2 * h);
    }
    // Stopwatch (Elapsed): ring, crown and one hand.
    function clock(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var r = (s * 2) / 5;
        var ccy = cy + s / 2 - r;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - 1, cy - s / 2, 3, ccy - r - (cy - s / 2) + 1);
        dc.setPenWidth(2);
        dc.drawCircle(cx, ccy, r);
        dc.setPenWidth(1);
        dc.drawLine(cx, ccy, cx, ccy - r + 2);
        dc.drawLine(cx, ccy, cx + r / 2, ccy);
    }
    // Speed: two chevrons pointing right.
    function speed(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var h = s / 3;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        for (var k = 0; k < 2; k++) {
            var x = cx - s / 2 + 1 + k * (s / 2);
            dc.drawLine(x, cy - h, x + h, cy);
            dc.drawLine(x + h, cy, x, cy + h);
        }
        dc.setPenWidth(1);
    }
    // Calories: a flame with three tongues (tallest in the middle) over a
    // round base, and a bg teardrop core so it does not read as a drop.
    function flame(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number,
            bg as Number) as Void {
        var a = s / 2.0;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, (cy + a * 0.38 + 0.5).toNumber(), (a * 0.62 + 0.5).toNumber());
        dc.fillPolygon([
            [cx - a * 0.62, cy + a * 0.35], [cx - a * 0.70, cy - a * 0.10], [cx - a * 0.45, cy - a * 0.55],
            [cx - a * 0.28, cy - a * 0.15], [cx - a * 0.05, cy - a], [cx + a * 0.30, cy - a * 0.45],
            [cx + a * 0.48, cy - a * 0.72], [cx + a * 0.70, cy - a * 0.15], [cx + a * 0.62, cy + a * 0.35]
        ]);
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        var ir = a * 0.22 > 1.0 ? a * 0.22 : 1.0;
        var iy = cy + a * 0.42;
        dc.fillCircle(cx, (iy + 0.5).toNumber(), (ir + 0.5).toNumber());
        dc.fillPolygon([[cx - ir, iy], [cx + ir, iy], [cx + a * 0.04, cy - a * 0.12]]);
    }
    // Gear (Settings): disc with eight square teeth and a BG hub.
    function gear(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number,
            bg as Number) as Void {
        var ro = s / 2.0;          // tooth tip radius
        var rb = s * 0.36;         // body radius
        var hw = s * 0.11;         // tooth half-width
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, rb.toNumber());
        for (var i = 0; i < 8; i++) {
            var a = i * Math.PI / 4;
            var ca = Math.cos(a);
            var sa = Math.sin(a);
            // Tooth: rectangle from radius rb - 1 to ro along direction a.
            var x0 = cx + (rb - 1) * ca;
            var y0 = cy + (rb - 1) * sa;
            var x1 = cx + ro * ca;
            var y1 = cy + ro * sa;
            dc.fillPolygon([[x0 - hw * sa, y0 + hw * ca], [x1 - hw * sa, y1 + hw * ca],
                [x1 + hw * sa, y1 - hw * ca], [x0 + hw * sa, y0 - hw * ca]]);
        }
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, (s * 0.15).toNumber() > 1 ? (s * 0.15).toNumber() : 1);
    }
    // Pause: two vertical bars.
    function pause(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var h = (s * 2) / 5;
        var bw = s / 4 > 2 ? s / 4 : 2;
        var gap = s / 6 > 2 ? s / 6 : 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - gap / 2 - bw, cy - h, bw, 2 * h);
        dc.fillRectangle(cx + gap - gap / 2, cy - h, bw, 2 * h);
    }
    // Checkmark (Save / success), pen s / 6.
    function check(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var h = s / 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(s / 6 > 2 ? s / 6 : 2);
        dc.drawLine(cx - h + 1, cy, cx - h / 4, cy + h * 2 / 3);
        dc.drawLine(cx - h / 4, cy + h * 2 / 3, cx + h - 1, cy - h * 2 / 3);
        dc.setPenWidth(1);
    }
    // Cross (Discard / failure), pen s / 6.
    function cross(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        var h = (s * 2) / 5;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(s / 6 > 2 ? s / 6 : 2);
        dc.drawLine(cx - h, cy - h, cx + h, cy + h);
        dc.drawLine(cx - h, cy + h, cx + h, cy - h);
        dc.setPenWidth(1);
    }
}
