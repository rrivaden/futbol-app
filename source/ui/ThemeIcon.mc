import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;
// Menu icon drawn with Theme.icon (one global). Menu2 hands draw() a dc
// sized to the icon area (SDK Menu2Sample CustomIcon), so the icon is
// centred in it at 60% of its smaller side.
//
// Menu2 on the vivoactive3m draws its items black on WHITE (tour shots
// 09/11/14/19/21), whatever the app's own theme is. So callers pass a colour
// that reads on white: Graphics.COLOR_BLACK for neutral icons, Theme.ACCENT /
// Theme.BAD for the green and red accents (both dark enough to read on white
// and on black). Cut-outs (whistle slot, pin and gear holes, shirt collar,
// flame core) are drawn in MENU_BG so they show the menu background.
//
// ThemeIcon.item(...) builds an IconMenuItem (API 3.0.0; minApiLevel is
// 3.2.0, so it always exists on the target). It is a MenuItem subclass, so
// getId / setSubLabel / findItemById in the delegates work unchanged.
class ThemeIcon extends WatchUi.Drawable {
    private const MENU_BG = 0xFFFFFF;
    private var _sym as Symbol;
    private var _color as Number;
    static function item(label as String or ResourceId, sub as String or ResourceId or Null,
            id as Object, sym as Symbol, color as Number) as WatchUi.MenuItem {
        return new WatchUi.IconMenuItem(label, sub, id, new ThemeIcon(sym, color), null);
    }
    function initialize(sym as Symbol, color as Number) {
        Drawable.initialize({});
        _sym = sym;
        _color = color;
    }
    function draw(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var s = ((w < h ? w : h) * 6) / 10;
        if (s < 12) {
            s = 12;
        }
        Theme.icon(dc, _sym, w / 2, h / 2, s, _color, MENU_BG);
    }
}
