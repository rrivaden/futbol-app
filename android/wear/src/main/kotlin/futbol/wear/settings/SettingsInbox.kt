package futbol.wear.settings
import futbol.core.Logger
import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.core.settings.PendingSettings
import futbol.core.settings.SettingsPush
import futbol.core.settings.SettingsPushCodec
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.File
import java.io.FileOutputStream
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
/** The fakeable Data Layer surface of [SettingsInbox]: the `/futbol/settings/report` put. */
interface SettingsPort {
    fun reportPut(bytes: ByteArray, appliedSeq: Long)
}
/**
 * `filesDir/settings-pending.json`: `{"appliedSeq": N, "push": <push JSON or null>}`, written to a
 * `.tmp` file, synced and renamed over the target, so a process kill keeps the last state. A
 * missing or unreadable file reads as nothing pending and `appliedSeq` 0.
 */
class PendingStore(private val file: File, private val log: Logger) {
    data class State(val push: SettingsPush?, val appliedSeq: Long)
    fun read(): State {
        if (!file.isFile) return State(null, 0)
        return try {
            val o = Json.parseToJsonElement(file.readText(Charsets.UTF_8)) as JsonObject
            val seq = (o["appliedSeq"] as JsonPrimitive).longOrNull ?: 0
            val p = o["push"]
            val push = if (p == null || p is JsonNull) null else {
                when (val d = SettingsPushCodec.decodePush(p.toString().toByteArray(Charsets.UTF_8))) {
                    is SettingsPushCodec.Decoded.Ok -> d.msg
                    is SettingsPushCodec.Decoded.Rejected -> null
                }
            }
            State(push, seq)
        } catch (e: Exception) {
            log.w(TAG, "pending file unreadable: ${e.javaClass.simpleName}")
            State(null, 0)
        }
    }
    fun write(s: State): Boolean {
        val push: JsonElement = s.push?.let { Json.parseToJsonElement(String(SettingsPushCodec.encodePush(it), Charsets.UTF_8)) } ?: JsonNull
        val text = JsonObject(linkedMapOf("appliedSeq" to JsonPrimitive(s.appliedSeq), "push" to push)).toString()
        return try {
            file.parentFile?.mkdirs()
            val tmp = File(file.parentFile, file.name + ".tmp")
            FileOutputStream(tmp).use { out ->
                out.write(text.toByteArray(Charsets.UTF_8))
                out.flush()
                out.fd.sync()
            }
            try {
                Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
            } catch (_: AtomicMoveNotSupportedException) {
                Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
            true
        } catch (e: Exception) {
            log.w(TAG, "pending file not written: ${e.javaClass.simpleName}")
            false
        }
    }
    companion object {
        const val FILE = "settings-pending.json"
        private const val TAG = "SettingsInbox"
    }
}
/**
 * Watch side of Settings_Push (design "Settings editing from the phone", watch side; Requirements
 * 18.3 to 18.6). The decisions are the Core's [PendingSettings]; this class persists them in
 * [store], applies the push only when idle ([state] PreMatch and [journalEmpty]) and sends a report
 * after every change and on [reportNow]. Main thread only.
 */
class SettingsInbox(
    private val store: PendingStore,
    private val port: SettingsPort,
    private val settings: SettingsModel,
    private val state: () -> MatchState.Id,
    private val journalEmpty: () -> Boolean,
    private val log: Logger,
    /** Called after a push was applied (MatchService re-publishes the screen). */
    private val onApplied: () -> Unit = {},
) {
    private val pending: PendingSettings = store.read().let { PendingSettings(log, it.push, it.appliedSeq) }
    fun pending(): SettingsPush? = pending.pending()
    fun appliedSeq(): Long = pending.appliedSeq()
    /** A pushed item's `json` bytes. True when the push was kept (and maybe applied). */
    fun onPush(bytes: ByteArray): Boolean {
        val p = when (val d = SettingsPushCodec.decodePush(bytes, log)) {
            is SettingsPushCodec.Decoded.Rejected -> {
                log.w(TAG, "push rejected: ${d.rule}")
                return false
            }
            is SettingsPushCodec.Decoded.Ok -> d.msg
        }
        if (!pending.onPush(p)) {
            log.d(TAG, "push ignored: stale seq")
            return false
        }
        persist()
        applyPending()
        return true
    }
    /** Applies the pending push when idle, then persists and reports. True when it applied. */
    fun applyPending(): Boolean {
        val applied = pending.apply(settings, state(), journalEmpty()) ?: return false
        if (settings.lastWriteFailed()) log.w(TAG, "applied settings not saved")
        persist()
        send(SettingsPushCodec.encodeReport(applied.report), applied.appliedSeq)
        log.i(TAG, "push applied, seq ${applied.appliedSeq}, ignored ${applied.ignored.size}")
        onApplied()
        return true
    }
    /** The user changed [key] on the watch: the watch value wins for that key. */
    fun onWatchChange(key: String) {
        val before = pending.pending()
        pending.onWatchChange(key)
        if (pending.pending() != before) persist()
        reportNow()
    }
    fun reportNow() {
        val seq = pending.appliedSeq()
        send(SettingsPushCodec.encodeReport(PendingSettings.report(settings, seq)), seq)
    }
    private fun persist() {
        store.write(PendingStore.State(pending.pending(), pending.appliedSeq()))
    }
    private fun send(bytes: ByteArray, seq: Long) {
        try {
            port.reportPut(bytes, seq)
        } catch (e: RuntimeException) {
            log.w(TAG, "report not sent: ${e.javaClass.simpleName}")
        }
    }
    companion object {
        private const val TAG = "SettingsInbox"
        /**
         * The receive path while no [SettingsInbox] is active (MatchService not running): the push
         * is validated and kept in [store] only; MatchService applies it at its next start.
         */
        fun storeOnly(bytes: ByteArray, store: PendingStore, log: Logger): Boolean {
            val p = when (val d = SettingsPushCodec.decodePush(bytes, log)) {
                is SettingsPushCodec.Decoded.Rejected -> {
                    log.w(TAG, "push rejected: ${d.rule}")
                    return false
                }
                is SettingsPushCodec.Decoded.Ok -> d.msg
            }
            val s = store.read()
            val ps = PendingSettings(log, s.push, s.appliedSeq)
            if (!ps.onPush(p)) {
                log.d(TAG, "push ignored: stale seq")
                return false
            }
            return store.write(PendingStore.State(ps.pending(), ps.appliedSeq()))
        }
    }
}
