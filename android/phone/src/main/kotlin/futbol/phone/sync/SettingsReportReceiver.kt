package futbol.phone.sync

import futbol.core.Logger
import futbol.phone.settings.SettingsSync

/**
 * Handles a `/futbol/settings/report` data item from [PhoneListenerService] (plan D9, task 6.30):
 * the `json` bytes go to [SettingsSync.onReport], which decodes, stores `settings-report.json` and
 * completes the pending push. An item without `json` bytes is ignored with a W log.
 */
object SettingsReportReceiver {
    private const val TAG = "SettingsReport"

    fun receive(bytes: ByteArray?, sync: SettingsSync, log: Logger) {
        if (bytes == null) {
            log.w(TAG, "report ignored: no json")
            return
        }
        sync.onReport(bytes)
    }
}
