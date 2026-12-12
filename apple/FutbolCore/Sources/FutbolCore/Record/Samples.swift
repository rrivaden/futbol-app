import Foundation

/// One route sample (design "Read model for the Match_Record builder"; `docs/match-record.md`
/// route item `[epochMs, lat, lon, accuracyM, speedMps]`). `samples.bin` stays adapter code.
public struct RoutePoint: Equatable, Sendable {
    public var epochMs: Int64
    public var lat: Double
    public var lon: Double
    public var accuracyM: Double?
    public var speedMps: Double?

    public init(epochMs: Int64, lat: Double, lon: Double, accuracyM: Double?, speedMps: Double?) {
        self.epochMs = epochMs
        self.lat = lat
        self.lon = lon
        self.accuracyM = accuracyM
        self.speedMps = speedMps
    }
}

/// One heart-rate sample (`docs/match-record.md` HR item `[epochMs, bpm]`).
public struct HrSample: Equatable, Sendable {
    public var epochMs: Int64
    public var bpm: Int

    public init(epochMs: Int64, bpm: Int) {
        self.epochMs = epochMs
        self.bpm = bpm
    }
}
