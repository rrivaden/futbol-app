import Foundation
/// Neutral model of a decoded FIT activity (design "Garmin FIT import" step 2; port of
/// `android/core/.../fit/FitActivity.kt`). The Companion copies the messages decoded by the
/// platform FIT SDK into it; the Core never sees SDK types. Every field is optional because a FIT
/// field may be missing. Times are raw FIT seconds (since 1989-12-31 00:00 UTC), positions raw
/// semicircles (`Int32`, the Kotlin `Int`). Developer field values are keyed by `DevKey`.
public struct FitActivity: Equatable, Sendable {
    /// `file_id`; `type` 4 is activity.
    public struct FileId: Equatable, Sendable {
        public var type: Int?
        public var manufacturer: Int64?
        public var product: Int64?
        public var serialNumber: Int64?
        public var timeCreated: Int64?
        public init(type: Int?, manufacturer: Int64?, product: Int64?, serialNumber: Int64?, timeCreated: Int64?) {
            self.type = type
            self.manufacturer = manufacturer
            self.product = product
            self.serialNumber = serialNumber
            self.timeCreated = timeCreated
        }
    }
    /// A developer field: developer data index and field definition number.
    public struct DevKey: Hashable, Sendable {
        public var devIndex: Int
        public var fieldNumber: Int
        public init(devIndex: Int, fieldNumber: Int) {
            self.devIndex = devIndex
            self.fieldNumber = fieldNumber
        }
    }
    public struct DevDataId: Equatable, Sendable {
        public var index: Int
        public var applicationId: String?
        public var applicationVersion: Int64?
        public init(index: Int, applicationId: String?, applicationVersion: Int64?) {
            self.index = index
            self.applicationId = applicationId
            self.applicationVersion = applicationVersion
        }
    }
    public struct FieldDescription: Equatable, Sendable {
        public var devIndex: Int
        public var fieldNumber: Int
        public var name: String?
        public init(devIndex: Int, fieldNumber: Int, name: String?) {
            self.devIndex = devIndex
            self.fieldNumber = fieldNumber
            self.name = name
        }
    }
    public var fileId: FileId
    public var sessions: [FitSession]
    public var laps: [FitLap]
    public var records: [FitRecord]
    public var developerDataIds: [DevDataId]
    public var fieldDescriptions: [FieldDescription]
    public init(
        fileId: FileId, sessions: [FitSession], laps: [FitLap], records: [FitRecord],
        developerDataIds: [DevDataId], fieldDescriptions: [FieldDescription]
    ) {
        self.fileId = fileId
        self.sessions = sessions
        self.laps = laps
        self.records = records
        self.developerDataIds = developerDataIds
        self.fieldDescriptions = fieldDescriptions
    }
}
public struct FitSession: Equatable, Sendable {
    public var startTime: Int64?
    public var totalElapsedTimeS: Double?
    public var totalDistanceM: Double?
    public var avgHr: Int?
    public var maxHr: Int?
    public var enhancedMaxSpeedMps: Double?
    public var totalCalories: Double?
    public var dev: [FitActivity.DevKey: Int64]
    public init(
        startTime: Int64?, totalElapsedTimeS: Double?, totalDistanceM: Double? = nil, avgHr: Int? = nil,
        maxHr: Int? = nil, enhancedMaxSpeedMps: Double? = nil, totalCalories: Double? = nil,
        dev: [FitActivity.DevKey: Int64] = [:]
    ) {
        self.startTime = startTime
        self.totalElapsedTimeS = totalElapsedTimeS
        self.totalDistanceM = totalDistanceM
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.enhancedMaxSpeedMps = enhancedMaxSpeedMps
        self.totalCalories = totalCalories
        self.dev = dev
    }
}
public struct FitLap: Equatable, Sendable {
    public var startTime: Int64?
    public var totalTimerTimeS: Double?
    public var dev: [FitActivity.DevKey: Int64]
    public init(startTime: Int64?, totalTimerTimeS: Double? = nil, dev: [FitActivity.DevKey: Int64] = [:]) {
        self.startTime = startTime
        self.totalTimerTimeS = totalTimerTimeS
        self.dev = dev
    }
}
public struct FitRecord: Equatable, Sendable {
    public var timestamp: Int64?
    public var latSemicircles: Int32?
    public var lonSemicircles: Int32?
    public var distanceM: Double?
    public var heartRate: Int?
    public var enhancedSpeedMps: Double?
    public var gpsAccuracyM: Double?
    public init(
        timestamp: Int64?, latSemicircles: Int32? = nil, lonSemicircles: Int32? = nil, distanceM: Double? = nil,
        heartRate: Int? = nil, enhancedSpeedMps: Double? = nil, gpsAccuracyM: Double? = nil
    ) {
        self.timestamp = timestamp
        self.latSemicircles = latSemicircles
        self.lonSemicircles = lonSemicircles
        self.distanceM = distanceM
        self.heartRate = heartRate
        self.enhancedSpeedMps = enhancedSpeedMps
        self.gpsAccuracyM = gpsAccuracyM
    }
}
