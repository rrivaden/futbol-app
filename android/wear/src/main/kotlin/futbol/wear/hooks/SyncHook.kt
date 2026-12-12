package futbol.wear.hooks

/**
 * Outbox re-send triggers owned by MatchService (task 5.11 replaces this stub with DataLayerSync:
 * re-send every unacked record on service start and on each PreMatch display).
 */
class SyncHook(@Suppress("unused") private val host: MatchHost) {
    fun onServiceStart() = Unit
    fun onPreMatchShown() = Unit
}
