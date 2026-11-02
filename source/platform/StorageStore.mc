import Toybox.Application;
import Toybox.Lang;
import Toybox.System;

// KeyValueStore adapter over Application.Storage (API 2.4.0)
// (design: Ports, "KeyValueStore -> StorageStore"; Error Handling, Storage rows).
// Validation of stored values belongs to SettingsModel, not here.
class StorageStore extends KeyValueStore {
    function initialize() {
        KeyValueStore.initialize();
    }

    // null when the key is missing or the read throws (UnexpectedTypeException).
    function getValue(k as String) as Application.PropertyValueType? {
        try {
            return Application.Storage.getValue(k) as Application.PropertyValueType?;
        } catch (e) {
            _logError("getValue " + k + " failed: " + e.getErrorMessage());
            return null;
        }
    }

    // false when the write throws (StorageFullException, UnexpectedTypeException).
    function setValue(k as String, v as Application.PropertyValueType) as Boolean {
        try {
            // Cast: Array/Dictionary element types differ between the two aliases.
            Application.Storage.setValue(k, v as Application.Storage.ValueType);
            return true;
        } catch (e) {
            _logError("setValue " + k + " failed: " + e.getErrorMessage());
            return false;
        }
    }

    private function _logError(msg as String) as Void {
        Log.e("StorageStore", msg);
    }
}
