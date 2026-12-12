import Foundation

/// Match_Record schema version 1 (`docs/match-record.md`). Optional keys are nil when absent; the
/// codec omits a nil key on encode and reads a `null` key as absent, so `decode(encode(r)) == r`.
public struct MatchRecord: Equatable, Sendable {
    public static let schemaVersion = 1

    /// `app` values.
    public enum App: String, CaseIterable, Sendable {
        case wear, watchos, garmin
    }

    public struct ImportRef: Equatable, Sendable {
        public var fitActivityId: String
        public init(fitActivityId: String) { self.fitActivityId = fitActivityId }
    }

    public struct Settings: Equatable, Sendable {
        public var halfLen: Int
        public var numPeriods: Int
        public var etLen: Int
        public var knockoutAtKickoff: Bool
        public var scoreOn: Bool
        public var position: Int

        public init(halfLen: Int, numPeriods: Int, etLen: Int, knockoutAtKickoff: Bool, scoreOn: Bool, position: Int) {
            self.halfLen = halfLen
            self.numPeriods = numPeriods
            self.etLen = etLen
            self.knockoutAtKickoff = knockoutAtKickoff
            self.scoreOn = scoreOn
            self.position = position
        }
    }

    public struct Period: Equatable, Sendable {
        public var period: Int
        public var kickoffEpochMs: Int64
        public var endEpochMs: Int64
        public var durationMs: Int64
        public var stoppageMs: Int64
        public var playingMs: Int64
        public var sidelineMs: Int64
        public var distanceM: Double?
        public var avgHr: Int?
        public var maxHr: Int?
        public var maxSpeedMps: Double?

        public init(
            period: Int, kickoffEpochMs: Int64, endEpochMs: Int64, durationMs: Int64, stoppageMs: Int64,
            playingMs: Int64, sidelineMs: Int64, distanceM: Double? = nil, avgHr: Int? = nil, maxHr: Int? = nil,
            maxSpeedMps: Double? = nil
        ) {
            self.period = period
            self.kickoffEpochMs = kickoffEpochMs
            self.endEpochMs = endEpochMs
            self.durationMs = durationMs
            self.stoppageMs = stoppageMs
            self.playingMs = playingMs
            self.sidelineMs = sidelineMs
            self.distanceM = distanceM
            self.avgHr = avgHr
            self.maxHr = maxHr
            self.maxSpeedMps = maxSpeedMps
        }
    }

    public struct Totals: Equatable, Sendable {
        public var playingMs: Int64
        public var sidelineMs: Int64
        public var elapsedMs: Int64
        public var distanceM: Double?
        public var avgHr: Int?
        public var maxHr: Int?
        public var maxSpeedMps: Double?
        /// kcal, active + basal.
        public var calories: Double?

        public init(
            playingMs: Int64, sidelineMs: Int64, elapsedMs: Int64, distanceM: Double? = nil, avgHr: Int? = nil,
            maxHr: Int? = nil, maxSpeedMps: Double? = nil, calories: Double? = nil
        ) {
            self.playingMs = playingMs
            self.sidelineMs = sidelineMs
            self.elapsedMs = elapsedMs
            self.distanceM = distanceM
            self.avgHr = avgHr
            self.maxHr = maxHr
            self.maxSpeedMps = maxSpeedMps
            self.calories = calories
        }
    }

    public struct TeamScore: Equatable, Sendable {
        public var home: Int
        public var away: Int
        public init(home: Int, away: Int) {
            self.home = home
            self.away = away
        }
    }

    public struct Kick: Equatable, Sendable {
        public var home: Bool
        public var scored: Bool
        public init(home: Bool, scored: Bool) {
            self.home = home
            self.scored = scored
        }
    }

    /// `home`/`away` are the Shootout Score; `kicks` is nil on FIT imports.
    public struct ShootoutResult: Equatable, Sendable {
        public var home: Int
        public var away: Int
        public var kicks: [Kick]?
        public init(home: Int, away: Int, kicks: [Kick]?) {
            self.home = home
            self.away = away
            self.kicks = kicks
        }
    }

    public var schema: Int
    public var id: String
    /// `wear`, `watchos` or `garmin`.
    public var app: String
    public var appVersion: String?
    public var startEpochMs: Int64
    public var endEpochMs: Int64
    /// `STOPPED`, `FINISHED`, `ENDED_AT_HALFTIME`, `ENDED_AT_SHOOTOUT`, `LOST`; nil on imports.
    public var endReason: String?
    public var importRef: ImportRef?
    public var settings: Settings
    public var periods: [Period]
    public var totals: Totals
    public var score: TeamScore?
    public var shootout: ShootoutResult?
    public var route: [RoutePoint]
    public var hr: [HrSample]

    public init(
        schema: Int = MatchRecord.schemaVersion, id: String, app: String, appVersion: String?, startEpochMs: Int64,
        endEpochMs: Int64, endReason: String?, importRef: ImportRef? = nil, settings: Settings, periods: [Period],
        totals: Totals, score: TeamScore?, shootout: ShootoutResult?, route: [RoutePoint], hr: [HrSample]
    ) {
        self.schema = schema
        self.id = id
        self.app = app
        self.appVersion = appVersion
        self.startEpochMs = startEpochMs
        self.endEpochMs = endEpochMs
        self.endReason = endReason
        self.importRef = importRef
        self.settings = settings
        self.periods = periods
        self.totals = totals
        self.score = score
        self.shootout = shootout
        self.route = route
        self.hr = hr
    }
}

// MARK: - Codable (plain UTF-8 JSON, docs/match-record.md "Encoding")

extension KeyedDecodingContainer where K == AnyKey {
    /// An integer field; an integral number written as `1.0` is accepted (JSON Schema "integer").
    func integral(_ key: String) throws -> Int64 {
        let k = AnyKey(key)
        if let v = try? decode(Int64.self, forKey: k) { return v }
        let d = try decode(Double.self, forKey: k)
        guard d == d.rounded(), abs(d) < 9.0e18 else {
            throw DecodingError.typeMismatch(Int64.self, .init(codingPath: codingPath + [k], debugDescription: "not an integer"))
        }
        return Int64(d)
    }

    func integralIfPresent(_ key: String) throws -> Int64? {
        let k = AnyKey(key)
        if !contains(k) { return nil }
        if try decodeNil(forKey: k) { return nil }
        return try integral(key)
    }

    func int(_ key: String) throws -> Int { Int(try integral(key)) }

    func intIfPresent(_ key: String) throws -> Int? { try integralIfPresent(key).map { Int($0) } }
}

extension MatchRecord: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        schema = try c.int("schema")
        id = try c.req(String.self, "id")
        app = try c.req(String.self, "app")
        appVersion = try c.opt(String.self, "appVersion")
        startEpochMs = try c.integral("startEpochMs")
        endEpochMs = try c.integral("endEpochMs")
        endReason = try c.opt(String.self, "endReason")
        importRef = try c.opt(WireImport.self, "import")?.v
        settings = try c.req(WireSettingsR.self, "settings").v
        periods = try c.req([WirePeriod].self, "periods").map(\.v)
        totals = try c.req(WireTotals.self, "totals").v
        score = try c.opt(WireScore.self, "score")?.v
        shootout = try c.opt(WireShootout.self, "shootout")?.v
        route = try c.req([WireRoute].self, "route").map(\.v)
        hr = try c.req([WireHr].self, "hr").map(\.v)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(schema, forKey: AnyKey("schema"))
        try c.encode(id, forKey: AnyKey("id"))
        try c.encode(app, forKey: AnyKey("app"))
        try c.put(appVersion, "appVersion")
        try c.encode(startEpochMs, forKey: AnyKey("startEpochMs"))
        try c.encode(endEpochMs, forKey: AnyKey("endEpochMs"))
        try c.put(endReason, "endReason")
        try c.put(importRef.map(WireImport.init), "import")
        try c.encode(WireSettingsR(settings), forKey: AnyKey("settings"))
        try c.encode(periods.map(WirePeriod.init), forKey: AnyKey("periods"))
        try c.encode(WireTotals(totals), forKey: AnyKey("totals"))
        try c.put(score.map(WireScore.init), "score")
        try c.put(shootout.map(WireShootout.init), "shootout")
        try c.encode(route.map(WireRoute.init), forKey: AnyKey("route"))
        try c.encode(hr.map(WireHr.init), forKey: AnyKey("hr"))
    }
}

struct WireImport: Codable {
    var v: MatchRecord.ImportRef
    init(_ v: MatchRecord.ImportRef) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.ImportRef(fitActivityId: try c.req(String.self, "fitActivityId"))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.fitActivityId, forKey: AnyKey("fitActivityId"))
    }
}

struct WireSettingsR: Codable {
    var v: MatchRecord.Settings
    init(_ v: MatchRecord.Settings) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.Settings(
            halfLen: try c.int("halfLen"), numPeriods: try c.int("numPeriods"), etLen: try c.int("etLen"),
            knockoutAtKickoff: try c.req(Bool.self, "knockoutAtKickoff"), scoreOn: try c.req(Bool.self, "scoreOn"),
            position: try c.int("position")
        )
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.halfLen, forKey: AnyKey("halfLen"))
        try c.encode(v.numPeriods, forKey: AnyKey("numPeriods"))
        try c.encode(v.etLen, forKey: AnyKey("etLen"))
        try c.encode(v.knockoutAtKickoff, forKey: AnyKey("knockoutAtKickoff"))
        try c.encode(v.scoreOn, forKey: AnyKey("scoreOn"))
        try c.encode(v.position, forKey: AnyKey("position"))
    }
}

struct WirePeriod: Codable {
    var v: MatchRecord.Period
    init(_ v: MatchRecord.Period) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.Period(
            period: try c.int("period"), kickoffEpochMs: try c.integral("kickoffEpochMs"),
            endEpochMs: try c.integral("endEpochMs"), durationMs: try c.integral("durationMs"),
            stoppageMs: try c.integral("stoppageMs"), playingMs: try c.integral("playingMs"),
            sidelineMs: try c.integral("sidelineMs"), distanceM: try c.opt(Double.self, "distanceM"),
            avgHr: try c.intIfPresent("avgHr"), maxHr: try c.intIfPresent("maxHr"),
            maxSpeedMps: try c.opt(Double.self, "maxSpeedMps")
        )
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.period, forKey: AnyKey("period"))
        try c.encode(v.kickoffEpochMs, forKey: AnyKey("kickoffEpochMs"))
        try c.encode(v.endEpochMs, forKey: AnyKey("endEpochMs"))
        try c.encode(v.durationMs, forKey: AnyKey("durationMs"))
        try c.encode(v.stoppageMs, forKey: AnyKey("stoppageMs"))
        try c.encode(v.playingMs, forKey: AnyKey("playingMs"))
        try c.encode(v.sidelineMs, forKey: AnyKey("sidelineMs"))
        try c.put(v.distanceM, "distanceM")
        try c.put(v.avgHr, "avgHr")
        try c.put(v.maxHr, "maxHr")
        try c.put(v.maxSpeedMps, "maxSpeedMps")
    }
}

struct WireTotals: Codable {
    var v: MatchRecord.Totals
    init(_ v: MatchRecord.Totals) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.Totals(
            playingMs: try c.integral("playingMs"), sidelineMs: try c.integral("sidelineMs"),
            elapsedMs: try c.integral("elapsedMs"), distanceM: try c.opt(Double.self, "distanceM"),
            avgHr: try c.intIfPresent("avgHr"), maxHr: try c.intIfPresent("maxHr"),
            maxSpeedMps: try c.opt(Double.self, "maxSpeedMps"), calories: try c.opt(Double.self, "calories")
        )
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.playingMs, forKey: AnyKey("playingMs"))
        try c.encode(v.sidelineMs, forKey: AnyKey("sidelineMs"))
        try c.encode(v.elapsedMs, forKey: AnyKey("elapsedMs"))
        try c.put(v.distanceM, "distanceM")
        try c.put(v.avgHr, "avgHr")
        try c.put(v.maxHr, "maxHr")
        try c.put(v.maxSpeedMps, "maxSpeedMps")
        try c.put(v.calories, "calories")
    }
}

struct WireScore: Codable {
    var v: MatchRecord.TeamScore
    init(_ v: MatchRecord.TeamScore) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.TeamScore(home: try c.int("home"), away: try c.int("away"))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.home, forKey: AnyKey("home"))
        try c.encode(v.away, forKey: AnyKey("away"))
    }
}

struct WireKick: Codable {
    var v: MatchRecord.Kick
    init(_ v: MatchRecord.Kick) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.Kick(home: try c.req(Bool.self, "home"), scored: try c.req(Bool.self, "scored"))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.home, forKey: AnyKey("home"))
        try c.encode(v.scored, forKey: AnyKey("scored"))
    }
}

struct WireShootout: Codable {
    var v: MatchRecord.ShootoutResult
    init(_ v: MatchRecord.ShootoutResult) { self.v = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        v = MatchRecord.ShootoutResult(
            home: try c.int("home"), away: try c.int("away"), kicks: try c.opt([WireKick].self, "kicks")?.map(\.v)
        )
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(v.home, forKey: AnyKey("home"))
        try c.encode(v.away, forKey: AnyKey("away"))
        try c.put(v.kicks?.map(WireKick.init), "kicks")
    }
}

/// Route item `[epochMs, lat, lon, accuracyM, speedMps]`; nil accuracy and speed are `null`.
struct WireRoute: Codable {
    var v: RoutePoint
    init(_ v: RoutePoint) { self.v = v }
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let t: Int64
        if let i = try? c.decode(Int64.self) {
            t = i
        } else {
            let d = try c.decode(Double.self)
            t = Int64(d)
        }
        let lat = try c.decode(Double.self)
        let lon = try c.decode(Double.self)
        let acc: Double? = try c.decodeNil() ? nil : c.decode(Double.self)
        let sp: Double? = try c.decodeNil() ? nil : c.decode(Double.self)
        v = RoutePoint(epochMs: t, lat: lat, lon: lon, accuracyM: acc, speedMps: sp)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(v.epochMs)
        try c.encode(v.lat)
        try c.encode(v.lon)
        if let a = v.accuracyM { try c.encode(a) } else { try c.encodeNil() }
        if let s = v.speedMps { try c.encode(s) } else { try c.encodeNil() }
    }
}

/// HR item `[epochMs, bpm]`.
struct WireHr: Codable {
    var v: HrSample
    init(_ v: HrSample) { self.v = v }
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let t: Int64
        if let i = try? c.decode(Int64.self) { t = i } else { t = Int64(try c.decode(Double.self)) }
        let b: Int
        if let i = try? c.decode(Int.self) { b = i } else { b = Int(try c.decode(Double.self)) }
        v = HrSample(epochMs: t, bpm: b)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(v.epochMs)
        try c.encode(v.bpm)
    }
}
