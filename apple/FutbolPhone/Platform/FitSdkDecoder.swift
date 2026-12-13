import Foundation
@preconcurrency import FITSwiftSDK
import FutbolCore
/// Garmin FIT Swift SDK (`FITSwiftSDK`, tag 21.223.0, the release of the Java SDK the Android
/// companion uses) to the Core `FitActivity` (phase 9 plan 9.31, D13; port of Android
/// `FitDecoder.kt`). The only file that imports the SDK; Mac only (the Linux harness compiles
/// `Logic/` alone). The SDK's `Decoder` and `InputStream` clash with `Swift.Decoder` and
/// `Foundation.InputStream`, so they are written qualified; its `Event` clashes with the Core's.
///
/// API checked against the tag's own sources: `Decoder(stream:)`, `checkIntegrity()` (also does
/// `isFIT()`), `addMesgListener`, `read()`; listeners receive a plain `Mesg` copy (not the typed
/// subclass), so values are read by field number with `getFieldValue(fieldNum:)`, which returns
/// nil for the invalid value of the base type and applies scale and offset as `Float64` (as the
/// Java `getFieldDoubleValue`). Developer fields: the SDK resolves them from the
/// `developer_data_id` and `field_description` messages that precede the data, and attaches them
/// to each message (`Mesg.developerFields`); the key is
/// `developerFieldDefinition.developerDataIndex` and `getNum()`, the value `getValue()`.
struct FitSdkDecoder: FitDecoding {
    func decode(_ bytes: Data) -> FitDecoded {
        do {
            let decoder = FITSwiftSDK.Decoder(stream: FITSwiftSDK.InputStream(data: bytes))
            guard try decoder.checkIntegrity() else { return .failed("integrity") }
            let c = Collector()
            decoder.addMesgListener(c)
            try decoder.read()
            return .ok(c.activity())
        } catch {
            return .failed(String(describing: type(of: error)))
        }
    }

    /// Any numeric SDK value as `Int64` (doubles truncated toward zero, as Java `longValue`).
    static func int64(_ v: Any?) -> Int64? {
        switch v {
        case let x as UInt8: return Int64(x)
        case let x as Int8: return Int64(x)
        case let x as UInt16: return Int64(x)
        case let x as Int16: return Int64(x)
        case let x as UInt32: return Int64(x)
        case let x as Int32: return Int64(x)
        case let x as UInt64: return Int64(truncatingIfNeeded: x)
        case let x as Int64: return x
        case let x as Int: return Int64(x)
        case let x as UInt: return Int64(truncatingIfNeeded: x)
        case let x as Float32: return double(Double(x))
        case let x as Float64: return double(x)
        default: return nil
        }
        func double(_ d: Double) -> Int64? {
            guard d.isFinite, d > -9.2e18, d < 9.2e18 else { return nil }
            return Int64(d.rounded(.towardZero))
        }
    }

    static func double(_ v: Any?) -> Double? {
        switch v {
        case let x as Float64: return x
        case let x as Float32: return Double(x)
        default: return int64(v).map { Double($0) }
        }
    }

    static func int(_ v: Any?) -> Int? { int64(v).map { Int(truncatingIfNeeded: $0) } }

    /// The 16 `application_id` bytes of `m` as a lowercase UUID string, in file order; nil if
    /// absent or not 16 values. Raw values, so a 0xFF byte is kept (as Android).
    static func applicationId(_ m: Mesg) -> String? {
        guard let f = m.getField(fieldNum: DeveloperDataIdMesg.applicationIdFieldNum) else { return nil }
        var bytes: [UInt8] = []
        for i in 0..<16 {
            guard let b = int64(f.getRawValue(index: i)) else { return nil }
            bytes.append(UInt8(truncatingIfNeeded: b))
        }
        if f.getRawValue(index: 16) != nil { return nil }
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        func part(_ a: Int, _ b: Int) -> Substring {
            hex[hex.index(hex.startIndex, offsetBy: a)..<hex.index(hex.startIndex, offsetBy: b)]
        }
        return "\(part(0, 8))-\(part(8, 12))-\(part(12, 16))-\(part(16, 20))-\(part(20, 32))"
    }

    static func dev(_ m: Mesg) -> [FitActivity.DevKey: Int64] {
        var out: [FitActivity.DevKey: Int64] = [:]
        for f in m.developerFields {
            guard let v = int64(f.getValue()) else { continue }
            out[FitActivity.DevKey(devIndex: Int(f.developerFieldDefinition.developerDataIndex), fieldNumber: Int(f.getNum()))] = v
        }
        return out
    }

    private final class Collector: MesgListener {
        var fileId: FitActivity.FileId?
        var sessions: [FitSession] = []
        var laps: [FitLap] = []
        var records: [FitRecord] = []
        var devIds: [FitActivity.DevDataId] = []
        var fields: [FitActivity.FieldDescription] = []

        func onMesg(_ m: Mesg) throws {
            func v(_ n: UInt8) -> Any? { m.getFieldValue(fieldNum: n) }
            switch m.mesgNum {
            case MesgNum.fileId.rawValue:
                if fileId == nil {
                    fileId = FitActivity.FileId(
                        type: int(v(FileIdMesg.typeFieldNum)),
                        manufacturer: int64(v(FileIdMesg.manufacturerFieldNum)),
                        product: int64(v(FileIdMesg.productFieldNum)),
                        serialNumber: int64(v(FileIdMesg.serialNumberFieldNum)),
                        timeCreated: int64(v(FileIdMesg.timeCreatedFieldNum))
                    )
                }
            case MesgNum.session.rawValue:
                sessions.append(FitSession(
                    startTime: int64(v(SessionMesg.startTimeFieldNum)),
                    totalElapsedTimeS: double(v(SessionMesg.totalElapsedTimeFieldNum)),
                    totalDistanceM: double(v(SessionMesg.totalDistanceFieldNum)),
                    avgHr: int(v(SessionMesg.avgHeartRateFieldNum)),
                    maxHr: int(v(SessionMesg.maxHeartRateFieldNum)),
                    enhancedMaxSpeedMps: double(v(SessionMesg.enhancedMaxSpeedFieldNum)),
                    totalCalories: double(v(SessionMesg.totalCaloriesFieldNum)),
                    dev: dev(m)
                ))
            case MesgNum.lap.rawValue:
                laps.append(FitLap(
                    startTime: int64(v(LapMesg.startTimeFieldNum)),
                    totalTimerTimeS: double(v(LapMesg.totalTimerTimeFieldNum)),
                    dev: dev(m)
                ))
            case MesgNum.record.rawValue:
                records.append(FitRecord(
                    timestamp: int64(v(RecordMesg.timestampFieldNum)),
                    latSemicircles: int64(v(RecordMesg.positionLatFieldNum)).map { Int32(truncatingIfNeeded: $0) },
                    lonSemicircles: int64(v(RecordMesg.positionLongFieldNum)).map { Int32(truncatingIfNeeded: $0) },
                    distanceM: double(v(RecordMesg.distanceFieldNum)),
                    heartRate: int(v(RecordMesg.heartRateFieldNum)),
                    enhancedSpeedMps: double(v(RecordMesg.enhancedSpeedFieldNum)),
                    gpsAccuracyM: double(v(RecordMesg.gpsAccuracyFieldNum))
                ))
            case MesgNum.developerDataId.rawValue:
                guard let idx = int(v(DeveloperDataIdMesg.developerDataIndexFieldNum)) else { return }
                devIds.append(FitActivity.DevDataId(
                    index: idx, applicationId: applicationId(m),
                    applicationVersion: int64(v(DeveloperDataIdMesg.applicationVersionFieldNum))
                ))
            case MesgNum.fieldDescription.rawValue:
                guard let idx = int(v(FieldDescriptionMesg.developerDataIndexFieldNum)),
                      let num = int(v(FieldDescriptionMesg.fieldDefinitionNumberFieldNum)) else { return }
                fields.append(FitActivity.FieldDescription(
                    devIndex: idx, fieldNumber: num, name: v(FieldDescriptionMesg.fieldNameFieldNum) as? String
                ))
            default:
                break
            }
        }

        func activity() -> FitActivity {
            FitActivity(
                fileId: fileId ?? FitActivity.FileId(type: nil, manufacturer: nil, product: nil, serialNumber: nil, timeCreated: nil),
                sessions: sessions, laps: laps, records: records,
                developerDataIds: devIds, fieldDescriptions: fields
            )
        }
    }
}
