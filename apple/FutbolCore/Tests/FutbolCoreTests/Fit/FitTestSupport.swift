import Foundation
@testable import FutbolCore
/// Builders for hand-made Garmin_App `FitActivity` values (tasks 9.26, 9.27; port of
/// `android/core/src/test/kotlin/futbol/core/fit/FitTestSupport.kt`).
enum FitTestSupport {
    static let devIndex = 0
    /// FIT seconds of 2024-11-08 12:26:40 UTC.
    static let t0: Int64 = 1_100_000_000

    static func dev(_ p: (Int, Int64)...) -> [FitActivity.DevKey: Int64] {
        var m: [FitActivity.DevKey: Int64] = [:]
        for (n, v) in p { m[FitActivity.DevKey(devIndex: devIndex, fieldNumber: n)] = v }
        return m
    }

    static let fileId = FitActivity.FileId(
        type: FitImportMapper.fileTypeActivity, manufacturer: 1, product: 4024, serialNumber: 3_456_789_012, timeCreated: t0 - 5
    )

    static let futbolDevData = [FitActivity.DevDataId(index: devIndex, applicationId: FitImportMapper.garminAppId, applicationVersion: 17)]

    static let futbolFields = [
        FitActivity.FieldDescription(devIndex: devIndex, fieldNumber: 0, name: "period"),
        FitActivity.FieldDescription(devIndex: devIndex, fieldNumber: 1, name: "stoppage_time"),
        FitActivity.FieldDescription(devIndex: devIndex, fieldNumber: 2, name: "half_length"),
        FitActivity.FieldDescription(devIndex: devIndex, fieldNumber: 3, name: "num_periods"),
        FitActivity.FieldDescription(devIndex: devIndex, fieldNumber: 4, name: "position"),
        FitActivity.FieldDescription(devIndex: devIndex, fieldNumber: 10, name: "playing_time"),
    ]

    /// One record every `stepS` seconds from `fromS` to `toS` (FIT seconds), moving north-east.
    static func records(_ fromS: Int64, _ toS: Int64, stepS: Int64 = 60) -> [FitRecord] {
        (0...((toS - fromS) / stepS)).map { i in
            FitRecord(
                timestamp: fromS + i * stepS,
                latSemicircles: 614_000_000 + Int32(i) * 100,
                lonSemicircles: -1_200_000 + Int32(i) * 150,
                distanceM: Double(i) * 100.0,
                heartRate: 140 + Int(i % 20),
                enhancedSpeedMps: 3.0 + Double(i % 5) / 10.0,
                gpsAccuracyM: 5.0
            )
        }
    }

    static func activity(
        laps: [FitLap],
        sessionDev: [FitActivity.DevKey: Int64],
        records: [FitRecord],
        elapsedS: Double,
        fileId: FitActivity.FileId = FitTestSupport.fileId,
        devData: [FitActivity.DevDataId] = FitTestSupport.futbolDevData,
        fields: [FitActivity.FieldDescription] = FitTestSupport.futbolFields
    ) -> FitActivity {
        FitActivity(
            fileId: fileId,
            sessions: [FitSession(
                startTime: t0, totalElapsedTimeS: elapsedS, totalDistanceM: 9000.0, avgHr: 150, maxHr: 182,
                enhancedMaxSpeedMps: 7.4, totalCalories: 812.0, dev: sessionDev
            )],
            laps: laps,
            records: records,
            developerDataIds: devData,
            fieldDescriptions: fields
        )
    }
}
extension Dictionary where Key == FitActivity.DevKey, Value == Int64 {
    /// Kotlin `Map + Map`: the right side wins.
    static func + (l: Self, r: Self) -> Self { l.merging(r) { _, b in b } }
}
