package futbol.wear.sync
/**
 * Settings_Push and live-view contract on the Data Layer (design "Companion extensions (decision
 * 3 C)", task 6.29). The one place for these paths and keys on the Wear side; the phone's
 * `PhoneSyncContract` repeats them and its `SyncContractTest` reads this file as text, so every
 * value must stay a `const val NAME = "value"` line.
 *
 * - Phone → watch: data item [SETTINGS_PUSH_PATH], DataMap [KEY_JSON] = push JSON bytes
 *   (`SettingsPushCodec`), [KEY_SEQ] = Long push `seq`; put with `setUrgent()`.
 * - Watch → phone: data item [SETTINGS_REPORT_PATH], DataMap [KEY_JSON] = report JSON bytes,
 *   [KEY_SEQ] = Long `appliedSeq`; put with `setUrgent()`.
 * - Phone → watch messages [LIVE_OPEN] (lease open or keepalive) and [LIVE_CLOSE], empty payload;
 *   watch → phone message [LIVE_STATUS] with the Live_Status JSON bytes, to reachable
 *   `futbol_phone` nodes.
 * - Capability: the watch declares [CAPABILITY_WATCH] (`res/values/wear.xml`).
 */
object WatchContract {
    const val SETTINGS_PREFIX = "/futbol/settings/"
    const val SETTINGS_PUSH_PATH = "/futbol/settings/push"
    const val SETTINGS_REPORT_PATH = "/futbol/settings/report"
    const val KEY_JSON = "json"
    const val KEY_SEQ = "seq"
    const val LIVE_PREFIX = "/futbol/live/"
    const val LIVE_OPEN = "/futbol/live/open"
    const val LIVE_CLOSE = "/futbol/live/close"
    const val LIVE_STATUS = "/futbol/live/status"
    const val CAPABILITY_WATCH = "futbol_watch"
}
