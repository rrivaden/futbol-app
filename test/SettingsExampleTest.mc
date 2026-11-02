import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module SettingsExampleTests {
    // Example tests for SettingsModel (task 4.7). Validates: Requirements 4.1, 8.3.
    // Supersedes the former SettingsModelSanityTest.mc (rejection and round-trip
    // behaviour is covered by the Settings*PropertyTest.mc files).

    (:test)
    module SettingsExampleUtil {
        // Logs label on failure; returns cond.
        function check(logger as Test.Logger, label as String, cond as Boolean) as Boolean {
            if (!cond) {
                logger.error(label);
            }
            return cond;
        }

        // A loaded model on an empty store whose writes all fail.
        function failingModel(store as MemoryStore) as SettingsModel {
            var s = new SettingsModel(store);
            s.load();
            store.failWrites = true;
            return s;
        }

        // Common post-conditions of a failed write: flag set, one write attempted,
        // nothing stored.
        function checkFailedWrite(logger as Test.Logger, s as SettingsModel, store as MemoryStore,
                                  key as String) as Boolean {
            var ok = check(logger, key + ": lastWriteFailed() should be true", s.lastWriteFailed());
            ok = check(logger, key + ": expected 1 write attempt, got " + store.writeCount,
                       store.writeCount == 1) && ok;
            ok = check(logger, key + ": failed write must not store a value",
                       !store.data.hasKey(key)) && ok;
            return ok;
        }
    }

    // Empty store: every setting is its default and no write has failed (Req 4.1).
    (:test)
    function settingsExampleEmptyStoreDefaults(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = new SettingsModel(store);
        s.load();
        var ok = SettingsExampleUtil.check(logger, "halfLength " + s.halfLength() + " != 45", s.halfLength() == 45);
        ok = SettingsExampleUtil.check(logger, "numPeriods " + s.numPeriods() + " != 2", s.numPeriods() == 2) && ok;
        ok = SettingsExampleUtil.check(logger, "position " + s.position() + " != 0", s.position() == 0) && ok;
        ok = SettingsExampleUtil.check(logger, "scoreEnabled should default to true", s.scoreEnabled()) && ok;
        ok = SettingsExampleUtil.check(logger, "reminderDismissed should default to false", !s.reminderDismissed()) && ok;
        ok = SettingsExampleUtil.check(logger, "clockDown should default to true", s.clockDown()) && ok;
        ok = SettingsExampleUtil.check(logger, "etLength " + s.etLength() + " != 15", s.etLength() == 15) && ok;
        ok = SettingsExampleUtil.check(logger, "knockout should default to false", !s.knockout()) && ok;
        ok = SettingsExampleUtil.check(logger, "lastWriteFailed should start false", !s.lastWriteFailed()) && ok;
        ok = SettingsExampleUtil.check(logger, "load() must not write", store.writeCount == 0) && ok;
        return ok;
    }

    // Req 8.3: a failed store write still applies the half length for this run.
    (:test)
    function settingsExampleHalfLengthWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        var ok = SettingsExampleUtil.check(logger, "setHalfLength(20) should return true", s.setHalfLength(20));
        ok = SettingsExampleUtil.check(logger, "halfLength " + s.halfLength() + " != 20", s.halfLength() == 20) && ok;
        return SettingsExampleUtil.checkFailedWrite(logger, s, store, "halfLen") && ok;
    }

    (:test)
    function settingsExampleNumPeriodsWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        var ok = SettingsExampleUtil.check(logger, "setNumPeriods(4, 1) should return true", s.setNumPeriods(4, 1));
        ok = SettingsExampleUtil.check(logger, "numPeriods " + s.numPeriods() + " != 4", s.numPeriods() == 4) && ok;
        return SettingsExampleUtil.checkFailedWrite(logger, s, store, "numPeriods") && ok;
    }

    (:test)
    function settingsExamplePositionWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        var ok = SettingsExampleUtil.check(logger, "setPosition(3) should return true", s.setPosition(3));
        ok = SettingsExampleUtil.check(logger, "position " + s.position() + " != 3", s.position() == 3) && ok;
        return SettingsExampleUtil.checkFailedWrite(logger, s, store, "position") && ok;
    }

    (:test)
    function settingsExampleScoreEnabledWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        var ok = SettingsExampleUtil.check(logger, "setScoreEnabled(false) should return true", s.setScoreEnabled(false));
        ok = SettingsExampleUtil.check(logger, "scoreEnabled should be false", !s.scoreEnabled()) && ok;
        return SettingsExampleUtil.checkFailedWrite(logger, s, store, "scoreOn") && ok;
    }

    (:test)
    function settingsExampleDismissReminderWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        s.dismissReminder();
        var ok = SettingsExampleUtil.check(logger, "reminderDismissed should be true", s.reminderDismissed());
        return SettingsExampleUtil.checkFailedWrite(logger, s, store, "remindOff") && ok;
    }

    (:test)
    function settingsExampleClockDownWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        var ok = SettingsExampleUtil.check(logger, "setClockDown(true) should return true", s.setClockDown(true));
        ok = SettingsExampleUtil.check(logger, "clockDown should be true", s.clockDown()) && ok;
        return SettingsExampleUtil.checkFailedWrite(logger, s, store, "clockDown") && ok;
    }
    // The flag reflects the most recent write: a later successful write (of any
    // setting) clears it.
    (:test)
    function settingsExampleSuccessClearsWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = SettingsExampleUtil.failingModel(store);
        s.setHalfLength(10);
        var ok = SettingsExampleUtil.check(logger, "flag should be set after failed write", s.lastWriteFailed());
        store.failWrites = false;
        ok = SettingsExampleUtil.check(logger, "setPosition(2) should return true", s.setPosition(2)) && ok;
        ok = SettingsExampleUtil.check(logger, "successful write should clear the flag", !s.lastWriteFailed()) && ok;
        ok = SettingsExampleUtil.check(logger, "position should be stored", (store.data.get("position") as Object?) == 2) && ok;
        return ok;
    }

    // After failed writes, a fresh load gives the previously stored values, not the
    // in-memory ones.
    (:test)
    function settingsExampleReloadAfterFailedWrite(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        var s = new SettingsModel(store);
        s.load();
        var ok = s.setHalfLength(30) && s.setNumPeriods(3, 1) && s.setPosition(1) && s.setScoreEnabled(false);
        ok = SettingsExampleUtil.check(logger, "seeding writes should succeed", ok && !s.lastWriteFailed());

        store.failWrites = true;
        s.setHalfLength(10);
        s.setNumPeriods(4, 1);
        s.setPosition(4);
        s.setScoreEnabled(true);
        s.dismissReminder();
        ok = SettingsExampleUtil.check(logger, "in-memory values should apply",
            s.halfLength() == 10 && s.numPeriods() == 4 && s.position() == 4
            && s.scoreEnabled() && s.reminderDismissed()) && ok;

        var r = new SettingsModel(store);
        r.load();
        ok = SettingsExampleUtil.check(logger, "reload halfLength " + r.halfLength() + " != 30", r.halfLength() == 30) && ok;
        ok = SettingsExampleUtil.check(logger, "reload numPeriods " + r.numPeriods() + " != 3", r.numPeriods() == 3) && ok;
        ok = SettingsExampleUtil.check(logger, "reload position " + r.position() + " != 1", r.position() == 1) && ok;
        ok = SettingsExampleUtil.check(logger, "reload scoreEnabled should be false", !r.scoreEnabled()) && ok;
        ok = SettingsExampleUtil.check(logger, "reload reminderDismissed should be false (never stored)",
            !r.reminderDismissed()) && ok;
        ok = SettingsExampleUtil.check(logger, "fresh model should not report a failed write",
            !r.lastWriteFailed()) && ok;
        return ok;
    }
}
