package futbol.core.record

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/**
 * Plain UTF-8 JSON encode and decode of a [MatchRecord] (docs/match-record.md "Encoding").
 * Encode writes the keys in the stable order of [MatchRecord] and omits null optional keys.
 * Decode first runs [MatchRecordValidator] over the bytes and the parsed tree (rules 1..41,
 * first failure wins); only a valid record is decoded into the typed model, with unknown keys
 * ignored and a null optional key read as absent.
 */
object MatchRecordCodec {
    sealed class Decoded {
        data class Ok(val record: MatchRecord) : Decoded()
        /** [rule] is the stable rule name of docs/match-record.md. */
        data class Rejected(val rule: String) : Decoded()
    }

    internal val json = Json {
        encodeDefaults = true
        explicitNulls = false
        ignoreUnknownKeys = true
    }

    fun encodeToString(r: MatchRecord): String = json.encodeToString(MatchRecord.serializer(), r)

    fun encode(r: MatchRecord): ByteArray = encodeToString(r).toByteArray(Charsets.UTF_8)

    fun decode(bytes: ByteArray): Decoded {
        return when (val v = MatchRecordValidator.validateBytes(bytes)) {
            is MatchRecordValidator.Result.Invalid -> Decoded.Rejected(v.rule)
            is MatchRecordValidator.Result.Valid -> Decoded.Ok(fromTree(v.tree))
        }
    }

    /** Typed model from a tree that already passed [MatchRecordValidator.validateTree]. */
    internal fun fromTree(tree: JsonObject): MatchRecord = json.decodeFromJsonElement(MatchRecord.serializer(), tree)
}
