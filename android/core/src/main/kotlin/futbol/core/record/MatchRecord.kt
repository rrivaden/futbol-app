package futbol.core.record

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.int
import kotlinx.serialization.json.double

/**
 * Match_Record schema version 1 (docs/match-record.md). Property order is the stable key
 * order of the encoded document. Optional keys default to null; the codec omits a null key on
 * encode and reads a null key as absent, so `decode(encode(r)) == r`.
 */
@Serializable
data class MatchRecord(
    val schema: Int = 1,
    val id: String,
    /** `wear`, `watchos` or `garmin`. */
    val app: String,
    val appVersion: String? = null,
    val startEpochMs: Long,
    val endEpochMs: Long,
    /** `STOPPED`, `FINISHED`, `ENDED_AT_HALFTIME`, `ENDED_AT_SHOOTOUT`, `LOST`; null on imports. */
    val endReason: String? = null,
    @SerialName("import") val importRef: ImportRef? = null,
    val settings: RecordSettings,
    val periods: List<RecordPeriod>,
    val totals: RecordTotals,
    val score: TeamScore? = null,
    val shootout: RecordShootout? = null,
    val route: List<RoutePoint>,
    val hr: List<HrSample>,
) {
    companion object {
        const val SCHEMA = 1
        const val APP_WEAR = "wear"
        const val APP_WATCHOS = "watchos"
        const val APP_GARMIN = "garmin"
    }
}

@Serializable
data class ImportRef(val fitActivityId: String)

@Serializable
data class RecordSettings(
    val halfLen: Int,
    val numPeriods: Int,
    val etLen: Int,
    val knockoutAtKickoff: Boolean,
    val scoreOn: Boolean,
    val position: Int,
)

@Serializable
data class RecordPeriod(
    val period: Int,
    val kickoffEpochMs: Long,
    val endEpochMs: Long,
    val durationMs: Long,
    val stoppageMs: Long,
    val playingMs: Long,
    val sidelineMs: Long,
    val distanceM: Double? = null,
    val avgHr: Int? = null,
    val maxHr: Int? = null,
    val maxSpeedMps: Double? = null,
)

@Serializable
data class RecordTotals(
    val playingMs: Long,
    val sidelineMs: Long,
    val elapsedMs: Long,
    val distanceM: Double? = null,
    val avgHr: Int? = null,
    val maxHr: Int? = null,
    val maxSpeedMps: Double? = null,
    /** kcal, active + basal. */
    val calories: Double? = null,
)

@Serializable
data class TeamScore(val home: Int, val away: Int)

@Serializable
data class ShootoutKick(val home: Boolean, val scored: Boolean)

/** `home`/`away` are the Shootout Score; [kicks] is null on FIT imports. */
@Serializable
data class RecordShootout(val home: Int, val away: Int, val kicks: List<ShootoutKick>? = null)

/**
 * Sample-log route point and Match_Record `route` item `[epochMs, lat, lon, accuracyM, speedMps]`.
 * [accuracyM] is non-null on watch records (null only on imports); [speedMps] null when unknown.
 */
@Serializable(with = RoutePointSerializer::class)
data class RoutePoint(
    val epochMs: Long,
    val lat: Double,
    val lon: Double,
    val accuracyM: Double?,
    val speedMps: Double? = null,
)

/** Sample-log HR sample and Match_Record `hr` item `[epochMs, bpm]`. */
@Serializable(with = HrSampleSerializer::class)
data class HrSample(val epochMs: Long, val bpm: Int)

private fun num(v: Double?): JsonElement = if (v == null) JsonNull else JsonPrimitive(v)

private fun JsonElement.nullableDouble(): Double? = if (this is JsonNull) null else jsonPrimitive.doubleOrNull

internal object RoutePointSerializer : KSerializer<RoutePoint> {
    override val descriptor: SerialDescriptor = JsonArray.serializer().descriptor

    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: RoutePoint) {
        val e = encoder as JsonEncoder
        e.encodeJsonElement(
            JsonArray(
                listOf(
                    JsonPrimitive(value.epochMs),
                    JsonPrimitive(value.lat),
                    JsonPrimitive(value.lon),
                    num(value.accuracyM),
                    num(value.speedMps),
                ),
            ),
        )
    }

    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): RoutePoint {
        val a = (decoder as JsonDecoder).decodeJsonElement().jsonArray
        return RoutePoint(
            a[0].jsonPrimitive.long,
            a[1].jsonPrimitive.double,
            a[2].jsonPrimitive.double,
            a[3].nullableDouble(),
            a[4].nullableDouble(),
        )
    }
}

internal object HrSampleSerializer : KSerializer<HrSample> {
    override val descriptor: SerialDescriptor = JsonArray.serializer().descriptor

    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: HrSample) {
        (encoder as JsonEncoder).encodeJsonElement(
            JsonArray(listOf(JsonPrimitive(value.epochMs), JsonPrimitive(value.bpm))),
        )
    }

    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): HrSample {
        val a = (decoder as JsonDecoder).decodeJsonElement().jsonArray
        return HrSample(a[0].jsonPrimitive.long, a[1].jsonPrimitive.int)
    }
}
