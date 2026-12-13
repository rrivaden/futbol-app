import Foundation

/// UTF-8 JSON codec of `LiveStatus` (design "Live match view", "Validation rules" row
/// "Live_Status"). Port of android/core/src/main/kotlin/futbol/core/live/LiveStatusCodec.kt.
/// `encode` writes the design key order, omits `home` and `away` when nil and writes `distanceM`
/// and `hr` null explicitly.
///
/// `decode` checks these rules in order; the first that fails is the result: `size` (at most
/// `maxBytes`), `utf8`, `json` (also a root that is not an object), `schema` (the integer 1),
/// `seq` (integer >= 0), `state` (a known MatchState name), `period` (1...4), `clockMs` (0...6 h),
/// `clockRunning`, `countDown` (Booleans), `periodLengthMs` (1...60 min), `stoppageMs`
/// (0...`clockMs`), `score` (`home` and `away` both absent or null, or both integers 0...255),
/// `playingMs` (0...6 h), `onPitch` (Boolean), `distanceM` (0...50 000 or null), `hr` (20...250
/// or null). A missing or wrong-type field fails that field's rule; unknown keys are ignored.
public enum LiveStatusCodec {
    public static let maxBytes = 4096

    public enum Decoded: Equatable, Sendable {
        case ok(LiveStatus)
        case rejected(String)
    }

    public static func encode(_ s: LiveStatus) -> Data {
        func n(_ v: Int64) -> JSONValue { .number(JSONNumber(literal: String(v))) }
        var m: [(String, JSONValue)] = [
            ("schema", n(LiveStatus.schema)),
            ("seq", n(s.seq)),
            ("state", .string(s.state.garminName)),
            ("period", n(Int64(s.period))),
            ("clockMs", n(s.clockMs)),
            ("clockRunning", .bool(s.clockRunning)),
            ("countDown", .bool(s.countDown)),
            ("periodLengthMs", n(s.periodLengthMs)),
            ("stoppageMs", n(s.stoppageMs)),
        ]
        if let h = s.home { m.append(("home", n(Int64(h)))) }
        if let a = s.away { m.append(("away", n(Int64(a)))) }
        m.append(("playingMs", n(s.playingMs)))
        m.append(("onPitch", .bool(s.onPitch)))
        // Swift's shortest round-trip text ("5230.0"); null for a non-finite value.
        m.append(("distanceM", s.distanceM.map { .number(JSONNumber(literal: $0.isFinite ? "\($0)" : "null")) } ?? .null))
        m.append(("hr", s.hr.map { n(Int64($0)) } ?? .null))
        return Data(JSONValue.object(m).serialized().utf8)
    }

    private struct Reject: Error {
        let rule: String
    }

    public static func decode(_ bytes: Data) -> Decoded {
        if bytes.count > maxBytes { return .rejected("size") }
        if !isStrictUtf8(bytes) { return .rejected("utf8") }
        guard let o = try? JSONValue.parse(bytes), o.objectValue != nil else { return .rejected("json") }
        do {
            return .ok(try fields(o))
        } catch let r as Reject {
            return .rejected(r.rule)
        } catch {
            return .rejected("json")
        }
    }

    private static func fields(_ o: JSONValue) throws -> LiveStatus {
        func int(_ k: String, _ lo: Int64, _ hi: Int64, _ rule: String? = nil) throws -> Int64 {
            guard let v = intLiteral(o[k]), v >= lo, v <= hi else { throw Reject(rule: rule ?? k) }
            return v
        }
        func bool(_ k: String) throws -> Bool {
            guard let b = o[k]?.boolValue else { throw Reject(rule: k) }
            return b
        }
        func absent(_ k: String) -> Bool { o[k] == nil || o[k]?.isNull == true }

        if intLiteral(o["schema"]) != LiveStatus.schema { throw Reject(rule: "schema") }
        let seq = try int("seq", 0, Int64.max)
        guard let name = o["state"]?.stringValue, let state = MatchState.Id(garminName: name) else {
            throw Reject(rule: "state")
        }
        let period = Int(try int("period", 1, 4))
        let clockMs = try int("clockMs", 0, LiveStatus.maxMs)
        let clockRunning = try bool("clockRunning")
        let countDown = try bool("countDown")
        let periodLengthMs = try int("periodLengthMs", LiveStatus.periodLengthMinMs, LiveStatus.periodLengthMaxMs)
        let stoppageMs = try int("stoppageMs", 0, clockMs)
        var home: Int?
        var away: Int?
        if !(absent("home") && absent("away")) {
            home = Int(try int("home", 0, Int64(LiveStatus.scoreMax), "score"))
            away = Int(try int("away", 0, Int64(LiveStatus.scoreMax), "score"))
        }
        let playingMs = try int("playingMs", 0, LiveStatus.maxMs)
        let onPitch = try bool("onPitch")
        if o["distanceM"] == nil { throw Reject(rule: "distanceM") }
        var distanceM: Double?
        if !absent("distanceM") {
            guard let d = o["distanceM"]?.numberValue.flatMap({ Double($0.literal) }),
                  d.isFinite, d >= 0, d <= LiveStatus.distanceMaxM
            else { throw Reject(rule: "distanceM") }
            distanceM = d
        }
        if o["hr"] == nil { throw Reject(rule: "hr") }
        let hr = absent("hr") ? nil : Int(try int("hr", Int64(LiveStatus.hrMin), Int64(LiveStatus.hrMax)))
        return LiveStatus(
            seq, state, period, clockMs, clockRunning, countDown, periodLengthMs, stoppageMs, home, away,
            playingMs, onPitch, distanceM, hr
        )
    }
}
