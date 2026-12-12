package futbol.core.settings

/**
 * Settings_Push messages (design "Settings editing from the phone", Requirement 18).
 *
 * - [SettingsPush]: phone to watch, only the keys the user changed on the Companion since the
 *   last report. [seq] is the epoch ms of the latest edit.
 * - [SettingsReport]: watch to phone, all 8 settings keys. [appliedSeq] is the `seq` of the last
 *   push the watch applied (0 if none).
 *
 * Values are kept raw as decoded (Int, Long beyond 32 bits, Double, String, Boolean or null);
 * `SettingsModel` rejects wrong types and ranges when the push is applied.
 */
data class SettingsPush(val seq: Long, val values: Map<String, Any?>)

data class SettingsReport(val appliedSeq: Long, val values: Map<String, Any?>)
