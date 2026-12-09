package futbol.core

/**
 * A [KeyValueStore] value: Int | Long | Bool | Double | Text (design "Ports"). [Long] exists so
 * a stored 64-bit value loads as the default and is never truncated (`4294967326.toInt()` is
 * 30, a valid Half Length).
 */
sealed interface Stored {
    data class Int(val value: kotlin.Int) : Stored
    data class Long(val value: kotlin.Long) : Stored
    data class Bool(val value: Boolean) : Stored
    data class Double(val value: kotlin.Double) : Stored
    data class Text(val value: String) : Stored
}
