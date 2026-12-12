package futbol.wear.health
import androidx.health.services.client.data.DataType
/**
 * Fake Health Services `ExerciseClient` wrapper: suspend checks run [capabilities]/[tracked];
 * fire-and-forget calls are recorded and complete through [complete] (or at once with
 * [autoOk]), so a test decides when and how each call ends.
 */
class FakeGateway : ExerciseGateway {
    var capabilities: suspend () -> Set<DataType<*, *>> = { emptySet() }
    var tracked: suspend () -> Tracked = { Tracked.NONE }
    var configureError: Throwable? = null
    var autoOk = true
    var capabilityCalls = 0
    var trackedCalls = 0
    val calls = mutableListOf<String>()
    val pending = mutableListOf<Pair<String, (Throwable?) -> Unit>>()
    var configured: Pair<Set<DataType<*, *>>, Boolean>? = null
    override var onEnded: ((endReason: Int) -> Unit)? = null
    override suspend fun soccerCapabilities(): Set<DataType<*, *>> { capabilityCalls++; return capabilities() }
    override suspend fun trackedStatus(): Tracked { trackedCalls++; return tracked() }
    override fun configure(types: Set<DataType<*, *>>, gps: Boolean) {
        configureError?.let { throw it }
        configured = types to gps
    }
    private fun call(name: String, done: (Throwable?) -> Unit) {
        calls += name
        if (autoOk) done(null) else pending += name to done
    }
    override fun start(done: (Throwable?) -> Unit) = call("start", done)
    override fun pause(done: (Throwable?) -> Unit) = call("pause", done)
    override fun resume(done: (Throwable?) -> Unit) = call("resume", done)
    override fun markLap(done: (Throwable?) -> Unit) = call("lap", done)
    override fun end(done: (Throwable?) -> Unit) = call("end", done)
    override fun attach() { calls += "attach" }
    /** Completes the oldest pending [name] call with [error] (null = success). */
    fun complete(name: String, error: Throwable? = null) {
        val i = pending.indexOfFirst { it.first == name }
        check(i >= 0) { "no pending $name" }
        pending.removeAt(i).second(error)
    }
    /** The platform reports the exercise ended (the update callback). */
    fun platformEnds(reason: Int) = onEnded!!.invoke(reason)
}
