import Toybox.Application;
import Toybox.Lang;
import Toybox.Test;

// Simulator tests for the platform adapters StorageStore and SystemTime (task 10.1).
// One module per file keeps this file to a single member of the globals module.
(:test)
module StorageStoreTests {
    const KEY = "test_storage_store_rt";

    // setValue then getValue returns the same value (Req 8.3, 11.2 persistence path).
    (:test)
    function storageStoreRoundTrip(logger as Test.Logger) as Boolean {
        var store = new StorageStore();
        var ok = store.setValue(KEY, 42) && (store.getValue(KEY) as Object?) == 42
            && store.setValue(KEY, true) && (store.getValue(KEY) as Boolean?) == true;
        Application.Storage.deleteValue(KEY);
        if (!ok) {
            logger.error("round trip failed");
        }
        return ok && store.getValue(KEY) == null;
    }

    (:test)
    function systemTimeIsMonotonic(logger as Test.Logger) as Boolean {
        var t = new SystemTime();
        var a = t.nowMs();
        var b = t.nowMs();
        return b >= a;
    }
}
