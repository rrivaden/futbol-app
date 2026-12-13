package futbol.phone.store
import java.io.IOException
/**
 * In-memory [StoreIo] for JVM tests (the design's "companion store with an in-memory file system").
 * [failWrites] makes every write throw, as a full disk would.
 */
class MemoryStoreIo : StoreIo {
    val files = LinkedHashMap<String, ByteArray>()
    var failWrites = false
    override fun readBytes(name: String): ByteArray? = files[name]?.copyOf()
    override fun writeAtomic(name: String, bytes: ByteArray) {
        if (failWrites) throw IOException("write failed")
        files[name] = bytes.copyOf()
    }
    override fun list(): List<String> = files.keys.toList()
    override fun delete(name: String): Boolean = files.remove(name) != null
}
