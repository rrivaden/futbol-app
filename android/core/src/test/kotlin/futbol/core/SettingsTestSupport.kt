package futbol.core

import futbol.core.testfakes.FakeStore

// Shared helpers for the Settings tests (the Garmin tests use MemoryStore.data.put with any
// Monkey C value; here the store holds `Stored`, so test values are mapped first).

/** 2^32: added to a valid Int it gives a Long whose `toInt()` is that valid value. */
const val TWO_POW_32 = 4294967296L

/**
 * Maps a test value to the `Stored` the store would return. Float and Double map to
 * `Stored.Double` (design: `{ "float": x }` maps to `Stored.Double`); null means "absent".
 */
fun storedOf(v: Any?): Stored? =
    when (v) {
        null -> null
        is Int -> Stored.Int(v)
        is Long -> Stored.Long(v)
        is Boolean -> Stored.Bool(v)
        is Float -> Stored.Double(v.toDouble())
        is Double -> Stored.Double(v)
        is String -> Stored.Text(v)
        is Stored -> v
        else -> error("no Stored mapping for $v")
    }

/** Puts [v] under [key] unless it is null (absent). */
fun FakeStore.put(key: String, v: Any?) {
    storedOf(v)?.let { data[key] = it }
}

/** Type and value, for failure messages. */
fun describe(v: Any?): String = if (v == null) "null" else "${v::class.simpleName}($v)"
