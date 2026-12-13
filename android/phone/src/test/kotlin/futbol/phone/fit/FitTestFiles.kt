package futbol.phone.fit

import com.garmin.fit.BufferEncoder
import com.garmin.fit.DateTime
import com.garmin.fit.DeveloperDataIdMesg
import com.garmin.fit.DeveloperField
import com.garmin.fit.FieldDescriptionMesg
import com.garmin.fit.File
import com.garmin.fit.Fit
import com.garmin.fit.FitBaseType
import com.garmin.fit.FileIdMesg
import com.garmin.fit.LapMesg
import com.garmin.fit.Mesg
import com.garmin.fit.RecordMesg
import com.garmin.fit.SessionMesg
import futbol.core.fit.FitActivity
import futbol.core.fit.FitActivity.DevKey
import futbol.core.fit.FitImportMapper
import futbol.core.fit.FitLap
import futbol.core.fit.FitRecord
import futbol.core.fit.FitSession
import java.io.ByteArrayInputStream
import java.io.InputStream

/**
 * Hand-built Garmin_App FIT files for the 6.32 tests, written with the Garmin Java SDK encoder
 * (the recorded fixtures of task 6.20 may not be there yet). Developer fields are uint32.
 */
object FitTestFiles {
    const val DEV = 0
    /** FIT seconds of 2024-11-08 12:26:40 UTC. */
    const val T0 = 1_100_000_000L

    fun dev(vararg p: Pair<Int, Long>): Map<DevKey, Long> = p.associate { DevKey(DEV, it.first) to it.second }

    val names = mapOf(
        0 to "period", 1 to "stoppage_time", 2 to "half_length", 3 to "num_periods", 4 to "position",
        5 to "home_score", 6 to "away_score", 10 to "playing_time", 11 to "sideline_time",
        12 to "total_playing_time", 13 to "total_sideline_time",
    )

    fun fileId(serial: Long = 3_456_789_012L) =
        FitActivity.FileId(FitImportMapper.FILE_TYPE_ACTIVITY, 1, 4024, serial, T0 - 5)

    /** Records every 60 s from [fromS] to [toS], moving north-east. */
    fun records(fromS: Long, toS: Long, stepS: Long = 60): List<FitRecord> =
        (0..(toS - fromS) / stepS).map { i ->
            FitRecord(
                timestamp = fromS + i * stepS,
                latSemicircles = 614_000_000 + i.toInt() * 100,
                lonSemicircles = -1_200_000 + i.toInt() * 150,
                distanceM = i * 100.0,
                heartRate = 140 + (i % 20).toInt(),
                enhancedSpeedMps = 3.0 + (i % 5) / 10.0,
                gpsAccuracyM = 5.0,
            )
        }

    /** A two-half regulation Match with a score, as the Garmin_App writes it. */
    fun regulation(home: Long = 2, away: Long = 1, serial: Long = 3_456_789_012L) = FitActivity(
        fileId = fileId(serial),
        sessions = listOf(
            FitSession(T0, 6320.0, 9000.0, 150, 182, 7.4, 812.0,
                dev(2 to 45L, 3 to 2L, 4 to 3L, 5 to home, 6 to away, 12 to 5350L, 13 to 60L)),
        ),
        laps = listOf(
            FitLap(T0, 3660.0, dev(0 to 1L, 1 to 120L, 10 to 2700L, 11 to 60L)),
            FitLap(T0 + 3660, 2660.0, dev(0 to 2L, 1 to 50L, 10 to 2650L, 11 to 0L)),
        ),
        records = records(T0, T0 + 6300),
        developerDataIds = listOf(FitActivity.DevDataId(DEV, FitImportMapper.GARMIN_APP_ID, 17)),
        fieldDescriptions = names.map { (n, name) -> FitActivity.FieldDescription(DEV, n, name) },
    )

    /** Encodes [a] with the Java SDK: file_id, developer_data_id, field_description, records, laps, session. */
    fun encode(a: FitActivity): ByteArray {
        val enc = BufferEncoder(Fit.ProtocolVersion.V2_0)
        val f = a.fileId
        enc.write(FileIdMesg().apply {
            type = File.getByValue(f.type!!.toShort())
            manufacturer = f.manufacturer!!.toInt()
            product = f.product!!.toInt()
            serialNumber = f.serialNumber
            timeCreated = DateTime(f.timeCreated!!)
        })
        val devMesgs = a.developerDataIds.associate { d ->
            d.index to DeveloperDataIdMesg().apply {
                developerDataIndex = d.index.toShort()
                val hex = d.applicationId!!.replace("-", "")
                // Raw 0..255 values: the signed Byte setter turns bytes >= 0x80 into the invalid 0xFF.
                for (i in 0 until 16) setFieldValue(DeveloperDataIdMesg.ApplicationIdFieldNum, i, hex.substring(i * 2, i * 2 + 2).toInt(16).toShort())
                applicationVersion = d.applicationVersion
            }
        }
        devMesgs.values.forEach { enc.write(it) }
        val descs = a.fieldDescriptions.associate { fd ->
            DevKey(fd.devIndex, fd.fieldNumber) to FieldDescriptionMesg().apply {
                developerDataIndex = fd.devIndex.toShort()
                fieldDefinitionNumber = fd.fieldNumber.toShort()
                fitBaseTypeId = FitBaseType.UINT32
                setFieldName(0, fd.name)
            }
        }
        descs.values.forEach { enc.write(it) }
        fun addDev(m: Mesg, values: Map<DevKey, Long>) {
            for ((k, v) in values) {
                val fd = descs.getValue(k)
                m.addDeveloperField(DeveloperField(fd, devMesgs.getValue(k.devIndex)).apply { value = v })
            }
        }
        for (r in a.records) enc.write(RecordMesg().apply {
            r.timestamp?.let { timestamp = DateTime(it) }
            r.latSemicircles?.let { positionLat = it }
            r.lonSemicircles?.let { positionLong = it }
            r.distanceM?.let { distance = it.toFloat() }
            r.heartRate?.let { heartRate = it.toShort() }
            r.enhancedSpeedMps?.let { enhancedSpeed = it.toFloat() }
            r.gpsAccuracyM?.let { gpsAccuracy = it.toInt().toShort() }
        })
        for (l in a.laps) enc.write(LapMesg().apply {
            l.startTime?.let { startTime = DateTime(it) }
            l.totalTimerTimeS?.let { totalTimerTime = it.toFloat() }
            addDev(this, l.dev)
        })
        for (s in a.sessions) enc.write(SessionMesg().apply {
            s.startTime?.let { startTime = DateTime(it) }
            s.totalElapsedTimeS?.let { totalElapsedTime = it.toFloat() }
            s.totalDistanceM?.let { totalDistance = it.toFloat() }
            s.avgHr?.let { avgHeartRate = it.toShort() }
            s.maxHr?.let { maxHeartRate = it.toShort() }
            s.enhancedMaxSpeedMps?.let { enhancedMaxSpeed = it.toFloat() }
            s.totalCalories?.let { totalCalories = it.toInt() }
            addDev(this, s.dev)
        })
        return enc.close()
    }

    /** A [FitSource] over [bytes]; [declared] is what `OpenableColumns.SIZE` would say. */
    class Bytes(private val bytes: ByteArray, private val declared: Long? = bytes.size.toLong()) : FitSource {
        var opened = 0
        override fun size(): Long? = declared
        override fun open(): InputStream { opened++; return ByteArrayInputStream(bytes) }
    }
}
