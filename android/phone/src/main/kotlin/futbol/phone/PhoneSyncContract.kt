package futbol.phone
/**
 * The phone's copy of the watch ↔ phone Data Layer contract (plan D3). `:phone` cannot depend on
 * `:wear`, so the values of `futbol.wear.sync.SyncContract` (and of `futbol.wear.sync.WatchContract`,
 * task 6.29) are repeated here; `SyncContractTest` reads the Wear sources and fails the phone build
 * when a value differs.
 */
object PhoneSyncContract {
    // futbol.wear.sync.SyncContract (Match_Record sync).
    const val MATCH_PREFIX = "/futbol/match/"
    const val ACK_PREFIX = "/futbol/ack/"
    const val REJECT_PREFIX = "/futbol/reject/"
    const val CAPABILITY_PHONE = "futbol_phone"
    const val KEY_RECORD = "record"
    const val KEY_SIZE = "size"
    const val KEY_SHA256 = "sha256"
    const val KEY_SENT_AT = "sentAtMs"
    const val MAX_PAYLOAD_BYTES = 1024
    const val MAX_REASON_CHARS = 200
    /** Largest Match_Record the phone accepts (S5, design "Android_Companion"). */
    const val MAX_RECORD_BYTES = 4 * 1024 * 1024
    // futbol.wear.sync.WatchContract (settings push and live view, task 6.29; plan D9, D10).
    const val CAPABILITY_WATCH = "futbol_watch"
    const val SETTINGS_PUSH_PATH = "/futbol/settings/push"
    const val SETTINGS_REPORT_PATH = "/futbol/settings/report"
    const val KEY_SETTINGS_JSON = "json"
    const val KEY_SETTINGS_SEQ = "seq"
    const val LIVE_OPEN_PATH = "/futbol/live/open"
    const val LIVE_CLOSE_PATH = "/futbol/live/close"
    const val LIVE_STATUS_PATH = "/futbol/live/status"
    fun matchPath(id: String) = MATCH_PREFIX + id
    fun ackPath(id: String) = ACK_PREFIX + id
    fun rejectPath(id: String) = REJECT_PREFIX + id
}
