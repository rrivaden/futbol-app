package futbol.phone.health
/**
 * Where the listener (6.2) hands a stored synced Match for its Health Connect write (plan D4 step
 * 7). Fire and forget: the durable fact that a write is owed is the `pending:new` state in the
 * store. Task 6.3 provides the real queue; none of the batch B tasks edits this file.
 */
fun interface HealthWriteQueue {
    fun enqueue(id: String)
}
/** Used until 6.3 wires the real writer; the foreground retry writes the pending Match later. */
object NoopHealthWriteQueue : HealthWriteQueue {
    override fun enqueue(id: String) = Unit
}
