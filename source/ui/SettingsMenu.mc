import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;
// Settings menu (design: "Views and delegates" SettingsMenu row, Assumptions
// 8 and 9, Error Handling Storage.setValue / invalid setting rows; Req 8.1,
// 8.2, 8.6, 8.7, 11.1). Opened from the Match Menu (pushed over it) and
// from PreMatch by hold (pushed over PreMatch).
//
// Items (sublabel = current value):
//   Half Length        "45 min" -> Menu2 sub-menu of 1..60 ("1 min".."60 min"),
//                      focus on the current value
//                      -> controller.applyHalfLength(v)
//   ET length          "15 min" -> Menu2 sub-menu of 1..Half Length ("1 min"..
//                      "N min"), always shown, focus on the current value
//                      -> controller.applyEtLength(v) (Req 3.5, 3.6). A Half
//                      Length below it lowers it; refresh() shows the new value
//   Position           "None"   -> sub-menu None/GK/DEF/MID/FWD (0..4)
//                      -> controller.applyPosition(v)
//   Score tracking     ToggleMenuItem; sublabel "Next match" during a Match
//                      (state != PRE_MATCH, Assumption 9)
//                      -> controller.applyScoreEnabled(v)
//   Count down         ToggleMenuItem, display only, applies at once
//                      -> controller.applyClockDown(v)
//   Knockout match     ToggleMenuItem -> controller.applyKnockout(v) (Req 3.11)
//   Recording tip      info only -> pushes TipView(RecordingTipText) with a
//                      plain BehaviorDelegate (back pops); reads and writes
//                      no setting (bugfix 2.1, moved from PreMatch)
//   Back               default: pops this menu (Req 7.6).
// Number of Periods is fixed at 2 in this version and not shown here
// (FutbolApp.onStart forces it); the core still supports 1..4 for a future
// extra-time feature.
// Half Length used a WatchUi.Picker before; it could not be changed on the
// vivoactive3m (touch) simulator, so it uses the Menu2 list fallback from
// design.md.
// Every change goes through the controller's apply* (never SettingsModel
// setters directly) so it re-arms the end-of-half alert and pushes the session
// fields. If a change was accepted but SettingsModel.lastWriteFailed(), the
// value applies for this run and a "Not saved" toast is pushed over this menu.
// A rejected value (only possible if the state changed while a sub-menu was
// open) leaves the setting unchanged and shows nothing (Req 8.2).
//
// View stack: [Top, (MatchMenu,) Settings, (sub-menu | toast)]. Each sub-menu
// pops only itself, before any toast is pushed, so the toast lands on
// Settings. Nothing here changes MatchState, so the ViewRouter never runs from
// this file (MatchMenu.mc contract rule 2).
//
// APIs at minApiLevel 3.2.0: Menu2 (addItem, getItem, findItemById,
// updateItem, setFocus), MenuItem.setSubLabel, ToggleMenuItem (isEnabled),
// Menu2InputDelegate 3.0.0; pushView, popView, loadResource 1.0.0.
class SettingsMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _controller as MatchController;
    private var _settings as SettingsModel;
    private var _menu as WatchUi.Menu2;

    // Builds and pushes the Settings menu. Returns its delegate (the tour
    // build uses it to open the Half Length sub-menu; other callers ignore it).
    static function open(controller as MatchController, settings as SettingsModel) as SettingsMenuDelegate {
        var d = create(controller, settings);
        d.push();
        return d;
    }
    // Builds the menu without pushing it (open() pushes; the tour build sets
    // the focus first, since setFocus on a shown Menu2 does not redraw).
    static function create(controller as MatchController, settings as SettingsModel) as SettingsMenuDelegate {
        var menu = new WatchUi.Menu2({:title => Rez.Strings.Settings});
        menu.addItem(ThemeIcon.item(Rez.Strings.HalfLength, "", :halfLen, :clock, Graphics.COLOR_BLACK));
        menu.addItem(ThemeIcon.item(Rez.Strings.EtLength, "", :etLen, :clock, Graphics.COLOR_BLACK));
        menu.addItem(ThemeIcon.item(Rez.Strings.Position, "", :position, :shirt, Graphics.COLOR_BLACK));
        var inMatch = controller.getState() != MatchState.PRE_MATCH;
        menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.ScoreTracking,
            inMatch ? Rez.Strings.NextMatch : null, :scoreOn, settings.scoreEnabled(), null));
        menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.CountDown, null, :clockDown,
            settings.clockDown(), null));
        menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.Knockout, null, :knockout,
            settings.knockout(), null));
        menu.addItem(ThemeIcon.item(Rez.Strings.RecordingTip, null, :recTip, :gear, Graphics.COLOR_BLACK));
        var d = new SettingsMenuDelegate(controller, settings, menu);
        d.refresh();
        return d;
    }
    function push() as Void {
        WatchUi.pushView(_menu, self, WatchUi.SLIDE_UP);
    }

    // "<m> min" (Rez.Strings.MinFormat).
    static function minLabel(m as Number) as String {
        return Lang.format(WatchUi.loadResource(Rez.Strings.MinFormat) as String, [m]);
    }
    // Label of Position value p (0 None, 1 GK, 2 DEF, 3 MID, 4 FWD).
    static function positionLabel(p as Number) as ResourceId {
        var ids = [Rez.Strings.PosNone, Rez.Strings.PosGK, Rez.Strings.PosDEF,
            Rez.Strings.PosMID, Rez.Strings.PosFWD] as Array<ResourceId>;
        return ids[(p >= 0 && p < ids.size()) ? p : 0];
    }

    function initialize(controller as MatchController, settings as SettingsModel, menu as WatchUi.Menu2) {
        Menu2InputDelegate.initialize();
        _controller = controller;
        _settings = settings;
        _menu = menu;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :halfLen) {
            _openHalfLengths();
        } else if (id == :etLen) {
            _openEtLengths();
        } else if (id == :position) {
            _openPositions();
        } else if (id == :scoreOn && item instanceof WatchUi.ToggleMenuItem) {
            // The item has already flipped; isEnabled() is the new value.
            _afterApply(_controller.applyScoreEnabled(item.isEnabled()));
        } else if (id == :clockDown && item instanceof WatchUi.ToggleMenuItem) {
            _afterApply(_controller.applyClockDown(item.isEnabled()));
        } else if (id == :knockout && item instanceof WatchUi.ToggleMenuItem) {
            _afterApply(_controller.applyKnockout(item.isEnabled()));
        } else if (id == :recTip) {
            WatchUi.pushView(new TipView(Rez.Strings.RecordingTipText), new WatchUi.BehaviorDelegate(),
                WatchUi.SLIDE_LEFT);
        }
    }

    // ---- Results from the sub-screens ----------------------------------------

    function onHalfLengthPicked(v as Number) as Void {
        _afterApply(_controller.applyHalfLength(v));
    }
    function onEtLengthPicked(v as Number) as Void {
        _afterApply(_controller.applyEtLength(v));
    }

    function onPositionPicked(v as Number) as Void {
        _afterApply(_controller.applyPosition(v));
    }

    // Current values into the sublabels.
    function refresh() as Void {
        _setSub(:halfLen, minLabel(_settings.halfLength()));
        _setSub(:etLen, minLabel(_settings.etLength()));
        _setSub(:position, WatchUi.loadResource(positionLabel(_settings.position())) as String);
        // Keep the toggles in step with the model (e.g. if a write threw
        // before the value changed; SettingsModel always applies it).
        _setToggle(:scoreOn, _settings.scoreEnabled());
        _setToggle(:clockDown, _settings.clockDown());
        _setToggle(:knockout, _settings.knockout());
    }
    // Focus an item by id before push() (tour build only: Count down toggle).
    (:tour)
    function focus(id as Symbol) as Void {
        var i = _menu.findItemById(id);
        if (i >= 0) {
            _menu.setFocus(i);
        }
    }

    // ---- Internals -----------------------------------------------------------

    // Called after the sub-screen popped itself, so a toast lands on Settings.
    private function _afterApply(ok as Boolean) as Void {
        refresh();
        WatchUi.requestUpdate();
        if (ok && _settings.lastWriteFailed()) {
            Toast.error(Rez.Strings.NotSaved);
        }
    }

    private function _setToggle(id as Symbol, on as Boolean) as Void {
        var i = _menu.findItemById(id);
        var t = i >= 0 ? _menu.getItem(i) : null;
        if (t instanceof WatchUi.ToggleMenuItem) {
            t.setEnabled(on);
            _menu.updateItem(t, i);
        }
    }
    private function _setSub(id as Symbol, text as String) as Void {
        var i = _menu.findItemById(id);
        if (i < 0) {
            return;
        }
        var item = _menu.getItem(i);
        if (item != null) {
            item.setSubLabel(text);
            _menu.updateItem(item, i);
        }
    }

    // 1..60 min, focus on the current value (Req 8.1). Item index = value - 1.
    private function _openHalfLengths() as Void {
        var sub = new WatchUi.Menu2({:title => Rez.Strings.HalfLength});
        var fmt = WatchUi.loadResource(Rez.Strings.MinFormat) as String;
        for (var v = 1; v <= 60; v++) {
            sub.addItem(new WatchUi.MenuItem(Lang.format(fmt, [v]), null, v, null));
        }
        var cur = _settings.halfLength() - 1;
        sub.setFocus((cur >= 0 && cur < 60) ? cur : 0);
        WatchUi.pushView(sub, new SettingsChoiceDelegate(method(:onHalfLengthPicked)), WatchUi.SLIDE_LEFT);
    }
    // 1..Half Length min, focus on the current value (Req 3.5). Item index =
    // value - 1.
    private function _openEtLengths() as Void {
        var sub = new WatchUi.Menu2({:title => Rez.Strings.EtLength});
        var fmt = WatchUi.loadResource(Rez.Strings.MinFormat) as String;
        var max = _settings.halfLength();
        for (var v = 1; v <= max; v++) {
            sub.addItem(new WatchUi.MenuItem(Lang.format(fmt, [v]), null, v, null));
        }
        var cur = _settings.etLength() - 1;
        sub.setFocus((cur >= 0 && cur < max) ? cur : 0);
        WatchUi.pushView(sub, new SettingsChoiceDelegate(method(:onEtLengthPicked)), WatchUi.SLIDE_LEFT);
    }
    // None/GK/DEF/MID/FWD = 0..4 (Req 11.1).
    private function _openPositions() as Void {
        var sub = new WatchUi.Menu2({:title => Rez.Strings.Position});
        for (var p = 0; p <= 4; p++) {
            sub.addItem(new WatchUi.MenuItem(positionLabel(p), null, p, null));
        }
        sub.setFocus(_settings.position());
        WatchUi.pushView(sub, new SettingsChoiceDelegate(method(:onPositionPicked)), WatchUi.SLIDE_LEFT);
    }
}

// Value list sub-menu (Half Length, ET length, Position): item ids are the Number
// values. Select pops this sub-menu, then hands the value to the Settings
// menu (which may push a toast). Back: default pop.
class SettingsChoiceDelegate extends WatchUi.Menu2InputDelegate {
    private var _onPick as Method(v as Number) as Void;

    function initialize(onPick as Method(v as Number) as Void) {
        Menu2InputDelegate.initialize();
        _onPick = onPick;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var v = item.getId();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        if (v instanceof Number) {
            _onPick.invoke(v);
        }
    }
}
