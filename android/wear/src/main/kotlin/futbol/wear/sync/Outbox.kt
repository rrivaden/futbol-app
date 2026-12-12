package futbol.wear.sync

import futbol.core.Logger
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID

/** Durable state of one outbox record (design "Wear components", `Outbox` row). */
enum class OutboxState(val word: String) {
    /** Written by recovery or a live `onRecorderLost()` before the user chooses: never sent, never counted. */
    HELD("held"),
    /** Saved, not yet put on the Data Layer since the last start. */
    PENDING("pending"),
    /** Put on the Data Layer, not yet acked; re-sent by every trigger. */
    SENT("sent"),
    /** The phone refused it: kept, never re-sent, not counted. */
    REJECTED("rejected");

    companion object {
        fun parse(word: String): OutboxState? = entries.firstOrNull { it.word == word }
    }
}

/**
 * The only durable Match_Record copy on Wear (Requirement 9.4, design `Outbox` row and
 * "Android identity, signing and sync retry"). Each record is `<id>.json` (the Match_Record
 * bytes, opaque here) plus `<id>.state` (one state word); `<id>` is the Match id (a UUID, see
 * `recovery/MatchIds`).
 *
 * Every file is written to `<name>.tmp`, flushed with `FileDescriptor.sync()` and renamed over
 * the target, so a crash leaves either the old or the new file, never a torn one. The record is
 * written before its state, so a crash in between leaves a `.json` with no (or an old) `.state`.
 *
 * Reading rules (data is never dropped):
 * - a `.json` with no `.state`, or with an unreadable or unknown state word, counts as `pending`
 *   (logged W), the same rule as an orphan `held` promoted at service start;
 * - a `.state` with no `.json`, a leftover `.tmp` and a name that is not a UUID are not records;
 *   [cleanUp] removes the first two.
 *
 * Not thread-safe; the owner calls it from one thread (main).
 */
class Outbox(
    private val dir: File,
    private val log: Logger,
    /** Test seam: runs after a temp file is synced and before it is renamed (crash injection). */
    internal val beforeRename: (File) -> Unit = {},
) {
    /** Ids already logged with a bad state, so the 1 Hz count does not repeat the line. */
    private val warned = mutableSetOf<String>()

    companion object {
        const val DIR = "outbox"
        private const val TAG = "Outbox"
        private const val JSON = ".json"
        private const val STATE = ".state"
        private const val TMP = ".tmp"

        /** The Match id must be a canonical lowercase UUID; it is also a file name, so nothing else is accepted. */
        fun isValidId(id: String): Boolean =
            id.length == 36 && runCatching { UUID.fromString(id).toString() == id }.getOrDefault(false)
    }

    /**
     * Writes the record for [id] as [state] ([OutboxState.HELD] or [OutboxState.PENDING]).
     * - New id, or an existing `held`/`pending` id: the record is overwritten (idempotent per
     *   Match id). A `held` write never demotes an existing `pending` record (a recovery after a
     *   crash between Save and the journal clear must not undo the Save).
     * - Existing `sent`/`rejected` id: no-op, returns true (the record already left the user's hands).
     * Returns false on a disk error (the Save failure of design "Outbox write at Save").
     */
    fun write(id: String, json: ByteArray, state: OutboxState): Boolean {
        require(state == OutboxState.HELD || state == OutboxState.PENDING) { "write takes held or pending" }
        if (!isValidId(id)) { log.e(TAG, "invalid id"); return false }
        val current = state(id)
        if (current == OutboxState.SENT || current == OutboxState.REJECTED) return true
        val target = if (current == OutboxState.PENDING) OutboxState.PENDING else state
        return try {
            if (!dir.isDirectory && !dir.mkdirs()) throw IOException("cannot create $dir")
            atomicWrite(File(dir, id + JSON), json)
            atomicWrite(File(dir, id + STATE), target.word.toByteArray())
            true
        } catch (e: IOException) {
            log.e(TAG, "write failed: ${e.message}")
            false
        }
    }

    /** Save on a `held` record: `held` → `pending`. True if the record is now `pending` or later. */
    fun promote(id: String): Boolean = when (state(id)) {
        OutboxState.HELD -> setState(id, OutboxState.PENDING)
        OutboxState.PENDING, OutboxState.SENT, OutboxState.REJECTED -> true
        null -> false
    }

    /** Discard: deletes a `held` record. True if no `held` record for [id] remains; other states are kept. */
    fun deleteHeld(id: String): Boolean = when (state(id)) {
        OutboxState.HELD -> delete(id)
        null -> true
        else -> { log.w(TAG, "discard of a saved record ignored"); true }
    }

    /** After a Data Layer put: `pending` → `sent` (`sent` stays). False for `held`, `rejected` or unknown. */
    fun markSent(id: String): Boolean = when (state(id)) {
        OutboxState.PENDING -> setState(id, OutboxState.SENT)
        OutboxState.SENT -> true
        else -> false
    }

    /** `/futbol/reject/<id>`: marks a sent or pending record `rejected`. False for `held` or unknown. */
    fun markRejected(id: String): Boolean = when (state(id)) {
        OutboxState.PENDING, OutboxState.SENT -> setState(id, OutboxState.REJECTED)
        OutboxState.REJECTED -> true
        else -> false
    }

    /** `/futbol/ack/<id>`: the only way a saved record leaves. False for an unknown id or a `held` record. */
    fun ack(id: String): Boolean = when (state(id)) {
        OutboxState.PENDING, OutboxState.SENT, OutboxState.REJECTED -> delete(id)
        else -> false
    }

    /** State of [id], or null when there is no record (no `.json`, or an invalid id). */
    fun state(id: String): OutboxState? {
        if (!isValidId(id)) return null
        if (!File(dir, id + JSON).isFile) return null
        val word = try {
            File(dir, id + STATE).takeIf { it.isFile }?.readText()?.trim()
        } catch (e: IOException) {
            null
        }
        val parsed = word?.let { OutboxState.parse(it) }
        if (parsed == null && warned.add(id)) log.w(TAG, "state of a record missing or unreadable, treated as pending")
        return parsed ?: OutboxState.PENDING
    }

    /** The record bytes, or null when there is none or it cannot be read. */
    fun read(id: String): ByteArray? {
        if (!isValidId(id)) return null
        return try {
            File(dir, id + JSON).takeIf { it.isFile }?.readBytes()
        } catch (e: IOException) {
            log.e(TAG, "read failed: ${e.message}"); null
        }
    }

    /** All record ids with their states, sorted by id. */
    fun list(): List<Pair<String, OutboxState>> =
        (dir.listFiles() ?: emptyArray())
            .asSequence()
            .filter { it.isFile && it.name.endsWith(JSON) }
            .map { it.name.removeSuffix(JSON) }
            .filter { isValidId(it) }
            .sorted()
            .mapNotNull { id -> state(id)?.let { id to it } }
            .toList()

    /** Records the retry rule re-sends: `pending` and `sent`; never `held` or `rejected`. */
    fun toSend(): List<String> =
        list().filter { it.second == OutboxState.PENDING || it.second == OutboxState.SENT }.map { it.first }

    /** Ids still `held` (for the orphan promotion at service start, task 5.9). */
    fun held(): List<String> = list().filter { it.second == OutboxState.HELD }.map { it.first }

    /** "n not synced": `pending` plus `sent` (unacked); `held` and `rejected` are excluded. */
    fun unsyncedCount(): Int = toSend().size

    /** Removes leftover `.tmp` files and `.state` files with no record. */
    fun cleanUp() {
        for (f in dir.listFiles() ?: emptyArray()) {
            val orphanState = f.name.endsWith(STATE) && !File(dir, f.name.removeSuffix(STATE) + JSON).isFile
            if (f.isFile && (f.name.endsWith(TMP) || orphanState)) f.delete()
        }
    }

    private fun setState(id: String, s: OutboxState): Boolean = try {
        atomicWrite(File(dir, id + STATE), s.word.toByteArray())
        true
    } catch (e: IOException) {
        log.e(TAG, "state write failed: ${e.message}"); false
    }

    /** Deletes the record first, so a crash in between leaves an orphan `.state`, not a record. */
    private fun delete(id: String): Boolean {
        val json = File(dir, id + JSON)
        if (json.exists() && !json.delete()) { log.e(TAG, "delete failed"); return false }
        File(dir, id + STATE).delete()
        return true
    }

    private fun atomicWrite(target: File, bytes: ByteArray) {
        val tmp = File(target.parentFile, target.name + TMP)
        FileOutputStream(tmp).use { out ->
            out.write(bytes)
            out.flush()
            out.fd.sync()
        }
        beforeRename(tmp)
        try {
            Files.move(tmp.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch (e: AtomicMoveNotSupportedException) {
            Files.move(tmp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }
}
