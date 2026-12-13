import Foundation
@testable import FutbolCore

/// Generators and the apply oracle for the Settings_Push properties (9, 10, 11). Port of
/// android/core/src/test/kotlin/futbol/core/settings/SettingsPushGen.kt: the same draws from the
/// seeded `Prng` in the same order. The oracle is written from design "Settings keys" and
/// "Settings editing from the phone" (apply order, ET cap), independently of `PendingSettings`.
///
/// Kotlin's `Any?` values map to `Stored?` as `st` does: Int -> `.int`, Long -> `.long`,
/// Double -> `.double`, String -> `.text`, Boolean -> `.bool`, null -> nil (a present key with a
/// nil value is JSON null).
enum SettingsPushGen {
    static let keys = SettingsPushCodec.pushKeys

    struct Values: Equatable, CustomStringConvertible {
        var halfLen: Int
        var etLen: Int
        var knockout: Bool
        var clockDown: Bool
        var position: Int
        var scoreOn: Bool
        var maxHr: Int?

        /// The value of `k` as the report holds it.
        func get(_ k: String) -> Stored? {
            switch k {
            case "halfLen": return .int(Int32(halfLen))
            case "etLen": return .int(Int32(etLen))
            case "knockout": return .bool(knockout)
            case "clockDown": return .bool(clockDown)
            case "position": return .int(Int32(position))
            case "scoreOn": return .bool(scoreOn)
            default: return maxHr.map { .int(Int32($0)) }
            }
        }

        var description: String {
            "Values(halfLen=\(halfLen), etLen=\(etLen), knockout=\(knockout), clockDown=\(clockDown), " +
                "position=\(position), scoreOn=\(scoreOn), maxHr=\(maxHr.map(String.init) ?? "null"))"
        }
    }

    static func of(_ m: SettingsModel) -> Values {
        Values(
            halfLen: m.halfLength(), etLen: m.etLength(), knockout: m.knockout(), clockDown: m.clockDown(),
            position: m.position(), scoreOn: m.scoreEnabled(), maxHr: m.maxHr()
        )
    }

    static func seq(_ rng: Prng) -> Int64 {
        let hi = Int64(rng.next()) << 11
        return (hi + Int64(rng.intIn(0, 2047))) % (SettingsPushCodec.seqMax + 1)
    }

    static func valid(_ rng: Prng, _ key: String) -> Stored? {
        switch key {
        case "halfLen", "etLen": return .int(Int32(rng.intIn(1, 60)))
        case "position": return .int(Int32(rng.intIn(0, 4)))
        case "maxHr": return rng.intIn(0, 4) == 0 ? nil : .int(Int32(rng.intIn(100, 230)))
        default: return .bool(rng.bool())
        }
    }

    /// A value `SettingsModel` rejects for `key` whatever the other settings are.
    static func invalid(_ rng: Prng, _ key: String) -> Stored? {
        let isBool = ["knockout", "clockDown", "scoreOn"].contains(key)
        switch rng.intIn(0, 5) {
        case 0: return .text("30")
        case 1: return .double(40.5)
        case 2: return .long(TWO_POW_32 + 30)
        case 3: return isBool ? .int(1) : .bool(rng.bool())
        case 4: return key == "maxHr" ? .int(99) : nil
        default:
            switch key {
            case "halfLen": return .int(rng.bool() ? 0 : 61)
            case "etLen": return .int(0)
            case "position": return .int(rng.bool() ? -1 : 5)
            case "maxHr": return .int(231)
            default: return .text("true")
            }
        }
    }

    /// A random (possibly empty) subset of the push keys, each valid or (with `invalid`) sometimes not.
    static func values(_ rng: Prng, invalid: Bool) -> [String: Stored?] {
        var out: [String: Stored?] = [:]
        for k in keys {
            if !rng.bool() { continue }
            let v = invalid && rng.intIn(0, 2) == 0 ? Self.invalid(rng, k) : valid(rng, k)
            out[k] = .some(v)
        }
        return out
    }

    /// Settings after applying `push` on `prev` in the design order, and the ignored keys.
    static func oracle(_ prev: Values, _ push: [String: Stored?]) -> (Values, Set<String>) {
        var v = prev
        var ignored = Set<String>()
        for k in keys {
            guard let x = push[k] else { continue }
            let n = x?.intValue
            let b = x?.boolValue
            var next: Values? = v
            switch k {
            case "halfLen":
                if let h = n, (1...60).contains(h) { next!.halfLen = h; next!.etLen = min(v.etLen, h) } else { next = nil }
            case "etLen":
                if let e = n, e >= 1, e <= v.halfLen { next!.etLen = e } else { next = nil }
            case "knockout":
                if let b { next!.knockout = b } else { next = nil }
            case "clockDown":
                if let b { next!.clockDown = b } else { next = nil }
            case "position":
                if let p = n, (0...4).contains(p) { next!.position = p } else { next = nil }
            case "scoreOn":
                if let b { next!.scoreOn = b } else { next = nil }
            default:
                if x == nil { next!.maxHr = nil } else if let m = n, (100...230).contains(m) { next!.maxHr = m } else { next = nil }
            }
            if let next { v = next } else { ignored.insert(k) }
        }
        return (v, ignored)
    }
}
