package futbol.wear.recovery
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.UUID
/**
 * Match id (phase 5 plan §2, finding 4): a name-based SHA-1 UUID (version 5) of the kickoff
 * `epochMs` the Core journals as its first entry, so a live Save and a recovery after a crash
 * between the outbox write and the journal clear produce the same `<id>.json`.
 */
object MatchIds {
    /** Fixed namespace for futbol Match ids. */
    private val NAMESPACE: UUID = UUID.fromString("6f1d2c3a-8b0e-4f57-9a8e-5c1f0b2d7e41")
    fun fromKickoff(epochMs: Long): String {
        val md = MessageDigest.getInstance("SHA-1")
        md.update(ByteBuffer.allocate(16).putLong(NAMESPACE.mostSignificantBits).putLong(NAMESPACE.leastSignificantBits).array())
        md.update(epochMs.toString().toByteArray(Charsets.US_ASCII))
        val h = md.digest()
        h[6] = ((h[6].toInt() and 0x0f) or 0x50).toByte() // version 5
        h[8] = ((h[8].toInt() and 0x3f) or 0x80).toByte() // IETF variant
        val b = ByteBuffer.wrap(h, 0, 16)
        return UUID(b.long, b.long).toString()
    }
}
