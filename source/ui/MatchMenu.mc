import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

// Match Menu (design: "Views and delegates" MatchMenu and HalftimeView rows,
// state diagram End Half edges; Req 4.4, 4.8, 7.2, 7.3, 7.6, 12.4).
//
// Items, in order:
//   End Half   Playing/Paused only (hidden in Halftime), labelled with the
//              Period ("End 1st half", "End Period 3") ->
//              Confirmation("End 1st half?") -> YES: onEndHalfConfirmed()
//              (deferred, see below); NO: back to this menu (Req 7.3).
//   End Match  Halftime only -> Confirmation("End match?") -> YES:
//              onEndMatchConfirmed() (same deferred path as End Half);
//              NO: back to this menu (Req 7.8).
//   Settings   -> SettingsMenuDelegate.open (pushed on top of this menu).
//   Lock       -> setLocked(true), then this menu pops itself.
//   Undo Goal  only if score tracking is on for this Match and the state is
//              Playing/Paused (the controller rejects UNDO in Halftime, and the
//              design's Halftime row lists only Settings and Lock). Sublabel
//              shows the current "home-away". -> onUndoGoal(): true pops the
//              menu so the updated score is visible; false shows "No goals"
//              over the menu (Req 12.4).
//   Back       default Menu2InputDelegate.onBack: pops the menu (Req 7.6).
//
// Openers for the wiring (task 12.1). MatchInputDelegate wants a bound
// Method() as Void, so 12.1 creates one MenuOpener and passes its methods:
//   var opener = new MenuOpener(controller, settings);
//   new DataPageDelegate(controller, view, opener.method(:openMatchMenu))
//   new MatchInputDelegate(controller, opener.method(:openMatchMenu))  // Paused, Halftime
//   new PreMatchDelegate(controller, settings, v, opener.method(:openSettings))
// The static openers MatchMenuDelegate.open(controller, settings) and
// SettingsMenuDelegate.open(controller, settings) can be called directly too.
//
// View-stack contract (12.1's ViewRouter MUST follow it; consistent with
// SaveMenu.mc):
//   1. The Match Menu, Settings, its sub-menus, the picker, the End Half
//      Confirmation and toasts are PUSHED over a top-level view (DataPage,
//      Paused, Halftime, PreMatch). Example: [DataPage, MatchMenu, Settings,
//      Picker]. Each overlay pops only itself (or the system pops it).
//   2. None of these overlays changes MatchState, except End Half / End Match
//      (and the button prompt, see HalfPromptDelegate). Lock, Undo
//      Goal and settings changes only fire the controller's update callback,
//      never the state-change callback, so the router never runs while an
//      overlay other than the End Half path is on top.
//   3. End Half / End Match: by the time onEndHalfConfirmed() or
//      onEndMatchConfirmed() runs, this file has already popped the Match
//      Menu, so the top-level view is on top of the stack ([DataPage],
//      [Paused] or [Halftime]). The router then simply switchToView()s to
//      Halftime or Summary in its state-change callback: [Halftime] or
//      [Summary]. The router must NOT pop on this path.
//   4. Every switch the router performs on a state change therefore replaces a
//      top-level view that is on top of the stack; the only exception is
//      leaving SAVE_MENU, which SaveMenu.mc documents (pop the menu first).
//
// Why End Half is deferred: the system pops a Confirmation itself after
// onResponse() returns. If the menu pop and the controller call (and so the
// router's switch) ran inside onResponse, the system's pop would afterwards
// remove the new Halftime/Summary view or the wrong view. So onResponse(YES)
// only starts a 100 ms one-shot timer. While it is pending this delegate
// ignores onSelect and onBack, so nothing can remove the menu early; when the
// timer fires the Confirmation is gone and the menu is on top, so one
// popView() removes exactly the menu, then the controller call runs (rule 3).
//
// APIs at minApiLevel 3.2.0: Menu2, MenuItem, IconMenuItem (via ThemeIcon.item),
// Menu2InputDelegate (onSelect, onBack) 3.0.0; Confirmation, ConfirmationDelegate, pushView, popView,
// loadResource, Timer.Timer 1.0.0.
//
// Unverified until on-device testing: the system pops the Confirmation after
// onResponse() (same as SaveMenu); popView followed by switchToView in one
// handler is applied in that order; hold opens this menu at all (design
// Assumption 2).
class MatchMenuDelegate extends WatchUi.Menu2InputDelegate {
    static const END_HALF_DELAY_MS = 100;   // also used by PausedEndHalf

    private var _controller as MatchController;
    private var _settings as SettingsModel;
    private var _endHalfTimer as Timer.Timer?;
    private var _endMatch as Boolean = false;   // which confirmed action the timer runs

    // Builds and pushes the Match Menu (contract rule 1). Ignored outside
    // Playing, Paused, Halftime (every Break kind) and Shootout. Shootout
    // items (extra-time-and-penalties Req 5.5, 5.6, 5.11, 6.5): Undo kick
    // (sublabel the Shootout Score; false shows "No kicks"), End shootout
    // (pops the menu, then pushes its Confirmation, as rule 3), Settings, Lock.
    static function open(controller as MatchController, settings as SettingsModel) as Void {
        var st = controller.getState();
        var inPeriod = st == MatchState.PLAYING || st == MatchState.PAUSED;
        var so = controller.shootout();
        if (!inPeriod && st != MatchState.HALFTIME && !(st == MatchState.SHOOTOUT && so != null)) {
            return;
        }
        var menu = new WatchUi.Menu2(null);
        if (inPeriod) {
            menu.addItem(ThemeIcon.item(Renderer.endHalfLabel(controller.getPeriod(), settings.numPeriods(), false),
                null, :endHalf, :whistle, Graphics.COLOR_BLACK));
        } else if (st == MatchState.SHOOTOUT && so != null) {
            menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.UndoKick) as String,
                so.score(true) + "-" + so.score(false), :undoKick, :net, Graphics.COLOR_BLACK));
            menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.EndShootout) as String, null, :endSo, :whistle, Theme.BAD));
        } else {
            menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.EndMatch) as String, null, :endMatch, :whistle, Theme.BAD));
        }
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Settings) as String, null, :settings, :gear, Graphics.COLOR_BLACK));
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Lock) as String, null, :lock, :lock, Graphics.COLOR_BLACK));
        var home = controller.homeScore();
        var away = controller.awayScore();
        if (inPeriod && home != null && away != null) {
            menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.UndoGoal) as String,
                home + "-" + away, :undo, :net, Graphics.COLOR_BLACK));
        }
        WatchUi.pushView(menu, new MatchMenuDelegate(controller, settings), WatchUi.SLIDE_UP);
    }

    function initialize(controller as MatchController, settings as SettingsModel) {
        Menu2InputDelegate.initialize();
        _controller = controller;
        _settings = settings;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (_endHalfTimer != null) {
            return;   // a confirmed End Half is about to run
        }
        var id = item.getId();
        if (id == :endHalf || id == :endMatch) {
            _endMatch = id == :endMatch;
            var msg = _endMatch ? WatchUi.loadResource(Rez.Strings.EndMatchConfirm) as String
                : Renderer.endHalfLabel(_controller.getPeriod(), _settings.numPeriods(), true);
            WatchUi.pushView(
                new WatchUi.Confirmation(msg),
                new EndHalfConfirmDelegate(self),
                WatchUi.SLIDE_IMMEDIATE
            );
        } else if (id == :settings) {
            SettingsMenuDelegate.open(_controller, _settings);
        } else if (id == :lock) {
            _controller.setLocked(true);
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        } else if (id == :undo) {
            if (_controller.onUndoGoal()) {
                WatchUi.popView(WatchUi.SLIDE_DOWN);
            } else {
                Toast.info(Rez.Strings.NoGoals, :net);
            }
        } else if (id == :undoKick) {
            if (_controller.onUndoKick()) {
                WatchUi.popView(WatchUi.SLIDE_DOWN);
            } else {
                Toast.info(Rez.Strings.NoKicks, :net);
            }
        } else if (id == :endSo) {
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            EndShootoutConfirmDelegate.confirm(_controller);
        }
    }

    // Back pops the menu (Req 7.6), except while a confirmed End Half is
    // pending: then the menu must stay on top for the timer's single pop.
    function onBack() as Void {
        if (_endHalfTimer == null) {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        }
    }

    // From EndHalfConfirmDelegate on CONFIRM_YES (see "Why End Half is
    // deferred"); also used for End Match.
    function endHalfConfirmed() as Void {
        var t = new Timer.Timer();
        t.start(method(:onEndHalfTimer), END_HALF_DELAY_MS, false);
        _endHalfTimer = t;
    }

    // Menu on top again: pop it, then end the half or the match (contract
    // rule 3).
    function onEndHalfTimer() as Void {
        _endHalfTimer = null;
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (_endMatch) {
            _controller.onEndMatchConfirmed();
        } else {
            _controller.onEndHalfConfirmed();
        }
    }
}

// "End half?" / "End match?" confirmation. CONFIRM_NO does nothing: the
// system pops the dialog and the Match Menu is shown again, Match unchanged
// (Req 7.3, 7.8).
class EndHalfConfirmDelegate extends WatchUi.ConfirmationDelegate {
    private var _menu as MatchMenuDelegate;

    function initialize(menu as MatchMenuDelegate) {
        ConfirmationDelegate.initialize();
        _menu = menu;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            _menu.endHalfConfirmed();
        }
        return true;
    }
}

// "Half time?" button prompt (Req 7.7), titled by Renderer.endText: "Full
// time?" in the last regulation half (bugfix 2.5), "ET half time?" / "End of
// ET?" in the ET Halves (extra-time-and-penalties Req 4.5, 4.6): opened by MatchInputDelegate when the
// button is pressed in Playing and controller.endHalfDue(), also when locked
// (a button press is deliberate). Items: Pause, End Half ("End 1st half").
//   Pause    -> pop the prompt, then onButton() (Playing -> Paused).
//   End Half -> pop the prompt, then onEndHalfConfirmed(). Choosing it here IS
//               the confirmation, so no Confirmation is pushed.
//   Back     -> default Menu2InputDelegate.onBack: pops the prompt only.
// Menu2 onSelect is not a Confirmation (the system pops nothing afterwards), so
// popping and then calling the controller in the same handler follows contract
// rule 3: the top-level DataPage is on top when the router switches views.
// Both items re-check the state, so a stale prompt cannot resume or end
// anything outside Playing.
class HalfPromptDelegate extends WatchUi.Menu2InputDelegate {
    private var _controller as MatchController;

    static function open(controller as MatchController) as Void {
        if (controller.getState() != MatchState.PLAYING) {
            return;
        }
        var menu = new WatchUi.Menu2({:title => Renderer.endText(
            Periods.endKind(controller.getPeriod(), controller.numPeriods()), true)});
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Pause) as String, null, :pause, :pause, Graphics.COLOR_BLACK));
        menu.addItem(ThemeIcon.item(Renderer.endHalfLabel(controller.getPeriod(), controller.numPeriods(), false),
            null, :endHalf, :whistle, Graphics.COLOR_BLACK));
        WatchUi.pushView(menu, new HalfPromptDelegate(controller), WatchUi.SLIDE_UP);
    }

    function initialize(controller as MatchController) {
        Menu2InputDelegate.initialize();
        _controller = controller;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (_controller.getState() != MatchState.PLAYING) {
            return;
        }
        if (id == :pause) {
            _controller.onButton();
        } else if (id == :endHalf) {
            _controller.onEndHalfConfirmed();
        }
    }
}

// Full-Time Decision (extra-time-and-penalties Req 1.1-1.7, 1.9): pushed by
// ViewRouter over the FULL TIME Break screen on entering FULL_TIME, and again
// by FullTimeInputDelegate's button. Title "Extra time?" when ET is offered,
// else "Penalties?". Items: End match (focused first), Extra time (only when
// offered), Penalties. onSelect pops, re-checks FULL_TIME, then calls the
// controller (contract rule 3, as HalfPromptDelegate). Back: default pop.
class FullTimeDecisionDelegate extends WatchUi.Menu2InputDelegate {
    private var _controller as MatchController;

    static function open(c as MatchController) as Void {
        if (c.getState() != MatchState.FULL_TIME) {
            return;
        }
        var et = c.offersExtraTime();
        var menu = new WatchUi.Menu2({:title => WatchUi.loadResource(
            et ? Rez.Strings.ExtraTimePrompt : Rez.Strings.PenaltiesPrompt) as String});
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.EndMatch) as String, null, :endMatch, :whistle, Graphics.COLOR_BLACK));
        if (et) {
            menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.ExtraTime) as String, null, :et, :clock, Graphics.COLOR_BLACK));
        }
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Penalties) as String, null, :pens, :ball, Graphics.COLOR_BLACK));
        WatchUi.pushView(menu, new FullTimeDecisionDelegate(c), WatchUi.SLIDE_UP);
    }

    function initialize(c as MatchController) {
        Menu2InputDelegate.initialize();
        _controller = c;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        var c = _controller;
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (c.getState() != MatchState.FULL_TIME) {
            return;
        }
        if (id == :endMatch) {
            c.onFullTimeEndMatch();
        } else if (id == :et) {
            c.onExtraTimeChosen();
        } else if (id == :pens) {
            c.onPenaltiesChosen();
        }
    }
}

// Holder for bound openers: MatchInputDelegate takes a Method() as Void, and
// a Method needs an object. 12.1 creates one and passes
// method(:openMatchMenu) (DataPage, Paused, Halftime) or method(:openSettings)
// (PreMatch).
class MenuOpener {
    private var _controller as MatchController;
    private var _settings as SettingsModel;

    function initialize(controller as MatchController, settings as SettingsModel) {
        _controller = controller;
        _settings = settings;
    }

    function openMatchMenu() as Void {
        MatchMenuDelegate.open(_controller, _settings);
    }

    function openSettings() as Void {
        SettingsMenuDelegate.open(_controller, _settings);
    }
}
