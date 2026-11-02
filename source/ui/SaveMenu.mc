import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

// Save / Discard / Resume menu shown in SAVE_MENU (design: "Views and
// delegates" SaveMenu row, state diagram SaveMenu/DiscardConfirm, Error
// Handling save()/discard() rows; Req 6.4-6.8).
//
//   Save    -> controller.onSaveChosen(); toast "Saved", or "Save failed"
//              (state stays SAVE_MENU, the menu stays open for a retry).
//   Discard -> Confirmation("Discard match?"): YES -> onDiscardConfirmed(),
//              toast "Discard failed" on false; NO -> back to this menu.
//   Resume  -> controller.onResumeChosen() (no toast). The controller picks
//              the target from its end reason (STOPPED, FINISHED,
//              ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT -> back to the Shootout
//              with every Kick kept), so this file does not switch on it.
//   Back    -> nothing: SAVE_MENU can only be left by one of the three choices.
//
// This file never picks the next screen. A successful choice changes the
// controller state, the controller fires its state-change callback, and the
// ViewRouter (task 12.1) switches views.
//
// View-stack contract with the ViewRouter (12.1 MUST follow it):
//   1. Entering SAVE_MENU: the router calls SaveMenuDelegate.open(controller),
//      which PUSHES the menu on top of the Summary view. Stack: [Summary, Menu].
//      (Pushed, not switched, so that if the onBack override does not hold on
//      the device, back lands on Summary rather than exiting the app.)
//   2. Leaving SAVE_MENU (to PRE_MATCH after Save/Discard, to PLAYING after
//      Resume): the router first popView()s the menu, then switchToView()s the
//      new top-level view. Stack: [PreMatch] or [DataPage]. Every exit from
//      SAVE_MENU starts in this file with the menu on top of the stack, so the
//      router can always pop exactly one view.
//   3. After onSaveChosen() returns, this file pushes the toast. The router has
//      already run (synchronously, inside onSaveChosen), so the toast lands on
//      top of PreMatch ([PreMatch, Toast]) and pops itself back to PreMatch.
//      On failure there is no state change and the toast covers the menu.
//   The router must not push anything else on the SAVE_MENU exit path.
//
// Discard is deferred: the system pops a Confirmation itself after
// onResponse() returns. If the controller (and so the router's pop + switch)
// ran inside onResponse, the router would pop the Confirmation instead of the
// menu, and the system's own pop would then remove the new top-level view.
// So onResponse(YES) only starts a short one-shot timer; the timer callback
// runs on a later event, with the Confirmation gone and the menu back on top,
// and then follows exactly the Save path (rule 2 and 3 above).
//
// APIs at minApiLevel 3.2.0: Menu2, MenuItem, IconMenuItem, Menu2InputDelegate (onSelect,
// onBack) 3.0.0; Confirmation, ConfirmationDelegate, pushView, loadResource,
// Timer.Timer 1.0.0.
//
// Unverified until on-device testing:
//   - Overriding Menu2InputDelegate.onBack keeps the menu open on swipe-right
//     (design "Assumptions" 7). Design fallback, not built: re-push the menu from
//     onHide while the state is still SAVE_MENU (needs a Menu2 subclass here).
//   - The system pops the Confirmation after onResponse() (documented
//     behaviour of other Connect IQ apps, not stated in the API reference).
//   - popView + switchToView + pushView issued in one event handler are applied
//     in that order.
class SaveMenuDelegate extends WatchUi.Menu2InputDelegate {
    // Delay before acting on a confirmed Discard; long enough to be a separate
    // event after the Confirmation is popped, short enough to be unnoticed.
    const DISCARD_DELAY_MS = 100;

    private var _controller as MatchController;
    private var _discardTimer as Timer.Timer?;

    // Builds and pushes the menu (contract rule 1). Called by the ViewRouter.
    static function open(controller as MatchController) as Void {
        var menu = new WatchUi.Menu2(null);
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Save) as String, null, :save, :check, Theme.ACCENT));
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Discard) as String, null, :discard, :cross, Theme.BAD));
        menu.addItem(ThemeIcon.item(WatchUi.loadResource(Rez.Strings.Resume) as String, null, :resume, :play, Theme.ACCENT));
        WatchUi.pushView(menu, new SaveMenuDelegate(controller), WatchUi.SLIDE_UP);
    }

    function initialize(controller as MatchController) {
        Menu2InputDelegate.initialize();
        _controller = controller;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (_discardTimer != null) {
            // A confirmed Discard is about to run; ignore further choices.
            return;
        }
        var id = item.getId();
        if (id == :save) {
            if (_controller.onSaveChosen()) {
                Toast.ok(Rez.Strings.Saved);
            } else {
                Toast.error(Rez.Strings.SaveFailed);
            }
        } else if (id == :discard) {
            WatchUi.pushView(
                new WatchUi.Confirmation(WatchUi.loadResource(Rez.Strings.DiscardConfirm) as String),
                new DiscardConfirmDelegate(self),
                WatchUi.SLIDE_IMMEDIATE
            );
        } else if (id == :resume) {
            _controller.onResumeChosen();
        }
    }

    // Swipe right / back: stay in the menu (Req 6.4-6.6: only the three choices
    // leave SAVE_MENU; Req 7.6: back never stops or discards the Session).
    function onBack() as Void {
    }

    // From DiscardConfirmDelegate on CONFIRM_YES (see "Discard is deferred").
    function discardConfirmed() as Void {
        var t = new Timer.Timer();
        t.start(method(:onDiscardTimer), DISCARD_DELAY_MS, false);
        _discardTimer = t;
    }

    function onDiscardTimer() as Void {
        _discardTimer = null;
        if (!_controller.onDiscardConfirmed()) {
            Toast.error(Rez.Strings.DiscardFailed);
        }
    }
}

// Discard confirmation. CONFIRM_NO does nothing: the system pops the dialog
// and the menu is shown again (Req 6.6 "Cancel SHALL return to the options").
class DiscardConfirmDelegate extends WatchUi.ConfirmationDelegate {
    private var _menu as SaveMenuDelegate;

    function initialize(menu as SaveMenuDelegate) {
        ConfirmationDelegate.initialize();
        _menu = menu;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            _menu.discardConfirmed();
        }
        return true;
    }
}
