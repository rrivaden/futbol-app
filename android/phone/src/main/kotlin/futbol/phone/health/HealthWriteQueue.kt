package futbol.phone.health
/**
 * Where the listener (6.2) hands a stored synced Match for its Health Connect write (plan D4 step
 * 7). Fire and forget: the durable fact that a write is owed is the `pending:new` state in the
 * store. The real queue is [HealthConnectWriter] (task 6.3).
 */
fun interface HealthWriteQueue {
    fun enqueue(id: String)
}
/** Used in tests and before [futbol.phone.PhoneApp.onCreate]; the foreground retry writes the pending Match later. */
object NoopHealthWriteQueue : HealthWriteQueue {
    override fun enqueue(id: String) = Unit
}
