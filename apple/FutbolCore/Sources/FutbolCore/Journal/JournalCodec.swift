import Foundation

/// A journal line that does not decode: `pointer` is the JSON pointer of the offending value.
public struct JournalCodecError: Error, Equatable, CustomStringConvertible {
    public var pointer: String
    public var msg: String

    public init(pointer: String, msg: String) {
        self.pointer = pointer
        self.msg = msg
    }

    public var description: String { "journal \(pointer): \(msg)" }
}

/// One journal entry per line (design "Match_Journal and recovery"). The keys follow the
/// schema's `$defs/journalEntry` (`op` is written as `do`, `samples` inside `stats`). Nil values
/// are omitted on encode; on decode a missing key and `null` both read as nil, except
/// `settings.maxHr`, where `null` means Off. An unknown key, a `do` outside the journal list or
/// a wrong type throws `JournalCodecError`.
public enum JournalCodec {
    /// The `do` names the Core journals (schema `$defs/journalDo`).
    public static let journalDo: [String] = [
        "button", "resumeTap", "stopTap", "endHalfConfirmed", "endMatchConfirmed", "fullTimeEndMatch",
        "extraTime", "penalties", "kick", "undoKick", "endShootoutConfirmed", "summaryDone", "resume",
        "goal", "undoGoal", "lock", "setting", "recorderLost",
    ]

    /// One JSON line, no newline inside.
    public static func encode(_ entry: JournalEntry) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Encoding plain structs of numbers, strings and Booleans cannot fail.
        guard let data = try? enc.encode(WireEntry(entry)), let s = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return s
    }

    /// Reads one line written by `encode`.
    public static func decode(_ line: String) throws -> JournalEntry {
        do {
            return try JSONDecoder().decode(WireEntry.self, from: Data(line.utf8)).entry
        } catch let e as DecodingError {
            throw codecError(e)
        }
    }

    static func pointer(_ path: [CodingKey]) -> String {
        if path.isEmpty { return "" }
        return path.map { k in k.intValue.map(String.init) ?? k.stringValue }
            .map { "/" + $0 }.joined()
    }

    private static func codecError(_ e: DecodingError) -> JournalCodecError {
        switch e {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c):
            return JournalCodecError(pointer: pointer(c.codingPath), msg: c.debugDescription)
        case .keyNotFound(let k, let c):
            return JournalCodecError(pointer: pointer(c.codingPath + [k]), msg: "missing key \(k.stringValue)")
        @unknown default:
            return JournalCodecError(pointer: "", msg: "\(e)")
        }
    }
}

// MARK: - Wire types (Codable)

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init(_ s: String) {
        stringValue = s
        intValue = nil
    }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

extension KeyedDecodingContainer where K == AnyKey {
    /// Fails on any key outside `allowed` (schema `additionalProperties: false`).
    func checkKeys(_ allowed: Set<String>) throws {
        for k in allKeys where !allowed.contains(k.stringValue) {
            throw DecodingError.dataCorrupted(.init(codingPath: codingPath + [k], debugDescription: "unknown key \(k.stringValue)"))
        }
    }

    func opt<T: Decodable>(_ t: T.Type, _ key: String) throws -> T? {
        try decodeIfPresent(t, forKey: AnyKey(key))
    }

    func req<T: Decodable>(_ t: T.Type, _ key: String) throws -> T {
        try decode(t, forKey: AnyKey(key))
    }
}

extension KeyedEncodingContainer where K == AnyKey {
    mutating func put<T: Encodable>(_ v: T?, _ key: String) throws {
        if let v { try encode(v, forKey: AnyKey(key)) }
    }
}

/// `Stored` on the wire: JSON integer (`.int`/`.long` by size), Boolean, string, or
/// `{"float": x}` for `.double`, so it never reads back as an integer.
struct WireStored: Codable {
    var value: Stored

    init(_ v: Stored) { value = v }

    init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: AnyKey.self) {
            try c.checkKeys(["float"])
            value = .double(try c.req(Double.self, "float"))
            return
        }
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Int64.self) {
            value = Stored.integer(n)
        } else if let b = try? c.decode(Bool.self) {
            value = .bool(b)
        } else if let s = try? c.decode(String.self) {
            value = .text(s)
        } else {
            throw DecodingError.typeMismatch(Stored.self, .init(codingPath: c.codingPath, debugDescription: "expected an integer, Boolean, string or {float}"))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch value {
        case .int(let v):
            var c = encoder.singleValueContainer()
            try c.encode(Int64(v))
        case .long(let v):
            var c = encoder.singleValueContainer()
            try c.encode(v)
        case .bool(let v):
            var c = encoder.singleValueContainer()
            try c.encode(v)
        case .text(let v):
            var c = encoder.singleValueContainer()
            try c.encode(v)
        case .double(let v):
            var c = encoder.container(keyedBy: AnyKey.self)
            try c.encode(v, forKey: AnyKey("float"))
        }
    }
}

struct WireArgs: Codable {
    var args: JournalArgs
    static let keys: Set<String> = ["home", "scored", "on", "key", "value", "elapsedMs"]

    init(_ a: JournalArgs) { args = a }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        try c.checkKeys(Self.keys)
        args = JournalArgs(
            home: try c.opt(Bool.self, "home"),
            scored: try c.opt(Bool.self, "scored"),
            on: try c.opt(Bool.self, "on"),
            key: try c.opt(String.self, "key"),
            value: try c.opt(WireStored.self, "value")?.value,
            elapsedMs: try c.opt(Int64.self, "elapsedMs")
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.put(args.home, "home")
        try c.put(args.scored, "scored")
        try c.put(args.on, "on")
        try c.put(args.key, "key")
        try c.put(args.value.map(WireStored.init), "value")
        try c.put(args.elapsedMs, "elapsedMs")
    }
}

struct WireMetrics: Codable {
    var m: MetricsSnapshot
    static let keys: Set<String> = [
        "elapsedTimeMs", "timerTimeMs", "distanceM", "hr", "avgHr", "maxHr", "speedMps", "maxSpeedMps", "calories",
    ]

    init(_ m: MetricsSnapshot) { self.m = m }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        try c.checkKeys(Self.keys)
        m = MetricsSnapshot(
            timerTimeMs: try c.opt(Int64.self, "timerTimeMs"),
            elapsedTimeMs: try c.opt(Int64.self, "elapsedTimeMs"),
            distanceM: try c.opt(Double.self, "distanceM"),
            hr: try c.opt(Int.self, "hr"),
            avgHr: try c.opt(Int.self, "avgHr"),
            maxHr: try c.opt(Int.self, "maxHr"),
            speedMps: try c.opt(Double.self, "speedMps"),
            maxSpeedMps: try c.opt(Double.self, "maxSpeedMps"),
            calories: try c.opt(Int.self, "calories")
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.put(m.elapsedTimeMs, "elapsedTimeMs")
        try c.put(m.timerTimeMs, "timerTimeMs")
        try c.put(m.distanceM, "distanceM")
        try c.put(m.hr, "hr")
        try c.put(m.avgHr, "avgHr")
        try c.put(m.maxHr, "maxHr")
        try c.put(m.speedMps, "speedMps")
        try c.put(m.maxSpeedMps, "maxSpeedMps")
        try c.put(m.calories, "calories")
    }
}

struct WireSamples: Codable {
    var s: PeriodSamples
    static let keys: Set<String> = ["hrSum", "hrCount", "maxHr", "maxSpeedMps"]

    init(_ s: PeriodSamples) { self.s = s }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        try c.checkKeys(Self.keys)
        s = PeriodSamples(
            hrSum: try c.req(Int64.self, "hrSum"),
            hrCount: try c.req(Int.self, "hrCount"),
            maxHr: try c.opt(Int.self, "maxHr"),
            maxSpeedMps: try c.opt(Double.self, "maxSpeedMps")
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(s.hrSum, forKey: AnyKey("hrSum"))
        try c.encode(s.hrCount, forKey: AnyKey("hrCount"))
        try c.put(s.maxHr, "maxHr")
        try c.put(s.maxSpeedMps, "maxSpeedMps")
    }
}

struct WireStats: Codable {
    var stats: PeriodStats
    var samples: PeriodSamples?
    static let keys: Set<String> = [
        "period", "durationMs", "stoppageMs", "playingMs", "sidelineMs", "distanceM", "avgHr", "maxHr",
        "maxSpeedMps", "samples",
    ]

    init(_ s: PeriodStats, _ samples: PeriodSamples?) {
        stats = s
        self.samples = samples
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        try c.checkKeys(Self.keys)
        stats = PeriodStats(
            period: try c.req(Int.self, "period"),
            durationMs: try c.opt(Int64.self, "durationMs") ?? 0,
            stoppageMs: try c.opt(Int64.self, "stoppageMs") ?? 0,
            playingMs: try c.opt(Int64.self, "playingMs") ?? 0,
            sidelineMs: try c.opt(Int64.self, "sidelineMs") ?? 0,
            distanceM: try c.opt(Double.self, "distanceM"),
            avgHr: try c.opt(Int.self, "avgHr"),
            maxHr: try c.opt(Int.self, "maxHr"),
            maxSpeedMps: try c.opt(Double.self, "maxSpeedMps")
        )
        samples = try c.opt(WireSamples.self, "samples")?.s
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(stats.period, forKey: AnyKey("period"))
        try c.encode(stats.durationMs, forKey: AnyKey("durationMs"))
        try c.encode(stats.stoppageMs, forKey: AnyKey("stoppageMs"))
        try c.encode(stats.playingMs, forKey: AnyKey("playingMs"))
        try c.encode(stats.sidelineMs, forKey: AnyKey("sidelineMs"))
        try c.put(stats.distanceM, "distanceM")
        try c.put(stats.avgHr, "avgHr")
        try c.put(stats.maxHr, "maxHr")
        try c.put(stats.maxSpeedMps, "maxSpeedMps")
        try c.put(samples.map(WireSamples.init), "samples")
    }
}

struct WireSettings: Codable {
    var s: JournalSettings
    static let keys: Set<String> = ["halfLen", "numPeriods", "position", "etLen", "scoreOn", "clockDown", "knockout", "maxHr"]

    init(_ s: JournalSettings) { self.s = s }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        try c.checkKeys(Self.keys)
        var maxHr: Int?? = nil
        if c.contains(AnyKey("maxHr")) {
            if try c.decodeNil(forKey: AnyKey("maxHr")) {
                maxHr = .some(nil)
            } else {
                maxHr = .some(try c.req(Int.self, "maxHr"))
            }
        }
        s = JournalSettings(
            halfLen: try c.opt(Int.self, "halfLen"),
            numPeriods: try c.opt(Int.self, "numPeriods"),
            position: try c.opt(Int.self, "position"),
            etLen: try c.opt(Int.self, "etLen"),
            scoreOn: try c.opt(Bool.self, "scoreOn"),
            clockDown: try c.opt(Bool.self, "clockDown"),
            knockout: try c.opt(Bool.self, "knockout"),
            maxHr: maxHr
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.put(s.halfLen, "halfLen")
        try c.put(s.numPeriods, "numPeriods")
        try c.put(s.position, "position")
        try c.put(s.etLen, "etLen")
        try c.put(s.scoreOn, "scoreOn")
        try c.put(s.clockDown, "clockDown")
        try c.put(s.knockout, "knockout")
        if let mh = s.maxHr {
            if let v = mh {
                try c.encode(v, forKey: AnyKey("maxHr"))
            } else {
                try c.encodeNil(forKey: AnyKey("maxHr"))
            }
        }
    }
}

struct WireEntry: Codable {
    var entry: JournalEntry
    static let keys: Set<String> = ["t", "do", "args", "m", "stats", "settings", "epochMs"]

    init(_ e: JournalEntry) { entry = e }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        try c.checkKeys(Self.keys)
        let op = try c.req(String.self, "do")
        if !JournalCodec.journalDo.contains(op) {
            throw DecodingError.dataCorrupted(.init(codingPath: [AnyKey("do")], debugDescription: "unknown do \(op)"))
        }
        let st = try c.opt(WireStats.self, "stats")
        entry = JournalEntry(
            t: try c.req(Int64.self, "t"),
            op: op,
            args: try c.opt(WireArgs.self, "args")?.args ?? JournalArgs(),
            m: try c.opt(WireMetrics.self, "m")?.m,
            stats: st?.stats,
            samples: st?.samples,
            settings: try c.opt(WireSettings.self, "settings")?.s,
            epochMs: try c.opt(Int64.self, "epochMs")
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(entry.t, forKey: AnyKey("t"))
        try c.encode(entry.op, forKey: AnyKey("do"))
        if !entry.args.isEmpty { try c.encode(WireArgs(entry.args), forKey: AnyKey("args")) }
        try c.put(entry.m.map(WireMetrics.init), "m")
        if let s = entry.stats { try c.encode(WireStats(s, entry.samples), forKey: AnyKey("stats")) }
        try c.put(entry.settings.map(WireSettings.init), "settings")
        try c.put(entry.epochMs, "epochMs")
    }
}
