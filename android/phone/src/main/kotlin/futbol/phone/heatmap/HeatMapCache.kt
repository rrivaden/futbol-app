package futbol.phone.heatmap

import futbol.core.heat.HeatMap
import futbol.core.heat.HeatMapModel
import futbol.core.record.MatchRecord
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Computes [HeatMap.compute] off the main thread, once per record and selection (plan 6.31).
 * The key holds the record itself, so a re-imported Match with the same id but other data is
 * computed again. At most [capacity] models are kept (least recently used first out).
 */
class HeatMapCache(
    private val capacity: Int = 32,
    private val dispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val compute: (MatchRecord, HeatMap.Selection) -> HeatMapModel = HeatMap::compute,
) {
    private data class Key(val id: String, val selection: HeatMap.Selection, val record: MatchRecord)

    private val models = object : LinkedHashMap<Key, HeatMapModel>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Key, HeatMapModel>?) = size > capacity
    }

    /** Number of [compute] calls so far (tests). */
    @Volatile var computed: Int = 0
        private set

    /** The cached model, or null when it was not computed yet. */
    fun peek(record: MatchRecord, selection: HeatMap.Selection): HeatMapModel? =
        synchronized(models) { models[Key(record.id, selection, record)] }

    suspend fun get(record: MatchRecord, selection: HeatMap.Selection): HeatMapModel {
        peek(record, selection)?.let { return it }
        val model = withContext(dispatcher) {
            synchronized(models) { models[Key(record.id, selection, record)] }
                ?: compute(record, selection).also { computed++ }
        }
        synchronized(models) { models[Key(record.id, selection, record)] = model }
        return model
    }

    companion object {
        /** The process-wide cache used by the detail screen. */
        val Shared = HeatMapCache()
    }
}
