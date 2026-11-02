import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Read-only info screen (bugfix 2.1): Settings > "Recording tip". Black
// background, the text in Theme.TEXT, wrapped on word boundaries and centred
// inside the round screen. Pushed with a plain WatchUi.BehaviorDelegate, so
// back pops it; nothing is read from or written to the settings.
//
// Layout: the largest font in FONT_LADDER for which the whole text fits a
// block centred on h/2 whose width is the chord at the block's top and bottom
// edge (Renderer.chord); for each font the block grows one line at a time
// until it fits or leaves the screen. If nothing fits, FONT_XTINY with the
// tallest block, truncated with "..." by fitTextToArea.
// APIs: Graphics.fitTextToArea 3.1.0 (minApiLevel 3.2.0).
class TipView extends WatchUi.View {
    const FONT_LADDER = [Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
    const MAX_LINES = 8;

    private var _id as ResourceId;
    private var _text as String = "";
    private var _font as Graphics.FontDefinition = Graphics.FONT_XTINY;

    function initialize(id as ResourceId) {
        View.initialize();
        _id = id;
    }

    function onLayout(dc as Graphics.Dc) as Void {
        var raw = WatchUi.loadResource(_id) as String;
        _text = raw;
        _font = Graphics.FONT_XTINY;
        if (!(Graphics has :fitTextToArea)) {
            return;
        }
        var h = dc.getHeight();
        var lastFit = null as String?;
        for (var f = 0; f < FONT_LADDER.size(); f++) {
            var font = FONT_LADDER[f];
            var fh = dc.getFontHeight(font);
            for (var n = 1; n <= MAX_LINES; n++) {
                var bh = fh * n;
                var top = (h - bh) / 2;
                var cw = Renderer.chord(dc, top, top + bh);
                if (top < 0 || cw <= 0) {
                    break;
                }
                var last = f == FONT_LADDER.size() - 1;
                // Truncation only as the last resort (smallest font).
                var fitted = Graphics.fitTextToArea(raw, font, cw, bh, false);
                if (fitted != null) {
                    _text = fitted;
                    _font = font;
                    return;
                }
                if (last) {
                    var t = Graphics.fitTextToArea(raw, font, cw, bh, true);
                    if (t != null) {
                        lastFit = t;
                    }
                }
            }
        }
        if (lastFit != null) {
            _text = lastFit;
        }
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, _font, _text,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
