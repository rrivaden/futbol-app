package futbol.core.settings

import futbol.core.Logger
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

/**
 * UTF-8 JSON codec of [SettingsPush] and [SettingsReport] (design "Settings editing from the
 * phone", "Validation rules" row "Settings_Push and settings report").
 *
 * Decode checks these rules in order; the first that fails is the result:
 * `size` (at most [MAX_BYTES]), `utf8` (strict), `json` (also a root that is not an object),
 * `schema` (the integer 1), `kind` (`push` or `report`, matching the channel), `seq` or
 * `appliedSeq` (an integer in 0..[SEQ_MAX]), `values` (an object of scalar values; a report must
 * hold all 8 keys).
 *
 * Unknown keys inside `values` are dropped with a D log (`numPeriods` counts as unknown in a push).
 * Unknown top-level keys are ignored. Values are kept raw: an integer literal becomes `Int`, or
 * `Long` beyond 32 bits; a number with a fraction or exponent becomes `Double`; strings,
 * Booleans and null stay as they are. Logs name keys and rules, never values.
 */
object SettingsPushCodec {
    const val MAX_BYTES = 1024
    /** 2100-01-01T00:00:00Z in ms. */
    const val SEQ_MAX = 4_102_444_800_000L
    const val SCHEMA = 1
    private const val TAG = "Settings"

    /** Push keys in the design key order, which is also the apply order. */
    val PUSH_KEYS = listOf("halfLen", "etLen", "knockout", "clockDown", "position", "scoreOn", "maxHr")
    /** Report keys in the design key order. */
    val REPORT_KEYS = listOf("halfLen", "numPeriods", "etLen", "knockout", "clockDown", "position", "scoreOn", "maxHr")

    sealed class Decoded<out T> {
        data class Ok<T>(val msg: T) : Decoded<T>()
        /** [rule] is one of the rule names above. */
        data class Rejected(val rule: String) : Decoded<Nothing>()
    }

    fun encodePush(p: SettingsPush): ByteArray =
        encode("push", "seq", p.seq, PUSH_KEYS.filter { it in p.values }.associateWith { p.values[it] })

    fun encodeReport(r: SettingsReport): ByteArray =
        encode("report", "appliedSeq", r.appliedSeq, REPORT_KEYS.filter { it in r.values }.associateWith { r.values[it] })

    fun decodePush(bytes: ByteArray, log: Logger? = null): Decoded<SettingsPush> =
        when (val d = decode(bytes, "push", "seq", PUSH_KEYS, requireAll = false, log)) {
            is Decoded.Rejected -> d
            is Decoded.Ok -> Decoded.Ok(SettingsPush(d.msg.first, d.msg.second))
        }

    fun decodeReport(bytes: ByteArray, log: Logger? = null): Decoded<SettingsReport> =
        when (val d = decode(bytes, "report", "appliedSeq", REPORT_KEYS, requireAll = true, log)) {
            is Decoded.Rejected -> d
            is Decoded.Ok -> Decoded.Ok(SettingsReport(d.msg.first, d.msg.second))
        }

    private fun encode(kind: String, seqKey: String, seq: Long, values: Map<String, Any?>): ByteArray {
        val v = LinkedHashMap<String, JsonElement>()
        for ((k, x) in values) v[k] = scalar(x)
        val o = JsonObject(
            linkedMapOf(
                "schema" to JsonPrimitive(SCHEMA),
                "kind" to JsonPrimitive(kind),
                seqKey to JsonPrimitive(seq),
                "values" to JsonObject(v),
            ),
        )
        return o.toString().toByteArray(Charsets.UTF_8)
    }

    private fun scalar(x: Any?): JsonElement = when (x) {
        null -> JsonNull
        is Boolean -> JsonPrimitive(x)
        is Number -> JsonPrimitive(x)
        is String -> JsonPrimitive(x)
        else -> throw IllegalArgumentException("not a settings value: ${x::class.simpleName}")
    }

    private fun decode(
        bytes: ByteArray,
        kind: String,
        seqKey: String,
        keys: List<String>,
        requireAll: Boolean,
        log: Logger?,
    ): Decoded<Pair<Long, Map<String, Any?>>> {
        if (bytes.size > MAX_BYTES) return Decoded.Rejected("size")
        val text = decodeUtf8Strict(bytes) ?: return Decoded.Rejected("utf8")
        val root = parseObject(text) ?: return Decoded.Rejected("json")
        if (intLiteral(root["schema"]) != SCHEMA.toLong()) return Decoded.Rejected("schema")
        val k = root["kind"] as? JsonPrimitive
        if (k == null || !k.isString || k.content != kind) return Decoded.Rejected("kind")
        val seq = intLiteral(root[seqKey])
        if (seq == null || seq < 0 || seq > SEQ_MAX) return Decoded.Rejected(seqKey)
        val vo = root["values"] as? JsonObject ?: return Decoded.Rejected("values")
        val out = LinkedHashMap<String, Any?>()
        for ((key, el) in vo) {
            if (key !in keys) {
                log?.d(TAG, "$kind key ignored: $key")
                continue
            }
            out[key] = rawValue(el) ?: return Decoded.Rejected("values")
        }
        if (requireAll && keys.any { it !in out }) return Decoded.Rejected("values")
        return Decoded.Ok(seq to out.mapValues { (_, v) -> if (v === NULL) null else v })
    }

    /** Marks a JSON null while [rawValue] uses Kotlin null for "not a scalar". */
    private val NULL = Any()

    private fun rawValue(el: JsonElement): Any? {
        if (el is JsonNull) return NULL
        if (el is JsonObject || el is JsonArray) return null
        val p = el as JsonPrimitive
        if (p.isString) return p.content
        if (p.content == "true") return true
        if (p.content == "false") return false
        return numberValue(p.content)
    }
}

/** An integer literal (no fraction or exponent) as Int, or Long beyond 32 bits; other numbers as Double. */
internal fun numberValue(content: String): Any {
    if (content.none { it == '.' || it == 'e' || it == 'E' }) {
        val l = content.toLongOrNull()
        if (l != null) return if (l in Int.MIN_VALUE..Int.MAX_VALUE) l.toInt() else l
    }
    return content.toDouble()
}

/** A JSON number written without fraction or exponent that fits a Long, else null. */
internal fun intLiteral(el: JsonElement?): Long? {
    val p = el as? JsonPrimitive ?: return null
    if (p is JsonNull || p.isString || p.content == "true" || p.content == "false") return null
    if (p.content.any { it == '.' || it == 'e' || it == 'E' }) return null
    return p.content.toLongOrNull()
}

/** Strict UTF-8 (malformed or unmappable input is an error), or null. */
internal fun decodeUtf8Strict(bytes: ByteArray): String? =
    try {
        Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString()
    } catch (e: CharacterCodingException) {
        null
    }

/** The parsed root object, or null when the text is not JSON or its root is not an object. */
internal fun parseObject(text: String): JsonObject? =
    try {
        Json.parseToJsonElement(text) as? JsonObject
    } catch (e: Exception) {
        null
    }
