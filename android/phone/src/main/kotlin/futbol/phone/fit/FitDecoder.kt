package futbol.phone.fit

import com.garmin.fit.Decode
import com.garmin.fit.DeveloperDataIdMesg
import com.garmin.fit.FieldDescriptionMesg
import com.garmin.fit.FileIdMesg
import com.garmin.fit.FitRuntimeException
import com.garmin.fit.LapMesg
import com.garmin.fit.Mesg
import com.garmin.fit.MesgListener
import com.garmin.fit.MesgNum
import com.garmin.fit.RecordMesg
import com.garmin.fit.SessionMesg
import futbol.core.fit.FitActivity
import futbol.core.fit.FitActivity.DevKey
import futbol.core.fit.FitLap
import futbol.core.fit.FitRecord
import futbol.core.fit.FitSession
import java.io.ByteArrayInputStream

/**
 * Garmin FIT Java SDK to the Core [FitActivity] (plan D11, design "Garmin FIT import" step 2).
 * Runs off the main thread.
 *
 * One raw [MesgListener] receives every decoded [Mesg]; it switches on [Mesg.getNum]. Values are
 * read by field number ([Mesg.getFieldLongValue], [Mesg.getFieldDoubleValue], so scale and offset
 * are applied as doubles, without a Float step). Developer fields: the SDK resolves them itself
 * from the `developer_data_id` and `field_description` messages that precede the data messages,
 * and attaches them to each message; [Mesg.getDeveloperFields] yields `DeveloperField`s whose
 * `getDeveloperDataIndex()` and `getNum()` (the field definition number) form the [DevKey] and
 * whose `getLongValue()` is the value (null when the value is the invalid value of its type).
 */
object FitDecoder {
    sealed class Decoded {
        data class Ok(val activity: FitActivity) : Decoded()
        /** [reason] is a short token for the W log ("integrity", or an exception class name). */
        data class Failed(val reason: String) : Decoded()
    }

    fun decode(bytes: ByteArray): Decoded {
        try {
            if (!Decode().checkFileIntegrity(ByteArrayInputStream(bytes))) return Decoded.Failed("integrity")
            val c = Collector()
            if (!Decode().read(ByteArrayInputStream(bytes), c)) return Decoded.Failed("read")
            return Decoded.Ok(c.activity())
        } catch (e: FitRuntimeException) {
            return Decoded.Failed(e.javaClass.simpleName)
        } catch (e: RuntimeException) {
            return Decoded.Failed(e.javaClass.simpleName)
        }
    }

    /**
     * The 16 `application_id` bytes of [m] as a lowercase UUID string, in file order; null if
     * absent. Read as raw values (`getFieldShortValue`), not the signed `Byte` accessor.
     */
    fun applicationId(m: Mesg): String? {
        val f = DeveloperDataIdMesg.ApplicationIdFieldNum
        if (m.getNumFieldValues(f) != 16) return null
        val bytes = (0 until 16).map { m.getFieldShortValue(f, it) ?: return null }
        val hex = bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }
        return "${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}"
    }

    private fun dev(m: Mesg): Map<DevKey, Long> {
        val out = LinkedHashMap<DevKey, Long>()
        for (f in m.developerFields) {
            val v = f.longValue ?: continue
            out[DevKey(f.developerDataIndex.toInt(), f.num)] = v
        }
        return out
    }

    private class Collector : MesgListener {
        var fileId: FitActivity.FileId? = null
        val sessions = ArrayList<FitSession>()
        val laps = ArrayList<FitLap>()
        val records = ArrayList<FitRecord>()
        val devIds = ArrayList<FitActivity.DevDataId>()
        val fields = ArrayList<FitActivity.FieldDescription>()

        override fun onMesg(m: Mesg) {
            when (m.num) {
                MesgNum.FILE_ID -> if (fileId == null) fileId = FitActivity.FileId(
                    type = m.getFieldIntegerValue(FileIdMesg.TypeFieldNum),
                    manufacturer = m.getFieldLongValue(FileIdMesg.ManufacturerFieldNum),
                    product = m.getFieldLongValue(FileIdMesg.ProductFieldNum),
                    serialNumber = m.getFieldLongValue(FileIdMesg.SerialNumberFieldNum),
                    timeCreated = m.getFieldLongValue(FileIdMesg.TimeCreatedFieldNum),
                )
                MesgNum.SESSION -> sessions += FitSession(
                    startTime = m.getFieldLongValue(SessionMesg.StartTimeFieldNum),
                    totalElapsedTimeS = m.getFieldDoubleValue(SessionMesg.TotalElapsedTimeFieldNum),
                    totalDistanceM = m.getFieldDoubleValue(SessionMesg.TotalDistanceFieldNum),
                    avgHr = m.getFieldIntegerValue(SessionMesg.AvgHeartRateFieldNum),
                    maxHr = m.getFieldIntegerValue(SessionMesg.MaxHeartRateFieldNum),
                    enhancedMaxSpeedMps = m.getFieldDoubleValue(SessionMesg.EnhancedMaxSpeedFieldNum),
                    totalCalories = m.getFieldDoubleValue(SessionMesg.TotalCaloriesFieldNum),
                    dev = dev(m),
                )
                MesgNum.LAP -> laps += FitLap(
                    startTime = m.getFieldLongValue(LapMesg.StartTimeFieldNum),
                    totalTimerTimeS = m.getFieldDoubleValue(LapMesg.TotalTimerTimeFieldNum),
                    dev = dev(m),
                )
                MesgNum.RECORD -> records += FitRecord(
                    timestamp = m.getFieldLongValue(RecordMesg.TimestampFieldNum),
                    latSemicircles = m.getFieldIntegerValue(RecordMesg.PositionLatFieldNum),
                    lonSemicircles = m.getFieldIntegerValue(RecordMesg.PositionLongFieldNum),
                    distanceM = m.getFieldDoubleValue(RecordMesg.DistanceFieldNum),
                    heartRate = m.getFieldIntegerValue(RecordMesg.HeartRateFieldNum),
                    enhancedSpeedMps = m.getFieldDoubleValue(RecordMesg.EnhancedSpeedFieldNum),
                    gpsAccuracyM = m.getFieldDoubleValue(RecordMesg.GpsAccuracyFieldNum),
                )
                MesgNum.DEVELOPER_DATA_ID -> {
                    val d = DeveloperDataIdMesg(m)
                    val idx = d.developerDataIndex ?: return
                    devIds += FitActivity.DevDataId(idx.toInt(), applicationId(m), d.applicationVersion)
                }
                MesgNum.FIELD_DESCRIPTION -> {
                    val d = FieldDescriptionMesg(m)
                    val idx = d.developerDataIndex ?: return
                    val num = d.fieldDefinitionNumber ?: return
                    fields += FitActivity.FieldDescription(idx.toInt(), num.toInt(), d.getFieldName(0))
                }
            }
        }

        fun activity() = FitActivity(
            fileId = fileId ?: FitActivity.FileId(null, null, null, null, null),
            sessions = sessions,
            laps = laps,
            records = records,
            developerDataIds = devIds,
            fieldDescriptions = fields,
        )
    }
}
