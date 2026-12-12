package futbol.core.settings

import futbol.core.SettingsModel
import futbol.core.TWO_POW_32
import futbol.core.testfakes.Prng

/**
 * Generators and the apply oracle for the Settings_Push properties (9, 10, 11). The oracle is
 * written from design "Settings keys" and "Settings editing from the phone" (apply order, ET cap),
 * independently of [PendingSettings].
 */
internal object SettingsPushGen {
    val KEYS = SettingsPushCodec.PUSH_KEYS

    data class Values(
        val halfLen: Int, val etLen: Int, val knockout: Boolean, val clockDown: Boolean,
        val position: Int, val scoreOn: Boolean, val maxHr: Int?,
    ) {
        fun get(k: String): Any? = when (k) {
            "halfLen" -> halfLen
            "etLen" -> etLen
            "knockout" -> knockout
            "clockDown" -> clockDown
            "position" -> position
            "scoreOn" -> scoreOn
            else -> maxHr
        }
    }

    fun of(m: SettingsModel) = Values(m.halfLength(), m.etLength(), m.knockout(), m.clockDown(), m.position(), m.scoreEnabled(), m.maxHr())

    fun seq(rng: Prng): Long = ((rng.next().toLong() shl 11) + rng.intIn(0, 2047)) % (SettingsPushCodec.SEQ_MAX + 1)

    fun valid(rng: Prng, key: String): Any? = when (key) {
        "halfLen", "etLen" -> rng.intIn(1, 60)
        "position" -> rng.intIn(0, 4)
        "maxHr" -> if (rng.intIn(0, 4) == 0) null else rng.intIn(100, 230)
        else -> rng.bool()
    }

    /** A value [SettingsModel] rejects for [key] whatever the other settings are. */
    fun invalid(rng: Prng, key: String): Any? {
        val isBool = key in setOf("knockout", "clockDown", "scoreOn")
        return when (rng.intIn(0, 5)) {
            0 -> "30"
            1 -> 40.5
            2 -> TWO_POW_32 + 30
            3 -> if (isBool) 1 else rng.bool()
            4 -> if (key == "maxHr") 99 else null
            else -> when (key) {
                "halfLen" -> if (rng.bool()) 0 else 61
                "etLen" -> 0
                "position" -> if (rng.bool()) -1 else 5
                "maxHr" -> 231
                else -> "true"
            }
        }
    }

    /** A random non-empty-or-empty subset of the push keys, each valid or (with [invalid]) sometimes not. */
    fun values(rng: Prng, invalid: Boolean): Map<String, Any?> {
        val out = LinkedHashMap<String, Any?>()
        for (k in KEYS) {
            if (!rng.bool()) continue
            out[k] = if (invalid && rng.intIn(0, 2) == 0) invalid(rng, k) else valid(rng, k)
        }
        return out
    }

    /** Settings after applying [push] on [prev] in the design order, and the ignored keys. */
    fun oracle(prev: Values, push: Map<String, Any?>): Pair<Values, Set<String>> {
        var v = prev
        val ignored = LinkedHashSet<String>()
        for (k in KEYS) {
            if (k !in push) continue
            val x = push[k]
            val next: Values? = when (k) {
                "halfLen" -> (x as? Int)?.takeIf { it in 1..60 }?.let { h -> v.copy(halfLen = h, etLen = minOf(v.etLen, h)) }
                "etLen" -> (x as? Int)?.takeIf { it in 1..v.halfLen }?.let { v.copy(etLen = it) }
                "knockout" -> (x as? Boolean)?.let { v.copy(knockout = it) }
                "clockDown" -> (x as? Boolean)?.let { v.copy(clockDown = it) }
                "position" -> (x as? Int)?.takeIf { it in 0..4 }?.let { v.copy(position = it) }
                "scoreOn" -> (x as? Boolean)?.let { v.copy(scoreOn = it) }
                else -> if (x == null) v.copy(maxHr = null) else (x as? Int)?.takeIf { it in 100..230 }?.let { v.copy(maxHr = it) }
            }
            if (next == null) ignored += k else v = next
        }
        return v to ignored
    }
}
