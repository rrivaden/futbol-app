package futbol.phone.settings

import futbol.core.Logger
import futbol.core.SettingsModel
import futbol.core.TimeSource
import futbol.core.settings.SettingsPush
import futbol.core.settings.SettingsPushCodec
import futbol.core.settings.SettingsPushMerge
import futbol.core.settings.SettingsReport
import futbol.phone.store.StoreIo

/**
 * Companion side of Settings_Push (plan D9, Requirement 18).
 *
 * - [edit]: merges the edit into the pending push (`seq` = edit epoch ms), writes
 *   `settings-push.json` atomically, then puts the push item. A Half Length edit that would leave
 *   the ET Length above it also pushes the capped ET Length (the `SettingsModel.setHalfLength` rule).
 *   A push over [SettingsPushCodec.MAX_BYTES] is refused before anything is written or sent (the
 *   watch would reject it); the previous pending push stays, as on iOS.
 * - [onReport]: decodes the watch's report, stores it as `settings-report.json`, and completes the
 *   pending push once `appliedSeq` covers it (file and data item deleted).
 * - [refresh]: the Data Layer report item, when there is one, always wins over the stored report
 *   (finding 10); the stored file is only a fallback. `appliedSeq` is not an ordering key.
 *
 * Shown values: the report's values (or the `SettingsModel` defaults) with the pending values on
 * top. Thread-safe; [refresh] blocks on the Data Layer, so it runs off the main thread.
 */
class SettingsSync(
    private val store: StoreIo,
    private val data: SettingsDataPort,
    private val time: TimeSource,
    private val log: Logger,
) {
    data class State(
        val values: Map<String, Any?>,
        val pending: SettingsPush?,
        val report: SettingsReport?,
        val reachable: Boolean,
    ) {
        /** "Watch not connected" when no watch is reachable. */
        val notConnected: Boolean get() = !reachable
    }

    private val lock = Any()
    private var loaded = false
    private var pending: SettingsPush? = null
    private var report: SettingsReport? = null
    private var reachable = false

    fun state(): State = synchronized(lock) {
        load()
        snapshot()
    }

    /** Reads the report item and reachability from the Data Layer (blocking). */
    fun refresh(): State {
        val item = data.readReport()
        val reach = data.watchReachable()
        synchronized(lock) {
            load()
            reachable = reach
        }
        return if (item != null) onReport(item) else state()
    }

    /** A report from the listener or from `getDataItems`; an invalid one is ignored with a W log. */
    fun onReport(bytes: ByteArray): State = synchronized(lock) {
        load()
        when (val d = SettingsPushCodec.decodeReport(bytes, log)) {
            is SettingsPushCodec.Decoded.Rejected -> log.w(TAG, "report ignored: ${d.rule}")
            is SettingsPushCodec.Decoded.Ok -> {
                report = d.msg
                write(REPORT_FILE, bytes)
                val before = pending
                pending = SettingsPushMerge.afterReport(pending, d.msg.appliedSeq)
                if (before != null && pending == null) {
                    store.delete(PUSH_FILE)
                    data.deletePush()
                    log.i(TAG, "push completed")
                }
            }
        }
        snapshot()
    }

    /** False when [value] is not valid for [key] (nothing changes). */
    fun edit(key: String, value: Any?): Boolean = synchronized(lock) {
        load()
        val shown = shownValues()
        val ok = when (key) {
            SettingsModel.KEY_HALF_LEN -> SettingsModel.validHalfLength(value)
            SettingsModel.KEY_ET_LEN -> SettingsModel.validEtLength(value, shown[SettingsModel.KEY_HALF_LEN] as Int)
            SettingsModel.KEY_POSITION -> SettingsModel.validPosition(value)
            SettingsModel.KEY_MAX_HR -> SettingsModel.validMaxHr(value)
            SettingsModel.KEY_KNOCKOUT, SettingsModel.KEY_CLOCK_DOWN, SettingsModel.KEY_SCORE_ON -> value is Boolean
            else -> false
        }
        if (!ok) {
            log.w(TAG, "edit ignored: $key")
            return false
        }
        val now = time.epochMs()
        var p = SettingsPushMerge.merge(pending, SettingsPushMerge.Edit(key, value, now))
        if (key == SettingsModel.KEY_HALF_LEN && (shown[SettingsModel.KEY_ET_LEN] as Int) > (value as Int)) {
            p = SettingsPushMerge.merge(p, SettingsPushMerge.Edit(SettingsModel.KEY_ET_LEN, value, now))
        }
        // seq strictly increases, so the watch never takes a later edit for an applied one.
        val prev = pending
        if (prev != null && p.seq <= prev.seq) p = SettingsPush(prev.seq + 1, p.values)
        val bytes = SettingsPushCodec.encodePush(p)
        // The watch rejects a push over the limit (rule `size`), so it would stay pending forever.
        if (bytes.size > SettingsPushCodec.MAX_BYTES) {
            log.w(TAG, "push refused: size ${bytes.size}")
            return false
        }
        write(PUSH_FILE, bytes)
        pending = p
        sendPush(bytes, p.seq)
        true
    }

    /** Puts the push item; refuses more than [SettingsPushCodec.MAX_BYTES] (as iOS `sendPush`). */
    fun sendPush(bytes: ByteArray, seq: Long): Boolean {
        if (bytes.size > SettingsPushCodec.MAX_BYTES) {
            log.w(TAG, "push refused: size ${bytes.size}")
            return false
        }
        data.putPush(bytes, seq)
        return true
    }

    private fun snapshot() = State(shownValues(), pending, report, reachable)

    private fun shownValues(): Map<String, Any?> {
        val v = LinkedHashMap(DEFAULTS)
        report?.values?.let { v.putAll(it) }
        pending?.values?.let { v.putAll(it) }
        val half = v[SettingsModel.KEY_HALF_LEN] as? Int ?: SettingsModel.DEFAULT_HALF_LEN
        val et = v[SettingsModel.KEY_ET_LEN] as? Int ?: SettingsModel.DEFAULT_ET_LEN
        v[SettingsModel.KEY_HALF_LEN] = half
        v[SettingsModel.KEY_ET_LEN] = minOf(et, half)
        return v
    }

    private fun load() {
        if (loaded) return
        loaded = true
        read(PUSH_FILE)?.let {
            when (val d = SettingsPushCodec.decodePush(it, log)) {
                is SettingsPushCodec.Decoded.Ok -> pending = d.msg
                is SettingsPushCodec.Decoded.Rejected -> log.w(TAG, "stored push ignored: ${d.rule}")
            }
        }
        read(REPORT_FILE)?.let {
            when (val d = SettingsPushCodec.decodeReport(it, log)) {
                is SettingsPushCodec.Decoded.Ok -> report = d.msg
                is SettingsPushCodec.Decoded.Rejected -> log.w(TAG, "stored report ignored: ${d.rule}")
            }
        }
    }

    private fun read(name: String): ByteArray? = try {
        store.readBytes(name)
    } catch (e: Exception) {
        log.w(TAG, "read failed: $name")
        null
    }

    private fun write(name: String, bytes: ByteArray) {
        try {
            store.writeAtomic(name, bytes)
        } catch (e: Exception) {
            log.w(TAG, "write failed: $name")
        }
    }

    companion object {
        const val DIR = "settings"
        const val PUSH_FILE = "settings-push.json"
        const val REPORT_FILE = "settings-report.json"
        private const val TAG = "SettingsSync"

        /** The `SettingsModel` defaults in the report key order. */
        val DEFAULTS: Map<String, Any?> = linkedMapOf(
            SettingsModel.KEY_HALF_LEN to SettingsModel.DEFAULT_HALF_LEN,
            SettingsModel.KEY_NUM_PERIODS to SettingsModel.DEFAULT_NUM_PERIODS,
            SettingsModel.KEY_ET_LEN to SettingsModel.DEFAULT_ET_LEN,
            SettingsModel.KEY_KNOCKOUT to SettingsModel.DEFAULT_KNOCKOUT,
            SettingsModel.KEY_CLOCK_DOWN to SettingsModel.DEFAULT_CLOCK_DOWN,
            SettingsModel.KEY_POSITION to SettingsModel.DEFAULT_POSITION,
            SettingsModel.KEY_SCORE_ON to SettingsModel.DEFAULT_SCORE_ON,
            SettingsModel.KEY_MAX_HR to SettingsModel.DEFAULT_MAX_HR,
        )
    }
}
