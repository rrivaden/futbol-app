package futbol.phone.store
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
/**
 * The file operations [MatchStore] needs, over one flat directory (phase 6 phone plan D2). Names
 * are plain file names built by the store from validated ids; no path separators. The real one is
 * [FileStoreIo]; JVM tests use an in-memory one.
 */
interface StoreIo {
    /** The bytes of [name], or null when it does not exist. */
    @Throws(IOException::class)
    fun readBytes(name: String): ByteArray?
    /** Replaces [name] with [bytes] atomically: a reader sees the old or the new bytes, never a mix. */
    @Throws(IOException::class)
    fun writeAtomic(name: String, bytes: ByteArray)
    /** All file names in the directory. */
    fun list(): List<String>
    /** True when [name] existed and is gone. */
    fun delete(name: String): Boolean
}
/**
 * [StoreIo] over [dir]: write `<name>.tmp` in the same directory, `fd.sync()`, then
 * `Files.move(tmp, name, ATOMIC_MOVE)` (a rename, which replaces an existing file).
 */
class FileStoreIo(private val dir: File) : StoreIo {
    override fun readBytes(name: String): ByteArray? {
        val f = File(dir, name)
        return if (f.isFile) f.readBytes() else null
    }
    override fun writeAtomic(name: String, bytes: ByteArray) {
        if (!dir.isDirectory && !dir.mkdirs()) throw IOException("cannot create store directory")
        val tmp = File(dir, name + TMP_SUFFIX)
        try {
            FileOutputStream(tmp).use { out ->
                out.write(bytes)
                out.flush()
                out.fd.sync()
            }
            Files.move(tmp.toPath(), File(dir, name).toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch (e: IOException) {
            tmp.delete()
            throw e
        }
    }
    override fun list(): List<String> = dir.list()?.toList().orEmpty()
    override fun delete(name: String): Boolean = File(dir, name).delete()
    companion object {
        const val TMP_SUFFIX = ".tmp"
    }
}
