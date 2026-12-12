package futbol.wear.journal

import futbol.core.JournalPort
import futbol.core.Logger
import futbol.core.journal.JournalEntry
import futbol.wear.platform.MainThread
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile

/**
 * [JournalPort] over `journal.jsonl` in app-private storage (design "Match_Journal and
 * recovery", phase 5 plan §3 JournalPort row). Each [append] writes one [JournalCodec] line plus
 * `\n` in a single write and calls `FileDescriptor.sync()`; false on any I/O failure (the Core
 * then disables recovery for that Match).
 *
 * [readAll]: no file → empty list. A last line without its `\n` is a torn append (the process
 * died inside the write, so the Core never saw `true`): it is dropped with a W log and the file
 * is truncated to the last complete line, so later appends start on a clean line. Any complete
 * line that does not decode makes the whole journal unreadable → null (the Core discards it).
 * [clear] deletes the file.
 *
 * [onKickoff] runs before the kickoff entry (the one carrying `epochMs`) is appended; the Wear
 * ports use it to reset the sample log for the new Match.
 */
class FileJournal(
    dir: File,
    private val log: Logger,
    private val onKickoff: () -> Unit = {},
) : JournalPort {
    val file = File(dir, FILE_NAME)

    override fun append(entry: JournalEntry): Boolean {
        MainThread.check("JournalPort.append")
        if (entry.epochMs != null) onKickoff()
        val bytes = (JournalCodec.encode(entry) + "\n").toByteArray(Charsets.UTF_8)
        return try {
            FileOutputStream(file, true).use { out ->
                out.write(bytes)
                out.flush()
                out.fd.sync()
            }
            true
        } catch (e: IOException) {
            log.e(TAG, "append failed: ${e.javaClass.simpleName}: ${e.message}")
            false
        } catch (e: SecurityException) {
            log.e(TAG, "append failed: ${e.javaClass.simpleName}")
            false
        }
    }

    override fun readAll(): List<JournalEntry>? {
        MainThread.check("JournalPort.readAll")
        if (!file.exists()) return emptyList()
        val bytes = try {
            file.readBytes()
        } catch (e: IOException) {
            log.e(TAG, "unreadable: ${e.javaClass.simpleName}: ${e.message}")
            return null
        }
        val lastNl = bytes.lastIndexOf('\n'.code.toByte())
        val complete = lastNl + 1
        if (complete < bytes.size) {
            log.w(TAG, "torn last line dropped (${bytes.size - complete} bytes)")
            truncate(complete.toLong())
        }
        if (complete == 0) return emptyList()
        val text = String(bytes, 0, complete, Charsets.UTF_8)
        val out = ArrayList<JournalEntry>()
        var lineNo = 0
        for (line in text.split('\n')) {
            if (line.isEmpty()) continue
            lineNo++
            try {
                out += JournalCodec.decode(line)
            } catch (e: JournalCodecException) {
                log.e(TAG, "line $lineNo unreadable: ${e.message}")
                return null
            }
        }
        return out
    }

    override fun clear() {
        MainThread.check("JournalPort.clear")
        if (file.exists() && !file.delete()) log.w(TAG, "clear: delete failed")
    }

    private fun truncate(len: Long) {
        try {
            RandomAccessFile(file, "rw").use { raf ->
                raf.setLength(len)
                raf.fd.sync()
            }
        } catch (e: IOException) {
            log.w(TAG, "truncate failed: ${e.javaClass.simpleName}")
        }
    }

    companion object {
        const val FILE_NAME = "journal.jsonl"
        private const val TAG = "FileJournal"
    }
}
